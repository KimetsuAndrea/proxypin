import 'package:flutter_test/flutter_test.dart';
import 'package:proxypin/network/components/js/script_engine.dart';

void main() {
  test('originalValuesPrelude maps headers to \$1, \$2 in order', () {
    final prelude = JavaScriptEngine.originalValuesPrelude({
      'Host': 'example.com',
      'User-Agent': 'okhttp/4',
      'Accept': 'a',
    });
    expect(prelude, 'var \$1 = "example.com";var \$2 = "okhttp/4";var \$3 = "a";');
  });

  test('multi-value headers expose their first value', () {
    final prelude = JavaScriptEngine.originalValuesPrelude({
      'Set-Cookie': ['a=1', 'b=2'],
    });
    expect(prelude, 'var \$1 = "a=1";');
  });

  test('values are JSON escaped so they cannot break out of the string', () {
    final prelude = JavaScriptEngine.originalValuesPrelude({'X': 'a"; evil(); "\n'});
    expect(prelude, r'var $1 = "a\"; evil(); \"\n";');
  });

  test('no headers yields an empty prelude', () {
    expect(JavaScriptEngine.originalValuesPrelude({}), '');
  });
}
