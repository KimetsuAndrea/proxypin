/*
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      https://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:proxypin/network/components/interceptor.dart';
import 'package:proxypin/network/http/http.dart';

/// What one header position (`$1`, `$2`, ...) looked like across the recorded messages.
class HeaderIndexSlot {
  /// 1-based position, the N of `$N`.
  final int index;

  /// Lower-cased header name -> how many messages had that name at this position.
  final Map<String, int> names;

  /// How many messages were long enough to have this position at all.
  final int presentIn;

  /// How many messages were recorded.
  final int total;

  HeaderIndexSlot(this.index, this.names, this.presentIn, this.total);

  /// Some messages have fewer headers than this position, so `$N` stays unresolved there.
  bool get missingSometimes => presentIn < total;

  /// Different header names showed up at this position.
  bool get varies => names.length > 1;

  bool get stable => !missingSometimes && !varies;

  /// Names at this position, most frequent first.
  String get label {
    final sorted = names.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return sorted.map((e) => e.key).join(' | ');
  }
}

/// Header positions seen on one side (request or response) of one endpoint.
/// Only header NAMES are kept, never values, so nothing sensitive is stored.
class HeaderIndexStats {
  int samples = 0;
  int minCount = 0;
  int maxCount = 0;

  /// header count -> number of messages with that many headers
  final Map<int, int> _counts = {};

  /// position (0-based) -> lower-cased name -> times seen
  final List<Map<String, int>> _names = [];

  void add(Iterable<String> headerNames) {
    final list = headerNames.map((e) => e.toLowerCase()).toList();
    samples++;
    minCount = samples == 1 ? list.length : math.min(minCount, list.length);
    maxCount = math.max(maxCount, list.length);
    _counts.update(list.length, (v) => v + 1, ifAbsent: () => 1);
    while (_names.length < list.length) {
      _names.add({});
    }
    for (var i = 0; i < list.length; i++) {
      _names[i].update(list[i], (v) => v + 1, ifAbsent: () => 1);
    }
  }

  List<HeaderIndexSlot> get slots {
    final result = <HeaderIndexSlot>[];
    for (var i = 0; i < _names.length; i++) {
      var presentIn = 0;
      _counts.forEach((count, times) {
        if (count >= i + 1) presentIn += times;
      });
      result.add(HeaderIndexSlot(i + 1, _names[i], presentIn, samples));
    }
    return result;
  }

  /// How many leading positions ($1..$N) are always present with the same header name.
  int get stablePrefix {
    var n = 0;
    for (final slot in slots) {
      if (!slot.stable) break;
      n++;
    }
    return n;
  }

  /// Plain-text report, handy to copy.
  String describe(String title) {
    final sb = StringBuffer();
    final range = minCount == maxCount ? '$maxCount' : '$minCount-$maxCount';
    sb.writeln('$title: $range headers ($samples ${samples == 1 ? 'message' : 'messages'})');
    for (final slot in slots) {
      final notes = <String>[];
      if (slot.varies) notes.add('varies');
      if (slot.missingSometimes) notes.add('missing in ${slot.total - slot.presentIn} of ${slot.total}');
      sb.writeln('\$${slot.index} ${slot.label}${notes.isEmpty ? '' : '  (${notes.join(', ')})'}');
    }
    final stable = stablePrefix;
    if (stable == 0) {
      sb.writeln('No position is stable, avoid \$N placeholders here.');
    } else if (stable == slots.length) {
      sb.writeln('All \$1-\$$stable are stable.');
    } else {
      sb.writeln('Stable: \$1-\$$stable. Avoid \$${stable + 1} and above.');
    }
    return sb.toString();
  }
}

/// Request and response header positions for one endpoint (method + host + path).
class HeaderIndexEntry {
  final String key;
  final HeaderIndexStats request = HeaderIndexStats();
  final HeaderIndexStats response = HeaderIndexStats();

  HeaderIndexEntry(this.key);

  String describe() {
    final sb = StringBuffer('$key\n');
    if (response.samples > 0) sb.writeln(response.describe('Response'));
    if (request.samples > 0) sb.writeln(request.describe('Request'));
    return sb.toString();
  }
}

/// Records which header sits at which position (`$1`, `$2`, ...) while recording is on, for ALL traffic,
/// whether or not a rewrite/map/script rule matches it. Runs before every other interceptor, so it sees
/// the ORIGINAL headers, exactly what `$N` refers to in rules.
class HeaderIndexRecorder extends Interceptor {
  static final HeaderIndexRecorder instance = HeaderIndexRecorder._();

  HeaderIndexRecorder._();

  /// Keep memory bounded on busy sessions.
  static const int maxEndpoints = 300;

  @override
  int get priority => -2000;

  final ValueNotifier<bool> recording = ValueNotifier(false);

  /// Bumped (throttled) when the recorded data changed, for UIs to rebuild on.
  final ValueNotifier<int> revision = ValueNotifier(0);

  /// Insertion ordered: oldest endpoint first.
  final Map<String, HeaderIndexEntry> entries = {};

  Timer? _notifyTimer;

  void start() => recording.value = true;

  void stop() => recording.value = false;

  void clear() {
    entries.clear();
    revision.value++;
  }

  @override
  Future<HttpRequest?> onRequest(HttpRequest request) async {
    if (recording.value) _record(request, request.headers, response: false);
    return request;
  }

  @override
  Future<HttpResponse?> onResponse(HttpRequest request, HttpResponse response) async {
    if (recording.value) _record(request, response.headers, response: true);
    return response;
  }

  void _record(HttpRequest request, HttpHeaders headers, {required bool response}) {
    try {
      final uri = request.requestUri;
      if (uri == null) return;
      final key = '${request.method.name} ${uri.host}${uri.path}';

      var entry = entries[key];
      if (entry == null) {
        if (entries.length >= maxEndpoints) return;
        entry = entries[key] = HeaderIndexEntry(key);
      }

      final names = <String>[];
      headers.forEach((name, values) => names.add(name));
      (response ? entry.response : entry.request).add(names);
      _scheduleNotify();
    } catch (_) {
      // Recording must never break traffic.
    }
  }

  void _scheduleNotify() {
    _notifyTimer ??= Timer(const Duration(milliseconds: 300), () {
      _notifyTimer = null;
      revision.value++;
    });
  }
}
