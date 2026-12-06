import 'package:aptechka/core/ui/app_toast.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

/// Legal pages of the site (`web/legal/*.html`, published with the web
/// build): the privacy policy, the terms and the health-data consent.
enum LegalDocument {
  privacy('privacy.html', 'Политика конфиденциальности'),
  terms('terms.html', 'Пользовательское соглашение'),
  healthConsent(
    'health-consent.html',
    'Согласие на обработку данных о здоровье',
  );

  const LegalDocument(this.file, this.title);

  final String file;
  final String title;
}

/// Where the pages are. The web build — its own origin; the app — the site
/// of `APTECHKIN_SITE`, else the origin of `APTECHKIN_API` (the API and the
/// site share one address, see deploy/README.md). `null` — this build does
/// not know the site.
Uri? legalSite({
  bool web = kIsWeb,
  Uri? page,
  String site = const String.fromEnvironment('APTECHKIN_SITE'),
  String api = const String.fromEnvironment('APTECHKIN_API'),
}) {
  if (web) return (page ?? Uri.base).resolve('/');
  final configured = site.isNotEmpty ? site : api;
  if (configured.isEmpty) return null;
  final uri = Uri.tryParse(configured);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
  return uri.resolve('/');
}

Uri? legalUri(LegalDocument document, {Uri? site}) =>
    (site ?? legalSite())?.resolve('legal/${document.file}');

/// Opens [document] in the browser (a new tab in the web build).
Future<void> openLegal(BuildContext context, LegalDocument document) async {
  final uri = legalUri(document);
  var opened = false;
  if (uri != null) {
    try {
      opened = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
        webOnlyWindowName: '_blank',
      );
    } catch (_) {
      opened = false;
    }
  }
  if (!opened && context.mounted) {
    showAppToast(context, 'Не удалось открыть «${document.title}»');
  }
}
