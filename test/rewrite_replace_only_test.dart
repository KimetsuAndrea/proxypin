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
