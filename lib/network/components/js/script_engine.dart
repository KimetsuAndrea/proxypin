import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_js/flutter_js.dart';
import 'package:proxypin/network/components/js/xhr.dart';

import '../../http/http.dart';
import '../../http/http.dart' as http;
import '../../http/http_headers.dart';
import '../../util/lang.dart';
import '../../util/logger.dart';
import '../../util/uri.dart';
import 'file.dart';
import 'md5.dart';

class JavaScriptRuntimePool {
  final int size;
  final Function(dynamic args)? consoleLog;

  final List<_PooledJavaScriptRuntime> _runtimes = [];

  JavaScriptRuntimePool({required int size, this.consoleLog}) : size = size < 1 ? 1 : size;

  Future<T> run<T>(Future<T> Function(JavascriptRuntime flutterJs) action) async {
    final runtime = _selectRuntime();
    runtime.pending++;
    try {
      final flutterJs = await runtime.flutterJs.onError((error, stackTrace) {
        _runtimes.remove(runtime);
        throw error!;
      });
      return await JavaScriptEngine.synchronized(flutterJs, () => action(flutterJs));
    } on TimeoutException catch (e) {
      _runtimes.remove(runtime);
      logger.e('JavaScript runtime timed out and was removed from pool: $e');
      rethrow;
    } finally {
      runtime.pending--;
    }
  }

  Future<void> dispose() async {
    final runtimes = List<_PooledJavaScriptRuntime>.of(_runtimes);
    _runtimes.clear();
    for (final runtime in runtimes) {
      (await runtime.flutterJs).dispose();
    }
  }

  _PooledJavaScriptRuntime _selectRuntime() {
    for (final runtime in _runtimes) {
      if (runtime.pending == 0) {
        return runtime;
      }
    }

    if (_runtimes.length < size) {
      final runtime = _PooledJavaScriptRuntime(JavaScriptEngine.getJavaScript(consoleLog: consoleLog));
      _runtimes.add(runtime);
      return runtime;
    }

    return _runtimes.reduce((current, next) => current.pending <= next.pending ? current : next);
  }
}

class _PooledJavaScriptRuntime {
  final Future<JavascriptRuntime> flutterJs;
  int pending = 0;

  _PooledJavaScriptRuntime(this.flutterJs);
}

class JavaScriptEngine {
  static final _runtimeLocks = Expando<Future<void>>('javascriptRuntimeLocks');

  static int defaultRuntimePoolSize = 4;
  static Duration runtimeTimeout = const Duration(seconds: 30);

  static Future<T> synchronized<T>(JavascriptRuntime flutterJs, Future<T> Function() action) async {
    while (_runtimeLocks[flutterJs] != null) {
      await _runtimeLocks[flutterJs]!.timeout(runtimeTimeout);
    }

    final completer = Completer<void>();
    _runtimeLocks[flutterJs] = completer.future;
    var completed = false;
    try {
      return await action().timeout(runtimeTimeout);
    } finally {
      _runtimeLocks[flutterJs] = null;
      if (!completed) {
        completed = true;
        completer.complete();
      }
    }
  }

  static Future<JavascriptRuntime> getJavaScript({Function(dynamic args)? consoleLog}) async {
    final JavascriptRuntime flutterJs = getJavascriptRuntime(xhr: false);

    // register channel callback
    if (consoleLog != null) {
      final channelCallbacks = JavascriptRuntime.channelFunctionsRegistered[flutterJs.getEngineInstanceId()];
      channelCallbacks!["ConsoleLog"] = consoleLog;
    }
    Md5Bridge.registerMd5(flutterJs);
    FileBridge.registerFile(flutterJs);

    flutterJs.enableFetch2();
    return flutterJs;
  }

  /// js结果转换
  static Future<dynamic> jsResultResolve(JavascriptRuntime flutterJs, JsEvalResult jsResult) async {
    try {
      if (jsResult.isPromise || jsResult.rawResult is Future) {
        jsResult = await flutterJs.handlePromise(jsResult);
      }

      if (jsResult.isPromise || jsResult.rawResult is Future) {
        jsResult = await flutterJs.handlePromise(jsResult);
      }
    } catch (e) {
      throw SignalException(jsResult.stringResult);
    }

    var result = jsResult.rawResult;
    if (Platform.isMacOS || Platform.isIOS) {
      result = flutterJs.convertValue(jsResult);
    }
    if (result is String) {
      result = jsonDecode(result);
    }
    if (jsResult.isError) {
      logger.e('jsResultResolve error: ${jsResult.stringResult}');
      throw SignalException(jsResult.stringResult);
    }
    return result;
  }

  /// Builds a JS prelude that declares `$1`, `$2`, ... as the ORIGINAL values of
  /// the message headers, in the order the client sent them (`$1` = first header,
  /// `$2` = second header, ...). Multi-value headers expose their first value.
  ///
  /// This lets scripts write e.g. `CrossXxp=$1;` or
  /// `request.headers["X-Copy"] = $1;` and still read the untouched value after
  /// the script has modified `request.headers`. The prelude is emitted before the
  /// user script, so the script may reassign them. Values are JSON-encoded, so
  /// quotes, newlines and unicode in header values cannot break out of the string.
  static String originalValuesPrelude(Map<String, dynamic> headers) {
    final sb = StringBuffer();
    var index = 1;
    for (final value in headers.values) {
      final first = value is List ? (value.isEmpty ? '' : value.first) : value;
      sb.write('var \$$index = ${jsonEncode(first?.toString() ?? '')};');
      index++;
    }
    return sb.toString();
  }

  /// Original values of [headers] in the order the client sent them
  /// (index 0 is `$1`). Multi-value headers expose their first value.
  static List<String> originalValues(HttpHeaders headers) {
    final values = <String>[];
    headers.forEach((name, list) => values.add(list.isEmpty ? '' : list.first));
    return values;
  }

  /// Replaces `$1`, `$2`, ... in [input] with [originals] (`$1` = originals[0]).
  /// Placeholders without a matching header are left untouched.
  static String substituteOriginalValues(String input, List<String> originals) {
    if (!input.contains('\$')) return input;
    return input.replaceAllMapped(RegExp(r'\$(\d+)'), (m) {
      final index = int.parse(m.group(1)!);
      return index >= 1 && index <= originals.length ? originals[index - 1] : m.group(0)!;
    });
  }

  //转换js request
  static Future<Map<String, dynamic>> convertJsRequest(HttpRequest request) async {
    var requestUri = request.requestUri;
    return {
      'host': requestUri?.host,
      'url': request.requestUrl,
      'path': requestUri?.path,
      'queries': requestUri?.queryParameters,
      'headers': request.headers.toMap(),
      'method': request.method.name,
      'body': await request.decodeBodyString(),
      'rawBody': request.body
    };
  }

  /// 脚本是否未修改请求：返回对象去掉 scriptContext 后与原始请求结构一致即视为未改动。
  /// 用于在脚本未真正改动请求时跳过 convertHttpRequest 的有损重建（避免 query 重编码/header 重排破坏签名）。
  /// 直接复用 runScript 已构建的请求 Map 做结构化深比较，无需再次序列化。
  static bool isRequestUnchanged(Map<dynamic, dynamic> originalRequest, dynamic result) {
    if (result is! Map) return false;
    final copy = Map<dynamic, dynamic>.of(result)..remove('scriptContext');
    return _deepEquals(copy, originalRequest);
  }

  static bool _deepEquals(dynamic a, dynamic b) {
    if (identical(a, b)) return true;
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final key in a.keys) {
        if (!b.containsKey(key) || !_deepEquals(a[key], b[key])) return false;
      }
      return true;
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_deepEquals(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  //转换js response
  static Future<Map<String, dynamic>> convertJsResponse(HttpResponse response) async {
    dynamic body = await response.decodeBodyString();
    if (response.contentType.isBinary) {
      body = response.body;
    }

    return {
      'headers': response.headers.toMap(),
      'statusCode': response.status.code,
      'body': body,
      'rawBody': response.body
    };
  }

  //http request
  static HttpRequest convertHttpRequest(HttpRequest request, Map<dynamic, dynamic> map) {
    request.headers.clear();
    request.method = http.HttpMethod.values.firstWhere((element) => element.name == map['method']);
    String query = UriUtils.mapToQuery(map['queries']);

    var requestUri = request.requestUri!.replace(path: map['path'], query: query);
    if (requestUri.isScheme('https')) {
      var query = requestUri.query;
      request.uri = requestUri.path + (query.isNotEmpty ? '?${requestUri.query}' : '');
    } else {
      request.uri = requestUri.toString();
    }

    map['headers'].forEach((key, value) {
      if (value is List) {
        request.headers.addValues(key, value.map((e) => e.toString()).toList());
        return;
      }
      request.headers.set(key, value);
    });

    request.headers.remove(HttpHeaders.CONTENT_ENCODING);

    //判断是否是二进制
    if (Lists.getElementType(map['body']) == int) {
      request.body = Lists.convertList<int>(map['body']);
      return request;
    }

    request.body = map['body']?.toString().codeUnits;

    if (request.body != null && (request.charset == 'utf-8' || request.charset == 'utf8')) {
      request.body = utf8.encode(map['body'].toString());
    }
    return request;
  }

  //http response
  static HttpResponse convertHttpResponse(HttpResponse response, Map<dynamic, dynamic> map) {
    response.headers.clear();
    response.status = HttpStatus.valueOf(map['statusCode']);
    map['headers'].forEach((key, value) {
      if (value is List) {
        response.headers.addValues(key, value.map((e) => e.toString()).toList());
        return;
      }

      response.headers.set(key, value);
    });

    response.headers.remove(HttpHeaders.CONTENT_ENCODING);

    //判断是否是二进制
    if (Lists.getElementType(map['body']) == int) {
      response.body = Lists.convertList<int>(map['body']);
      return response;
    }

    response.body = map['body']?.toString().codeUnits;
    if (response.body != null && (response.charset == 'utf-8' || response.charset == 'utf8')) {
      response.body = utf8.encode(map['body'].toString());
    }

    return response;
  }
}
