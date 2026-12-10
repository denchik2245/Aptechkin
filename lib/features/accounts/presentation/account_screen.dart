import 'package:aptechka/core/platform/device_words.dart';
import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_field.dart';
import 'package:aptechka/core/ui/app_sheet.dart';
import 'package:aptechka/core/ui/app_toast.dart';
import 'package:aptechka/core/ui/form_section.dart';
import 'package:aptechka/core/ui/settings_list.dart';
import 'package:aptechka/core/ui/status_banner.dart';
import 'package:aptechka/core/utils/russian_count.dart';
import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
import 'package:aptechka/features/accounts/application/cloud_sync_controller.dart';
import 'package:aptechka/features/accounts/application/shared_kits_controller.dart';
import 'package:aptechka/features/accounts/domain/account_errors.dart';
import 'package:aptechka/features/accounts/domain/cloud_account.dart';
import 'package:aptechka/features/accounts/domain/cloud_sync_status.dart';
import 'package:aptechka/features/accounts/domain/shared_kit.dart';
import 'package:aptechka/features/accounts/presentation/sign_in_screen.dart';
import 'package:aptechka/features/settings/presentation/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// «Настройки / Аккаунт» (1160:25033): the profile card, the cloud banner
/// — «Всё сохранено» (1160:25109) or «Не удалось сохранить в облаке»
/// (1160:25265) — then «Выйти из аккаунта» and «Удалить аккаунт». Not
/// signed in — the sign-in screen. An account without the cloud (only the
/// operator's account has it for now) shows «Нет соединения» when the
/// server does not answer.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accountProvider).asData?.value;
    final account = state?.account;
    if (state != null && account == null) return const SignInScreen();
    final palette = context.palette;
    final sync = ref.watch(cloudSyncProvider);
    return SettingsPage(
      title: 'Аккаунт',
      children: [
        if (account != null) ...[
          SettingsCard(
            padding: EdgeInsets.zero,
            child: AccountHeader(
              title: account.name,
              text: account.methodsLabel,
              initial: account.initial,
            ),
          ),
          if (sync.enabled)
            _CloudBanner(sync: sync)
          else if (account.needsConsent)
            // Not drawn: the cloud waits for the signed health-data consent.
            StatusBanner(
              tone: StatusBannerTone.info,
              title: account.consentSigned
                  ? 'Обновилось согласие'
                  : 'Аптечки только ${onThisDevice()}',
              text:
                  'Чтобы хранить их в облаке, подпишите согласие на '
                  'обработку данных о здоровье.',
              actionLabel: 'Подписать',
              onAction: () => context.push(AppRoutes.settingsConsent),
            )
          else if (state!.offline)
            StatusBanner(
              tone: StatusBannerTone.warning,
              title: 'Нет соединения',
              text:
                  'Изменения в безопасности на телефоне. Аккаунт обновим, '
                  'когда появится интернет.',
              actionLabel: 'Повторить сейчас',
              onAction: () => ref.read(accountProvider.notifier).refresh(),
            ),
          SettingsGroup.icons(
            children: [
              SettingsRow(
                icon: 'logout',
                iconColor: palette.iconTileNeutral,
                title: 'Выйти из аккаунта',
                onTap: () => _signOut(context, ref),
              ),
              if (account.consentSigned)
                SettingsRow(
                  icon: 'lock',
                  iconColor: palette.iconTileNeutral,
                  title: 'Отозвать согласие',
                  subtitle: 'Облако выключится, аптечки останутся',
                  onTap: () => _revokeConsent(context, ref),
                ),
              SettingsRow(
                icon: 'trash',
                iconColor: palette.fail,
                title: 'Удалить аккаунт',
                titleColor: palette.fail,
                onTap: () => context.push(AppRoutes.settingsAccountDelete),
              ),
            ],
          ),
        ],
      ],
    );
  }

  /// «Выйти из аккаунта?» (1160:25345). Kits saved in the account leave
  /// the phone and come back after sign-in; without the cloud they stay.
  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final sync = ref.read(cloudSyncProvider);
    final cloud = sync.enabled && sync.hasKits;
    final unsaved =
        sync.pending ||
        sync.phase == CloudSyncPhase.failed ||
        ref.read(sharedKitsProvider).pending.isNotEmpty;
    final confirmed = await showAppSheet<bool>(
      context: context,
      title: 'Выйти из аккаунта?',
      subtitle: !cloud
          ? 'Аптечки останутся ${onThisDevice()} — с ними можно работать и '
                'без аккаунта.'
          : unsaved
          // Not drawn: the last changes have not reached the cloud.
          ? 'Последние изменения ещё не сохранены в облаке — нет связи. '
                'Если выйти сейчас, они пропадут. Аптечки уберём с этого '
                'телефона — после входа они вернутся.'
          : 'Всё сохранено в облаке. Аптечки уберём с этого телефона — после '
                'входа они вернутся. Участники общих аптечек ничего не '
                'потеряют.',
      builder: (sheetContext) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppButton.destructive(
            label: 'Выйти',
            onPressed: () => Navigator.of(sheetContext).pop(true),
          ),
          const SizedBox(height: 12),
          AppButton.secondary(
            label: 'Отмена',
            onPressed: () => Navigator.of(sheetContext).pop(false),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final accountId = ref.read(accountProvider).asData?.value.account?.id;
    await ref.read(accountProvider.notifier).signOut();
    // After signing out, so the sync no longer sees the account.
    if (cloud && accountId != null) {
      await ref
          .read(cloudSyncProvider.notifier)
          .leave(accountId, keepKits: false);
    }
    if (!context.mounted) return;
    context.go(AppRoutes.settings);
    showAppToast(context, 'Вы вышли из аккаунта');
  }

  /// «Отозвать согласие?» (not drawn): the server deletes the account's
  /// copy at once, the kits stay on this phone as its own.
  Future<void> _revokeConsent(BuildContext context, WidgetRef ref) async {
    final confirmed = await showAppSheet<bool>(
      context: context,
      title: 'Отозвать согласие?',
      subtitle:
          'Удалим аптечки из облака. На этом телефоне всё останется, а на '
          'других устройствах они больше не будут обновляться. Общие аптечки '
          'пропадут у участников, а чужие — у вас.',
      builder: (sheetContext) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppButton.destructive(
            label: 'Отозвать',
            onPressed: () => Navigator.of(sheetContext).pop(true),
          ),
          const SizedBox(height: 12),
          AppButton.secondary(
            label: 'Отмена',
            onPressed: () => Navigator.of(sheetContext).pop(false),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final accountId = ref.read(accountProvider).asData?.value.account?.id;
    try {
      await ref.read(accountProvider.notifier).revokeConsent();
    } on AccountApiException catch (error) {
      if (context.mounted) showAppToast(context, error.message);
      return;
    }
    if (accountId != null) {
      await ref
          .read(cloudSyncProvider.notifier)
          .leave(accountId, keepKits: true);
    }
    if (context.mounted) {
      showAppToast(context, 'Согласие отозвано, облако выключено');
    }
  }
}

/// «Настройки / Удаление аккаунта» (1160:25381): what is deleted, «Сначала
/// сохранить в файл», how the deletion is confirmed, «Удалить аккаунт» and
/// «Отмена». A sign-in older than ten minutes is confirmed with a code
/// from the letter (sheet, not drawn).
///
/// «Вы владелец общей аптечки» (1160:25454) is without «Передать владение»:
/// handing a kit over is not drawn.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() =>
      _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  bool _busy = false;

  Future<void> _delete() async {
    setState(() => _busy = true);
    final controller = ref.read(accountProvider.notifier);
    final accountId = ref.read(accountProvider).asData?.value.account?.id;
    try {
      await controller.deleteAccount();
      await _deleted(accountId);
    } on AccountApiException catch (error) {
      if (!mounted) return;
      if (!error.needsReauth) {
        showAppToast(context, error.message);
      } else if (await _confirmByCode()) {
        await _deleted(accountId);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Sends a code to the account's address and deletes after it is
  /// entered; `true` when the account is gone.
  Future<bool> _confirmByCode() async {
    final controller = ref.read(accountProvider.notifier);
    final EmailChallenge challenge;
    try {
      challenge = await controller.startReauth();
    } on AccountApiException catch (error) {
      if (mounted) showAppToast(context, error.message);
      return false;
    }
    if (!mounted) return false;
    final deleted = await showAppSheet<bool>(
      context: context,
      title: 'Подтвердите удаление',
      subtitle:
          'Отправили код на ${challenge.email}. Введите его — и аккаунт '
          'удалится.',
      builder: (_) => _DeleteCodeForm(challenge: challenge),
    );
    return deleted ?? false;
  }

  /// The cloud copy is gone; the kits stay on the phone as its own.
  Future<void> _deleted(String? accountId) async {
    if (accountId != null) {
      await ref
          .read(cloudSyncProvider.notifier)
          .leave(accountId, keepKits: true);
    }
    if (!mounted) return;
    context.go(AppRoutes.settings);
    showAppToast(context, 'Аккаунт удалён');
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final account = ref.watch(accountProvider).asData?.value.account;
    final owned = [
      for (final kit in ref.watch(sharedKitsProvider).kits.values)
        if (kit.role == KitRole.owner && kit.members.isNotEmpty) kit,
    ];
    return SettingsPage(
      title: 'Удаление аккаунта',
      children: [
        const AccountTextCard(
          title: 'Удалить аккаунт навсегда?',
          text:
              'Удалим аккаунт и всё, что в облаке: аптечки, курсы и историю '
              'приёма. Отменить это нельзя.',
        ),
        for (final kit in owned)
          StatusBanner(
            tone: StatusBannerTone.warning,
            title:
                'Вы владелец общей аптечки '
                '«${(kit.data['pharmacy']! as Map)['name']}»',
            text:
                'В ней ещё ${russianCount(kit.members.length, 'участник', 'участника', 'участников')}. '
                'Аптечка удалится и у них.',
          ),
        SettingsSection(
          footnote: account?.email == null
              ? 'Для подтверждения попросим ещё раз войти через Яндекс ID.'
              : 'Для подтверждения можем попросить код из письма на '
                    '${account!.email}.',
          child: SettingsGroup.icons(
            children: [
              SettingsRow(
                icon: 'file',
                iconColor: palette.success,
                title: 'Сначала сохранить в файл',
                subtitle: 'Данные останутся у вас',
                onTap: () => context.push(AppRoutes.settingsBackup),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppButton.destructive(
              label: 'Удалить аккаунт',
              onPressed: _busy || account == null ? null : _delete,
            ),
            const SizedBox(height: 12),
            AppButton.secondary(
              label: 'Отмена',
              onPressed: () => context.pop(),
            ),
          ],
        ),
      ],
    );
  }
}

/// The code field and «Удалить аккаунт» of the confirmation sheet; pops
/// `true` once the account is deleted.
class _DeleteCodeForm extends ConsumerStatefulWidget {
  const _DeleteCodeForm({required this.challenge});

  final EmailChallenge challenge;

  @override
  ConsumerState<_DeleteCodeForm> createState() => _DeleteCodeFormState();
}

class _DeleteCodeFormState extends ConsumerState<_DeleteCodeForm> {
  final _code = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (normalizeOneTimeCode(_code.text) == null) {
      setState(() => _error = 'Введите 6 цифр из письма');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final controller = ref.read(accountProvider.notifier);
    try {
      await controller.verify(widget.challenge, _code.text);
      await controller.deleteAccount();
      if (mounted) Navigator.of(context).pop(true);
    } on AccountApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final devCode = widget.challenge.devCode;
    final caption =
        _error ?? (devCode == null ? null : 'Тестовый адрес — код $devCode');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(
          label: 'Код',
          controller: _code,
          autofocus: true,
          placeholderWhenEmpty: true,
          maxLength: 7,
          keyboardType: TextInputType.number,
          textCapitalization: TextCapitalization.none,
          onSubmitted: (_) => _busy ? null : _submit(),
        ),
        if (caption != null) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: FieldCaption(caption, error: _error != null),
          ),
        ],
        const SizedBox(height: 16),
        AppButton.destructive(
          label: 'Удалить аккаунт',
          onPressed: _busy ? null : _submit,
        ),
      ],
    );
  }
}

/// «banner / ok» (1160:25109) or «banner / warning» (1160:25265) about the
/// account's copy of the kits. Without saved kits — an info banner to
/// choose them (not drawn).
class _CloudBanner extends ConsumerWidget {
  const _CloudBanner({required this.sync});

  final CloudSyncState sync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final savedAt = sync.savedAt;
    if (!sync.hasKits && sync.phase != CloudSyncPhase.syncing) {
      return StatusBanner(
        tone: StatusBannerTone.info,
        title: 'Аптечки пока только на телефоне',
        text: 'Выберите, какие сохранить в облаке.',
        actionLabel: 'Выбрать аптечки',
        onAction: () => context.push(AppRoutes.settingsSaveKits),
      );
    }
    if (sync.phase == CloudSyncPhase.failed) {
      return StatusBanner(
        tone: StatusBannerTone.warning,
        title: 'Не удалось сохранить в облаке',
        text: [
          sync.offline ? 'Нет соединения.' : 'Сервер не ответил.',
          'Изменения в безопасности на телефоне — отправим сами, когда '
              'появится интернет.',
          if (savedAt != null)
            'Последнее сохранение: ${cloudSavedLabel(savedAt, now)}.',
        ].join(' '),
        actionLabel: 'Повторить сейчас',
        onAction: () => ref.read(cloudSyncProvider.notifier).sync(),
      );
    }
    if (sync.pending || sync.phase == CloudSyncPhase.syncing) {
      return const StatusBanner(
        tone: StatusBannerTone.ok,
        title: 'Сохраняем в облаке',
        text: 'Аптечки будут доступны на всех ваших устройствах.',
      );
    }
    return StatusBanner(
      tone: StatusBannerTone.ok,
      title: 'Всё сохранено',
      text: [
        if (savedAt != null) '${_upperFirst(cloudSavedLabel(savedAt, now))}.',
        'Аптечки доступны на всех ваших устройствах.',
      ].join(' '),
    );
  }

  static String _upperFirst(String text) =>
      text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}

/// White card with an H3 title and Body/Small text 6 pt below («card» of
/// «Удаление аккаунта», 1160:25451).
class AccountTextCard extends StatelessWidget {
  const AccountTextCard({required this.title, required this.text, super.key});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: AppTypography.h3.copyWith(color: palette.textPrimary),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            text,
            style: AppTypography.bodySmall.copyWith(
              color: palette.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
