import 'package:app_auth/src/data/turnstile_captcha_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the page renders an invisible widget with the escaped site key', () {
    final html = turnstileHtml('0x4AAA"</script>');
    expect(html, contains("size: 'invisible'"));
    expect(html, contains(r'sitekey: "0x4AAA\"\u003c/script>"'));
    expect(html, isNot(contains('0x4AAA"</script>')));
    expect(html, isNot(contains('0x4AAA"</script>')));
    expect(html, contains('render=explicit'));
  });

  test('bridge messages split into kind and value', () {
    expect(parseBridgeMessage('token:abc:def'), ('token', 'abc:def'));
    expect(parseBridgeMessage('error:110100'), ('error', '110100'));
    expect(parseBridgeMessage('garbage'), ('error', 'garbage'));
  });
}
