import 'package:flutter_test/flutter_test.dart';
import 'package:proxypin/network/components/manager/rewrite_rule.dart';

void main() {
  const target = 'https://yfantasy.me/api/videos/10156/continue';

  RequestRewriteRule rule(String url, {bool regex = false}) =>
      RequestRewriteRule(url: url, type: RuleType.responseReplace, urlRegex: regex);

  test('wildcard mode: * matches anything in the middle of the URL', () {
    final r = rule('https://yfantasy.me/api/videos/*/continue');
    expect(r.match(target), true);
    expect(r.match('https://yfantasy.me/api/videos/abc/continue'), true);
    expect(r.match('https://yfantasy.me/api/videos/10156/other'), false);
  });

  test('regex mode: the URL is a real regular expression', () {
    final r = rule(r'^https://yfantasy\.me/api/videos/\d+/continue$', regex: true);
    expect(r.match(target), true);
    expect(r.match('https://yfantasy.me/api/videos/abc/continue'), false);
    expect(r.match('https://yfantasy.me/api/videos/10156/continue?x=1'), false);
  });

  test('regex mode does not rewrite * or ? like wildcard mode does', () {
    final r = rule(r'videos/\d*/continue(\?.*)?$', regex: true);
    expect(r.match('https://yfantasy.me/api/videos//continue'), true);
    expect(r.match('https://yfantasy.me/api/videos/7/continue?a=b'), true);
  });

  test('invalid regular expression never matches and does not throw', () {
    final r = rule(r'videos/(\d+', regex: true);
    expect(r.match(target), false);
  });

  test('urlRegex is saved and loaded, and omitted when off', () {
    final on = rule(r'\d+', regex: true);
    expect(on.toJson()['urlRegex'], true);
    final loaded = RequestRewriteRule.formJson({...on.toJson(), 'enabled': true});
    expect(loaded.urlRegex, true);
    expect(loaded.match('id 42'), true);

    final off = rule('https://a.com/*');
    expect(off.toJson().containsKey('urlRegex'), false);
    expect(RequestRewriteRule.formJson({...off.toJson(), 'enabled': true}).urlRegex, false);
  });

  test('updatePathReg picks up a changed regex flag', () {
    // Wildcard mode escapes the first `?`, so this optional group needs a literal "?" there.
    final r = rule(r'continue(/x)?$');
    expect(r.match(target), false);
    r.urlRegex = true;
    r.updatePathReg();
    expect(r.match(target), true);
  });
}
