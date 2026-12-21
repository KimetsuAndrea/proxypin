import 'package:flutter_test/flutter_test.dart';
import 'package:proxypin/network/components/manager/rewrite_rule.dart';
import 'package:proxypin/network/components/request_rewrite.dart';

void main() {
  group('replaceMatchedText (Replace only)', () {
    const body = '{"name":"a","coin":10,"gem":5,"coin":10,}';

    test('literal text replaces every match and leaves the rest untouched', () {
      final result = RequestRewriteInterceptor.replaceMatchedText(body, '"coin":10,', '"coin":99999,');
      expect(result, '{"name":"a","coin":99999,"gem":5,"coin":99999,}');
    });

    test('literal mode does not treat regex characters or \$ specially', () {
      expect(RequestRewriteInterceptor.replaceMatchedText('a.b a+b', 'a.b', r'$1'), r'$1 a+b');
      expect(RequestRewriteInterceptor.replaceMatchedText('1+1', '1+1', '2'), '2');
    });

    test('regex mode supports capture groups in the replacement', () {
      final result = RequestRewriteInterceptor.replaceMatchedText(body, r'"coin":(\d+)', r'"coin":9$1', regex: true);
      expect(result, '{"name":"a","coin":910,"gem":5,"coin":910,}');
    });

    test('regex mode leaves unknown group references as typed', () {
      expect(RequestRewriteInterceptor.replaceMatchedText('abc', 'b', r'[$3]', regex: true), r'a[$3]c');
    });

    test('no match or empty find returns the input unchanged', () {
      expect(RequestRewriteInterceptor.replaceMatchedText(body, 'nope', 'x'), body);
      expect(RequestRewriteInterceptor.replaceMatchedText(body, '', 'x'), body);
    });
  });

  group('literal matching ignores spacing around : and ,', () {
    test('spaced Replace finds a compact body (app shows JSON pretty-printed)', () {
      const compact = '{"outcome":"unlock","coinBalance":10,"next":3}';
      final result =
          RequestRewriteInterceptor.replaceMatchedText(compact, '"coinBalance": 10,', '"coinBalance": 9000,');
      expect(result, '{"outcome":"unlock","coinBalance": 9000,"next":3}');
    });

    test('compact Replace finds a pretty-printed body and keeps its line breaks', () {
      const pretty = '{\n  "coinBalance": 10,\n  "next": 3\n}';
      final result = RequestRewriteInterceptor.replaceMatchedText(pretty, '"coinBalance":10,', '"coinBalance":9000,');
      expect(result, '{\n  "coinBalance":9000,\n  "next": 3\n}');
    });

    test('does not match a different number', () {
      expect(RequestRewriteInterceptor.replaceMatchedText('"coinBalance":100,', '"coinBalance": 10,', 'x'),
          '"coinBalance":100,');
    });

    test('whitespace-only Replace is matched exactly', () {
      expect(RequestRewriteInterceptor.replaceMatchedText('a b', ' ', '_'), 'a_b');
    });
  });

  group('normalizeReplaceText', () {
    test('drops trailing line breaks only', () {
      expect(RequestRewriteInterceptor.normalizeReplaceText('"coin":10,\n'), '"coin":10,');
      expect(RequestRewriteInterceptor.normalizeReplaceText('a\r\n\r\n'), 'a');
      expect(RequestRewriteInterceptor.normalizeReplaceText('a\nb'), 'a\nb');
      expect(RequestRewriteInterceptor.normalizeReplaceText('  x  '), '  x  ');
      expect(RequestRewriteInterceptor.normalizeReplaceText(null), '');
    });
  });

  group('RewriteItem toggles', () {
    test('default off and stored in values', () {
      final item = RewriteItem(RewriteType.replaceResponseHeader, true);
      expect(item.remainOriginalHeaders, false);
      expect(item.replaceOnly, false);
      expect(item.replaceRegex, false);

      item.remainOriginalHeaders = true;
      item.replaceOnly = true;
      item.replaceRegex = true;
      expect(item.values['remainOriginalHeaders'], true);
      expect(item.values['replaceOnly'], true);
      expect(item.values['replaceRegex'], true);
    });
  });
}
