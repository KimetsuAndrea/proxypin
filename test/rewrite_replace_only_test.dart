import 'dart:convert';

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

  group('several Replace / With pairs', () {
    test('applied top to bottom, each on the result of the previous one', () {
      final result = RequestRewriteInterceptor.applyReplacePairs(
          '{"coinBalance":10,"gem":5,"vip":false}',
          [
            ReplacePair(find: '"coinBalance": 10,', replacement: '"coinBalance": 9000,'),
            ReplacePair(find: '"gem":5', replacement: '"gem":777'),
            ReplacePair(find: r'"vip":\w+', replacement: '"vip":true', regex: true),
            ReplacePair(find: '9000', replacement: '99999'), // sees the result of the first pair
          ]);
      expect(result, '{"coinBalance": 99999,"gem":777,"vip":true}');
    });

    test('empty Replace is skipped and an invalid regex does not stop the others', () {
      final result = RequestRewriteInterceptor.applyReplacePairs('a b c', [
        ReplacePair(find: '', replacement: 'x'),
        ReplacePair(find: '(', replacement: 'x', regex: true),
        ReplacePair(find: 'b', replacement: 'B'),
      ]);
      expect(result, 'a B c');
    });

    test('a pair that does not match changes nothing', () {
      expect(RequestRewriteInterceptor.applyReplacePairs('abc', [ReplacePair(find: 'zzz', replacement: 'x')]), 'abc');
    });

    test('pairs are stored on the item: first in key/value, the rest in replaceMore', () {
      final item = RewriteItem(RewriteType.replaceResponseBody, true);
      item.replacePairs = [
        ReplacePair(find: 'a', replacement: '1'),
        ReplacePair(find: 'b', replacement: '2', regex: true),
        ReplacePair(find: 'c', replacement: '3'),
      ];
      expect(item.key, 'a');
      expect(item.value, '1');
      expect(item.replaceRegex, false);
      expect(item.values['replaceMore'], hasLength(2));

      final loaded = RewriteItem.fromJson(jsonDecode(jsonEncode(item.toJson())));
      final pairs = loaded.replacePairs;
      expect(pairs.map((p) => p.find), ['a', 'b', 'c']);
      expect(pairs.map((p) => p.replacement), ['1', '2', '3']);
      expect(pairs.map((p) => p.regex), [false, true, false]);
    });

    test('a rule saved before multiple pairs existed loads as a single pair', () {
      final old = RewriteItem.fromJson({
        'enabled': true,
        'type': RewriteType.replaceResponseBody.name,
        'values': {'replaceOnly': true, 'key': '"coin":10,', 'value': '"coin":99999,', 'replaceRegex': true},
      });
      final pairs = old.replacePairs;
      expect(pairs, hasLength(1));
      expect(pairs.first.find, '"coin":10,');
      expect(pairs.first.replacement, '"coin":99999,');
      expect(pairs.first.regex, true);
    });

    test('shrinking to one pair removes the extra entries', () {
      final item = RewriteItem(RewriteType.replaceResponseBody, true)
        ..replacePairs = [ReplacePair(find: 'a'), ReplacePair(find: 'b')];
      item.replacePairs = [ReplacePair(find: 'a')];
      expect(item.values.containsKey('replaceMore'), false);
      expect(item.replacePairs, hasLength(1));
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
