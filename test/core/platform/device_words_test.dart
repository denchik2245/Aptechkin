import 'package:aptechka/core/platform/device_words.dart';
import 'package:aptechka/core/ui/app_toast.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('web data lives in the browser, not on the phone', () {
    expect(onThisDevice(web: false), 'на этом телефоне');
    expect(onThisDevice(web: true), 'в этом браузере');
    expect(ofThisDevice(web: true), 'этого браузера');
  });

  test('a toast with «Отменить» stays longer', () {
    expect(toastDuration(hasAction: true), const Duration(seconds: 8));
    expect(toastDuration(hasAction: false), const Duration(seconds: 4));
  });
}
