import 'package:aptechka/core/platform/device_words.dart';
import 'package:aptechka/app/app_info.dart';
import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/platform/notification_access.dart';
import 'package:aptechka/core/ui/settings_list.dart';
import 'package:aptechka/core/widgets/async_value_view.dart';
import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
import 'package:aptechka/features/accounts/application/cloud_sync_controller.dart';
import 'package:aptechka/features/accounts/domain/cloud_sync_status.dart';
import 'package:aptechka/features/demo/demo_bar.dart';
import 'package:aptechka/features/demo/demo_mode.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/settings/data/backup_files.dart';
import 'package:aptechka/features/settings/domain/settings_summary.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// «Настройки / Главная — без входа» (1155:23726): the «Войти в аккаунт»
/// card, one «Уведомления» row («Запрещены на телефоне» in
/// `system/warning` when the phone blocks them), «Когда предупреждать»,
/// «Резервная копия» and the rest. Signed in — «Главная — с аккаунтом»
/// (1155:23941): the name, address and save status — «Всё сохранено в
/// облаке · сегодня в 10:30» (green) or «Не сохранено в облаке · нет
/// интернета» (orange); «Сохранено только на этом телефоне» while the
/// account keeps no kits.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        bottom: false,
        child: AsyncValueView(
          value: ref.watch(appControllerProvider),
          data: (state) => ValueListenableBuilder<DateTime?>(
            valueListenable: BackupStore.lastSavedAt,
            builder: (context, lastSaved, _) {
              final demo = DemoMode.current;
              final settings = state.settings;
              final now = DateTime.now();
              final account = ref.watch(accountProvider).asData?.value.account;
              final cloud = cloudStatusLine(ref.watch(cloudSyncProvider), now);
              final access = ref
                  .watch(notificationAccessProvider)
                  .asData
                  ?.value;
              final blocked =
                  access == NotificationAccess.blockedOnPhone ||
                  access == NotificationAccess.webDenied;
              return Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSpacing.maxContentWidth,
                  ),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 20, 16, 132),
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'Настройки',
                          style: AppTypography.h1.copyWith(
                            color: palette.textHeading,
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (demo != null) ...[
                        DemoBar(demo),
                        const SizedBox(height: 12),
                        SettingsAccountCard(
                          title: 'Начать пользоваться',
                          text: 'Открыть обычную версию без демонстрационных записей',
                          status: 'Примеры сохраняются только в этой вкладке',
                          statusColor: palette.textSecondary,
                          onTap: demo.openApp,
                        ),
                      ] else if (account == null)
                        SettingsAccountCard(
                          title: 'Войти в аккаунт',
                          text:
                              'Аптечки сохранятся в облаке и появятся на новом '
                              'телефоне',
                          status: 'Сохранено только ${onThisDevice()}',
                          statusColor: palette.warning,
                          onTap: () => context.push(AppRoutes.settingsSignIn),
                        )
                      else
                        SettingsAccountCard(
                          title: account.name,
                          text: account.methodsLabel,
                          initial: account.initial,
                          status: cloud.text,
                          statusColor: cloud.ok
                              ? palette.success
                              : palette.warning,
                          onTap: () => context.push(AppRoutes.settingsAccount),
                        ),
                      const SizedBox(height: 24),
                      SettingsSection(
                        title: 'Напоминания и предупреждения',
                        child: SettingsGroup.icons(
                          children: [
                            if (demo == null)
                              SettingsRow(
                                icon: 'bell',
                                title: 'Уведомления',
                                subtitle: blocked
                                    ? 'Запрещены на телефоне'
                                    : notificationsSummary(settings),
                                subtitleColor: blocked ? palette.warning : null,
                                onTap: () => context.push(
                                  AppRoutes.settingsNotifications,
                                ),
                              ),
                            SettingsRow(
                              icon: 'clock',
                              iconColor: palette.warning,
                              title: 'Когда предупреждать',
                              subtitle: thresholdsLabel(settings),
                              onTap: () =>
                                  context.push(AppRoutes.settingsThresholds),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      if (demo == null) ...[
                        SettingsSection(
                          title: 'Данные',
                          child: SettingsGroup.icons(
                            children: [
                              SettingsRow(
                                icon: 'file',
                                iconColor: palette.success,
                                title: 'Резервная копия',
                                value: lastBackupLabel(lastSaved, now),
                                onTap: () =>
                                    context.push(AppRoutes.settingsBackup),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                      ],
                      SettingsGroup.icons(
                        children: [
                          // «Оформление» (theme and text size) returns in a
                          // later update, with the dark theme.
                          SettingsRow(
                            icon: 'question',
                            iconColor: palette.iconTileNeutral,
                            title: 'Помощь',
                            onTap: () => context.push(AppRoutes.settingsHelp),
                          ),
                          SettingsRow(
                            icon: 'info',
                            iconColor: palette.iconTileNeutral,
                            title: 'О приложении',
                            value: AppInfo.version,
                            onTap: () => context.push(AppRoutes.settingsAbout),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
