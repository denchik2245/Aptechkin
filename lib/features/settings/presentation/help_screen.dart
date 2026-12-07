import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/platform/support_mail.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_sheet.dart';
import 'package:aptechka/core/ui/settings_list.dart';
import 'package:aptechka/core/utils/russian_count.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/settings/presentation/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// A button of an answer: the label and what it opens.
typedef _Action = ({String label, void Function(BuildContext context) open});

/// One «Частые вопросы» answer: text, the main button and maybe a grey one.
class _Answer {
  const _Answer(this.question, this.text, this.action, {this.secondary});
  final String question;
  final String text;
  final _Action action;
  final _Action? secondary;
}

/// «Настройки / Помощь» (1161:25365). Each answer opens in a sheet over the
/// list with buttons to the right section, as in «почему не приходят
/// напоминания» (1907:30096) and «как перенести аптечку» (1907:30146); the
/// other three follow them.
class HelpScreen extends ConsumerWidget {
  const HelpScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days =
        ref
            .watch(appControllerProvider)
            .asData
            ?.value
            .settings
            .expiryWarningDays ??
        30;
    final answers = [
      _Answer(
        'Как перенести аптечку на новый телефон',
        'Проще всего — войти в аккаунт: на новом телефоне войдите в тот же '
            'аккаунт, и аптечки появятся сами.\n'
            'Без аккаунта — создайте резервную копию в файл, перешлите её себе '
            'и на новом телефоне выберите «Восстановить из файла».',
        (
          label: 'Войти в аккаунт',
          open: (context) => context.push(AppRoutes.settingsSignIn),
        ),
        secondary: (
          label: 'Резервная копия',
          open: (context) => context.push(AppRoutes.settingsBackup),
        ),
      ),
      _Answer(
        'Почему не приходят напоминания',
        'Проверьте по порядку:\n'
            '• уведомления Аптечкина включены в настройках телефона;\n'
            '• в «Настройки → Уведомления» включён «Приём лекарств»;\n'
            '• в курсе включено «Напоминать о приёме» и указано время;\n'
            '• на iPhone Аптечкин добавлен на экран «Домой» — иначе Safari '
            'уведомления не присылает.',
        (
          label: 'Открыть уведомления',
          open: (context) => context.push(AppRoutes.settingsNotifications),
        ),
      ),
      _Answer(
        'Как работает общая аптечка',
        'Общей аптечкой пользуются несколько человек: у всех те же лекарства, '
            'и изменения появляются у каждого сами. Пригласить можно из меню '
            'аптечки — для этого нужен аккаунт.\n'
            'Курсы лечения и история приёма видны только вам.',
        (
          label: 'Открыть аптечки',
          open: (context) => context.go(AppRoutes.kits),
        ),
      ),
      _Answer(
        'Когда лекарство «Скоро истекает»',
        'Когда до конца срока годности остаётся меньше выбранного порога — '
            'сейчас за ${russianCount(days, 'день', 'дня', 'дней')}. Если '
            'указан срок после вскрытия, учитываем и его.',
        (
          label: 'Изменить порог',
          open: (context) => context.push(AppRoutes.settingsThresholds),
        ),
      ),
      _Answer(
        'Код на упаковке не считывается',
        'Наведите камеру на квадратный код или штрихкод на упаковке и держите '
            'телефон ровно, при хорошем свете. Если код всё равно не '
            'считывается, найдите лекарство по названию.',
        (
          label: 'Найти по названию',
          open: (context) => context.push(AppRoutes.medicineSelect),
        ),
      ),
    ];
    return SettingsPage(
      title: 'Помощь',
      children: [
        SettingsSection(
          title: 'Частые вопросы',
          child: SettingsGroup(
            children: [
              for (final answer in answers)
                SettingsRow(
                  title: answer.question,
                  onTap: () => _show(context, answer),
                ),
            ],
          ),
        ),
        // Not in Figma: the support address appeared at launch
        // (docs/launch.md, 2026-12-07).
        SettingsSection(
          title: 'Не нашли ответ?',
          child: SettingsGroup(
            children: [
              SettingsRow(
                title: 'Написать в поддержку',
                subtitle: supportEmail,
                onTap: () => writeToSupport(context),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _show(BuildContext context, _Answer answer) => showAppSheet<void>(
    context: context,
    title: answer.question,
    subtitle: answer.text,
    builder: (sheetContext) {
      VoidCallback open(_Action action) => () {
        Navigator.of(sheetContext).pop();
        action.open(context);
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppButton(label: answer.action.label, onPressed: open(answer.action)),
          if (answer.secondary case final secondary?) ...[
            const SizedBox(height: 12),
            AppButton.secondary(
              label: secondary.label,
              onPressed: open(secondary),
            ),
          ],
        ],
      );
    },
  );
}
