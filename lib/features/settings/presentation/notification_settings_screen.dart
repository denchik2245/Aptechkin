import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/platform/app_settings.dart';
import 'package:aptechka/core/platform/notification_access.dart';
import 'package:aptechka/core/ui/date_time_sheets.dart';
import 'package:aptechka/core/ui/app_segmented.dart';
import 'package:aptechka/core/ui/radio_card.dart';
import 'package:aptechka/core/ui/settings_list.dart';
import 'package:aptechka/core/ui/status_banner.dart';
import 'package:aptechka/core/ui/weekday_row.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/onboarding/presentation/onboarding_widgets.dart';
import 'package:aptechka/features/settings/domain/app_settings.dart';
import 'package:aptechka/features/settings/domain/settings_summary.dart';
import 'package:aptechka/features/settings/presentation/settings_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// «Настройки / Уведомления» (1157:24014). When the phone keeps the
/// notifications from coming, a warning banner leads and the settings below
/// are dimmed but still change: «выключены на телефоне» on Android
/// (1157:24166) and «iPhone, не на экране «Домой»» in a Safari tab
/// (1900:29995). The web version from the home screen (and other browsers
/// with Web Push) asks for the permission by «Включить уведомления» or says
/// it was refused — not in Figma, the texts follow the Android banner. The
/// phone state is read again when the app comes back from the phone
/// settings.
class NotificationSettingsScreen extends ConsumerStatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  ConsumerState<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends ConsumerState<NotificationSettingsScreen> {
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: () => ref.invalidate(notificationAccessProvider),
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider).asData?.value;
    if (state == null) {
      return const SettingsPage(title: 'Уведомления', children: []);
    }
    final settings = state.settings;
    final access =
        ref.watch(notificationAccessProvider).asData?.value ??
        NotificationAccess.allowed;
    final banner = switch (access) {
      NotificationAccess.allowed => null,
      NotificationAccess.blockedOnPhone => const StatusBanner(
        tone: StatusBannerTone.warning,
        title: 'Уведомления выключены на телефоне',
        text:
            'Напоминания о приёме и сводка не придут. Ваш выбор ниже '
            'сохранится и заработает, когда уведомления включат.',
        actionLabel: 'Открыть настройки',
        onAction: openNotificationSettings,
      ),
      NotificationAccess.iphoneNotOnHomeScreen => StatusBanner(
        tone: StatusBannerTone.warning,
        title: 'Уведомления на iPhone',
        text:
            'Приходят, только если добавить Аптечкин на экран «Домой». Ваш '
            'выбор ниже сохранится.',
        actionLabel: 'Как добавить',
        onAction: () => context.push(AppRoutes.notificationsPrompt),
      ),
      NotificationAccess.webNotAsked => StatusBanner(
        tone: StatusBannerTone.info,
        title: 'Уведомления не включены',
        text:
            'Разрешите их, чтобы приходили напоминания о приёме и сводка '
            'по аптечкам.',
        actionLabel: 'Включить уведомления',
        // The request goes out straight from the tap: an iPhone asks only
        // then.
        onAction: () => requestNotificationPermission().whenComplete(
          () => ref.invalidate(notificationAccessProvider),
        ),
      ),
      NotificationAccess.webDenied => StatusBanner(
        tone: StatusBannerTone.warning,
        title: 'Уведомления запрещены',
        text: defaultTargetPlatform == TargetPlatform.iOS
            ? 'Напоминания о приёме и сводка не придут. Разрешите их в '
                  'Настройках iPhone → Уведомления → Аптечкин.'
            : 'Напоминания о приёме и сводка не придут. Разрешите '
                  'уведомления для этого сайта в настройках браузера.',
      ),
      NotificationAccess.webUnsupported => const StatusBanner(
        tone: StatusBannerTone.warning,
        title: 'Браузер не присылает уведомления',
        text:
            'Напоминания о приёме и сводка приходят в приложении на Android '
            'и на iPhone, если добавить Аптечкин на экран «Домой».',
      ),
    };
    final sections = [
      SettingsSection(
        // Web pushes come from the server, which keeps no names of
        // medicines: there is nothing to choose for the lock screen.
        footnote: kIsWeb
            ? 'О каждом приёме по расписанию курса — без названий '
                  'лекарств: «Время приёма лекарства · 08:00». Подробности — '
                  'в приложении.'
            : 'О каждом приёме по расписанию курса. Время и дозу меняют '
                  'в курсе, в разделе «Лечение».',
        child: SettingsGroup(
          children: [
            SettingsRow(
              icon: 'pill',
              title: 'Приём лекарств',
              trailing: SettingsTrailing.toggle,
              toggled: settings.intakeSchedule,
              onChanged: (value) => saveSettings(
                context,
                ref,
                (s) => s.copyWith(intakeSchedule: value),
              ),
            ),
            if (!kIsWeb)
              SettingsRow(
                title: 'На экране блокировки',
                subtitle: lockScreenLabel(settings),
                onTap: () => context.push(AppRoutes.settingsLockScreen),
              ),
          ],
        ),
      ),
      SettingsSection(
        title: 'Проверка аптечек',
        footnote:
            'Одно уведомление, только если что-то истекло, скоро истечёт '
            'или заканчивается. О курсах лечения напоминаем отдельно.',
        child: SettingsGroup(
          children: [
            SettingsRow(
              icon: 'calendar',
              title: 'Сводка по аптечкам',
              trailing: SettingsTrailing.toggle,
              toggled: settings.digestEnabled,
              onChanged: (value) => saveSettings(
                context,
                ref,
                (s) => s.copyWith(digestEnabled: value),
              ),
            ),
            SettingsRow(
              title: 'Когда присылать',
              value: digestWhenLabel(settings),
              onTap: () => context.push(AppRoutes.settingsDigest),
            ),
            SettingsRow(
              title: 'Когда предупреждать',
              subtitle: thresholdsLabel(settings),
              onTap: () => context.push(AppRoutes.settingsThresholds),
            ),
          ],
        ),
      ),
    ];
    return SettingsPage(
      title: 'Уведомления',
      children: [
        if (banner != null) ...[
          banner,
          for (final section in sections)
            Opacity(opacity: 0.45, child: section),
        ] else ...[
          ...sections,
          SettingsSection(
            title: 'Так выглядит сводка',
            child: PushPreview(
              width: null,
              title: 'Проверьте аптечки',
              // Web pushes carry no names: the server sends this text.
              body: kIsWeb
                  ? 'Есть что проверить — подробности в Аптечкине'
                  : kitDigestText(state, DateTime.now()) ?? _digestExample,
            ),
          ),
        ],
      ],
    );
  }
}

/// The push of 1157:24152, when the kits have nothing to check now.
const _digestExample =
    'В «Доме» 1 истёк, 2 скоро, 1 заканчивается. Ещё в 3 аптечках';

/// «Настройки / На экране блокировки» (1891:29880): what intake and stock
/// notifications show; applies on tap, without «Сохранить».
class LockScreenScreen extends ConsumerWidget {
  const LockScreenScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appControllerProvider).asData?.value.settings;
    if (settings == null) {
      return const SettingsPage(title: 'На экране блокировки', children: []);
    }
    void choose(bool details) => saveSettings(
      context,
      ref,
      (s) => s.copyWith(lockScreenDetails: details),
    );
    final details = settings.lockScreenDetails;
    return SettingsPage(
      title: 'На экране блокировки',
      children: [
        SettingsSection(
          title: 'Что показывать в уведомлениях',
          footnote: 'Касается напоминаний о приёме и запасе на этом телефоне.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RadioCard(
                title: 'Название, доза и человек',
                subtitle:
                    'Например, «Я · Ибупрофен, 200 мг · 13:00 · 1 таблетка»',
                selected: details,
                onTap: () => choose(true),
              ),
              const SizedBox(height: 8),
              RadioCard(
                title: 'Без названий и доз',
                subtitle:
                    'Видно только, что пора принять лекарство или пополнить '
                    'запас',
                selected: !details,
                onTap: () => choose(false),
              ),
            ],
          ),
        ),
        SettingsSection(
          title: 'Так будет выглядеть',
          child: details
              ? const PushPreview(
                  width: null,
                  title: 'Я · Ибупрофен, 200 мг',
                  body: '13:00 · 1 таблетка',
                )
              : const PushPreview(
                  width: null,
                  title: 'Время приёма лекарства',
                  body: '13:00 · Откройте Аптечкин, чтобы отметить приём',
                ),
        ),
      ],
    );
  }
}

/// «Настройки / Когда присылать сводку» (1157:24312).
class DigestScheduleScreen extends ConsumerWidget {
  const DigestScheduleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appControllerProvider).asData?.value.settings;
    if (settings == null) {
      return const SettingsPage(title: 'Когда присылать', children: []);
    }
    void save(AppSettings Function(AppSettings) update) =>
        saveSettings(context, ref, update);
    return SettingsPage(
      title: 'Когда присылать',
      children: [
        SettingsSection(
          title: 'Как часто',
          child: AppSegmented(
            small: true,
            labels: const ['Каждый день', 'Раз в неделю', 'Раз в месяц'],
            selected: settings.digestFrequency.index,
            onChanged: (index) => save(
              (s) => s.copyWith(digestFrequency: DigestFrequency.values[index]),
            ),
          ),
        ),
        if (settings.digestFrequency == DigestFrequency.weekly)
          SettingsSection(
            title: 'День недели',
            child: WeekdayRow(
              selected: {settings.digestWeekday},
              onTap: (day) => save((s) => s.copyWith(digestWeekday: day)),
            ),
          ),
        SettingsSection(
          child: SettingsGroup(
            children: [
              SettingsRow(
                title: 'Время',
                value: timeLabel(settings.digestMinutes),
                onTap: () async {
                  final picked = await showTimeSheet(
                    context,
                    title: 'Время сводки',
                    initial: TimeOfDay(
                      hour: settings.digestMinutes ~/ 60,
                      minute: settings.digestMinutes % 60,
                    ),
                  );
                  if (picked != null && context.mounted) {
                    save(
                      (s) => s.copyWith(
                        digestMinutes: picked.hour * 60 + picked.minute,
                      ),
                    );
                  }
                },
              ),
            ],
          ),
        ),
        StatusBanner(
          tone: StatusBannerTone.info,
          title: nextDigestLabel(nextDigest(settings, DateTime.now())),
          text: 'Придёт, только если в аптечках есть что проверить.',
        ),
      ],
    );
  }
}
