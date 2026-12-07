import 'package:aptechka/core/platform/support_mail.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('support mail link has the address and a readable subject', () {
    final uri = supportMailUri();
    expect(uri.scheme, 'mailto');
    expect(uri.path, 'aptechkin-app@yandex.ru');
    expect(uri.toString(), isNot(contains('+')));
    expect(Uri.decodeComponent(uri.query), 'subject=Аптечкин: вопрос');
  });
}
