import 'package:shared_preferences/shared_preferences.dart';

/// Where to go once the person has signed in and signed the consent: back
/// to the invitation or to «Общий доступ». Kept on the device: while the
/// person reads the code in the mail app, the browser may reload the page.
abstract final class SignInReturn {
  static const _key = 'aptechka_after_sign_in_v1';

  static Future<void> set(String location) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setStringList(_key, [
      location,
      '${DateTime.now().millisecondsSinceEpoch}',
    ]);
  }

  /// The place, once; `null` — none, or it is more than an hour old.
  static Future<String?> take() async {
    final location = await peek();
    await clear();
    return location;
  }

  static Future<String?> peek() async {
    final preferences = await SharedPreferences.getInstance();
    final stored = preferences.getStringList(_key);
    if (stored == null || stored.length != 2) return null;
    final at = int.tryParse(stored[1]) ?? 0;
    final age = DateTime.now().millisecondsSinceEpoch - at;
    return age < Duration.millisecondsPerHour ? stored[0] : null;
  }

  static Future<void> clear() async =>
      (await SharedPreferences.getInstance()).remove(_key);
}
