import 'package:aptechka/core/ui/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

/// The support address: the same Yandex mailbox that sends sign-in codes
/// (decision of the user 2026-12-07, see docs/launch.md).
const supportEmail = 'aptechkin-app@yandex.ru';

/// `mailto:` with the subject filled in. Spaces are `%20`, not `+`: mail
/// apps show a `+` as is.
Uri supportMailUri({String subject = 'Аптечкин: вопрос'}) =>
    Uri.parse('mailto:$supportEmail?subject=${Uri.encodeComponent(subject)}');

/// «Написать в поддержку»: opens the mail app; without one the address is
/// copied and a toast says so.
Future<void> writeToSupport(BuildContext context) async {
  var opened = false;
  try {
    opened = await launchUrl(supportMailUri());
  } catch (_) {
    opened = false;
  }
  if (opened || !context.mounted) return;
  await Clipboard.setData(const ClipboardData(text: supportEmail));
  if (context.mounted) {
    showAppToast(context, 'Адрес скопирован: $supportEmail');
  }
}
