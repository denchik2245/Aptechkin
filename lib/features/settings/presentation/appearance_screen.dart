import 'dart:math' as math;

import 'package:aptechka/core/ui/settings_list.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/presentation/widgets/package_card.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:aptechka/features/medicines/domain/medicine_purpose.dart';
import 'package:aptechka/features/settings/domain/app_settings.dart';
import 'package:aptechka/features/settings/domain/settings_summary.dart';
import 'package:aptechka/features/settings/presentation/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// «Настройки / Оформление» (1159:24373): theme, text size and a real
/// medicine card that shows the chosen size right away. Hidden for now:
/// the app is light-only with the phone's text size (decision of the user
/// 2026-12-02); add the route and the settings row back with the dark theme.
class AppearanceScreen extends ConsumerWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appControllerProvider).asData?.value.settings;
    if (settings == null) {
      return const SettingsPage(title: 'Оформление', children: []);
    }
    return SettingsPage(
      title: 'Оформление',
      children: [
        SettingsSection(
          title: 'Тема',
          child: SettingsGroup(
            children: [
              for (final appearance in AppAppearance.values)
                SettingsRow(
                  title: appearanceLabel(appearance),
                  trailing: appearance == settings.appearance
                      ? SettingsTrailing.check
                      : SettingsTrailing.none,
                  onTap: () => saveSettings(
                    context,
                    ref,
                    (s) => s.copyWith(appearance: appearance),
                  ),
                ),
            ],
          ),
        ),
        SettingsSection(
          title: 'Размер текста',
          child: SettingsGroup(
            children: [
              for (final scale in AppSettings.textScaleChoices)
                SettingsRow(
                  title: textScaleLabel(scale),
                  trailing: scale == settings.textScale
                      ? SettingsTrailing.check
                      : SettingsTrailing.none,
                  onTap: () => saveSettings(
                    context,
                    ref,
                    (s) => s.copyWith(textScale: scale),
                  ),
                ),
            ],
          ),
        ),
        SettingsSection(
          title: 'Так будет выглядеть',
          footnote: 'Действует только на этом телефоне.',
          child: ExcludeSemantics(
            child: IgnorePointer(
              child: PackageCard(
                package: _sample(DateTime.now(), settings.expiryWarningDays),
                now: DateTime.now(),
                warningDays: settings.expiryWarningDays,
                onTap: () {},
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// «Так будет выглядеть» (1896:29992): «Ибупрофен 200 мг · Срок до 22
/// сентября · Сумка в прихожей · Температура · 4 таблетки», a «скоро»
/// card at any «Когда предупреждать» threshold.
Medicine _sample(DateTime now, int warningDays) => Medicine(
  id: 'appearance-sample',
  name: 'Ибупрофен',
  activeIngredient: 'Ибупрофен',
  form: 'Таблетки',
  dosage: '200 мг',
  quantity: 4,
  unit: 'таблеток',
  location: 'Сумка в прихожей',
  expiryDate: DateTime(
    now.year,
    now.month,
    now.day + math.min(12, warningDays),
  ),
  purposes: const [MedicinePurpose.fever],
);
