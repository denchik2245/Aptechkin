import 'package:aptechka/core/platform/device_words.dart';
import 'package:aptechka/core/widgets/app_icon_image.dart';
import 'package:aptechka/app/app_info.dart';
import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/platform/legal_links.dart';
import 'package:aptechka/core/ui/settings_list.dart';
import 'package:aptechka/features/settings/presentation/settings_page.dart';
import 'package:flutter/material.dart';

/// «Настройки / О приложении» (1161:25515). The legal rows have no icons
/// and open the site's pages (`web/legal/`); the consent row is not drawn.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final note = AppTypography.bodySmall.copyWith(color: palette.textSecondary);
    return SettingsPage(
      title: 'О приложении',
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            children: [
              const AppIconImage(size: 72, radius: 18),
              const SizedBox(height: 8),
              Text(
                'Аптечкин',
                style: AppTypography.h2.copyWith(color: palette.textPrimary),
              ),
              const SizedBox(height: 8),
              Text('Версия ${AppInfo.version} (${AppInfo.build})', style: note),
            ],
          ),
        ),
        SettingsCard(
          child: Text(
            'Помогает вести учёт лекарств дома и следовать назначенному '
            'расписанию. Не заменяет консультацию врача: схему лечения '
            'назначает специалист.',
            style: note,
          ),
        ),
        SettingsSection(
          title: 'Ваши данные',
          child: SettingsCard(
            child: Text(
              'Без входа всё хранится только ${onThisDevice()}, со входом — ещё '
              'и в облаке, в вашем аккаунте. Делиться можно отдельной '
              'аптечкой: курсы лечения и история приёма видны только вам.',
              style: note,
            ),
          ),
        ),
        SettingsGroup(
          children: [
            for (final document in LegalDocument.values)
              SettingsRow(
                title: document == LegalDocument.healthConsent
                    ? 'Согласие на данные о здоровье'
                    : document.title,
                onTap: () => openLegal(context, document),
              ),
            SettingsRow(
              title: 'Лицензии',
              onTap: () => showLicensePage(
                context: context,
                applicationName: 'Аптечкин',
                applicationVersion: AppInfo.version,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
