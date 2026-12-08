import 'package:flutter/foundation.dart';

/// Where data without an account lives. In the web version it belongs to
/// the browser, not the phone: another browser on the same phone does not
/// see it, and clearing site data removes it.
String onThisDevice({bool web = kIsWeb}) =>
    web ? 'в этом браузере' : 'на этом телефоне';

/// «этого телефона» / «этого браузера».
String ofThisDevice({bool web = kIsWeb}) =>
    web ? 'этого браузера' : 'этого телефона';
