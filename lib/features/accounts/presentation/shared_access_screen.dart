import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/action_group.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_field.dart';
import 'package:aptechka/core/ui/app_segmented.dart';
import 'package:aptechka/core/ui/app_sheet.dart';
import 'package:aptechka/core/ui/app_toast.dart';
import 'package:aptechka/core/ui/form_section.dart';
import 'package:aptechka/core/ui/nav_bars.dart';
import 'package:aptechka/core/ui/status_banner.dart';
import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
import 'package:aptechka/features/accounts/application/shared_kits_controller.dart';
import 'package:aptechka/features/accounts/data/sign_in_return.dart';
import 'package:aptechka/features/accounts/domain/account_errors.dart';
import 'package:aptechka/features/accounts/domain/cloud_account.dart';
import 'package:aptechka/features/accounts/domain/shared_kit.dart';
import 'package:aptechka/features/accounts/domain/shared_kit_labels.dart';
import 'package:aptechka/features/accounts/domain/shared_kit_sync.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/domain/kit_operations.dart';
import 'package:aptechka/features/inventory/domain/pharmacy.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the phone's share sheet with the link; `true` when it was sent.
/// A provider, so tests answer without the system.
final shareLinkProvider = Provider<Future<bool> Function(String text)>(
  (ref) => (text) async {
    final result = await SharePlus.instance.share(
      ShareParams(text: text, mailToFallbackEnabled: false),
    );
    // A browser does not tell where the link went, only that the sheet was
    // closed without sending.
    return result.status != ShareResultStatus.dismissed;
  },
);

/// «Общий доступ / Участники» (1696:26046) and «Приглашение отправлено»
/// (1698:26059): the people, what they see, «Пригласить» (the owner) and
/// «Недавние изменения». Without an account or the consent — why it is
/// needed and the way to it (not drawn).
class SharedAccessScreen extends ConsumerStatefulWidget {
  const SharedAccessScreen({required this.kitId, super.key});

  final String kitId;

  @override
  ConsumerState<SharedAccessScreen> createState() => _SharedAccessScreenState();
}

class _SharedAccessScreenState extends ConsumerState<SharedAccessScreen> {
  /// The kit gets a new id when it is shared for the first time.
  late String _kitId = widget.kitId;

  SharedKitsController get _controller => ref.read(sharedKitsProvider.notifier);

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) _controller.sync();
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } on AccountApiException catch (error) {
      if (mounted) showAppToast(context, error.message, bottomOffset: 24);
    }
  }

  /// Sign-in or the consent first, then back here.
  Future<void> _openAccount(CloudAccount? account) async {
    await SignInReturn.set(AppRoutes.kitAccess(_kitId));
    if (!mounted) return;
    context.go(AppRoutes.settings);
    context.push(
      account == null ? AppRoutes.settingsSignIn : AppRoutes.settingsConsent,
    );
  }

  Future<void> _invite(Pharmacy kit, CloudAccount account) async {
    if (!await ensureAccountName(context, ref) || !mounted) return;
    final kitId = await showAppSheet<String>(
      context: context,
      title: 'Пригласить в «${kit.name}»',
      builder: (_) => _InviteForm(kitId: _kitId, onShared: (id) => _kitId = id),
    );
    if (mounted) setState(() => _kitId = kitId ?? _kitId);
  }

  Future<void> _openPerson(Pharmacy kit, KitPerson person) =>
      showAppSheet<void>(
        context: context,
        title: personName(person),
        builder: (sheetContext) => _PersonForm(
          kit: kit,
          person: person,
          onRole: (role) =>
              _run(() => _controller.setRole(kit.id, person.id, role)),
          onRemove: () async {
            Navigator.pop(sheetContext);
            await _run(() async {
              await _controller.removeMember(kit.id, person.id);
              if (mounted) {
                showAppToast(
                  context,
                  '${personName(person)} больше не видит «${kit.name}»',
                  bottomOffset: 24,
                );
              }
            });
          },
        ),
      );

  Future<void> _openInvite(Pharmacy kit, KitInvite invite) =>
      showAppSheet<void>(
        context: context,
        title: 'Приглашение по ссылке',
        subtitle: inviteSubtitle(invite, DateTime.now()),
        builder: (sheetContext) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppButton.secondary(
              label: 'Отозвать приглашение',
              onPressed: () async {
                Navigator.pop(sheetContext);
                await _run(() => _controller.revokeInvite(kit.id, invite.id));
              },
            ),
            const SizedBox(height: 12),
            _Note('Ссылка перестанет работать. Можно отправить новую.'),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final app = ref.watch(appControllerProvider).asData?.value;
    final kit = app?.kitById(_kitId);
    final shared = ref.watch(sharedKitsProvider);
    final accountState = ref.watch(accountProvider).asData?.value;
    final account = accountState?.account;
    final snapshot = shared.kits[_kitId];
    final now = DateTime.now();
    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            TitleNavBar(
              title: 'Общий доступ',
              onBack: () => context.canPop()
                  ? context.pop()
                  : context.go(AppRoutes.inventory),
            ),
            Expanded(
              child: kit == null
                  ? const SizedBox.shrink()
                  : Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: AppSpacing.maxContentWidth,
                        ),
                        child: ListView(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            16,
                            16,
                            34 + MediaQuery.paddingOf(context).bottom,
                          ),
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                'Аптечка «${kit.name}»',
                                style: AppTypography.h2.copyWith(
                                  color: palette.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            _people(kit, snapshot, shared.accountId, now),
                            const SizedBox(height: 12),
                            const StatusBanner(
                              tone: StatusBannerTone.info,
                              title: 'Что видят участники',
                              text:
                                  'Только эту аптечку: лекарства, места '
                                  'и сроки. Ваши курсы лечения и другие '
                                  'аптечки им не видны',
                            ),
                            if (kit.isOwn) ...[
                              const SizedBox(height: 12),
                              ..._inviteBlock(
                                kit,
                                account,
                                available: accountState?.available ?? true,
                              ),
                            ],
                            if (snapshot != null &&
                                snapshot.changes.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Text(
                                'Недавние изменения',
                                style: AppTypography.labelLarge.copyWith(
                                  color: palette.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 12),
                              ActionGroup(
                                children: [
                                  for (final change in snapshot.changes.take(5))
                                    _changeRow(
                                      change,
                                      shared.accountId,
                                      now,
                                      exists: app!.medicines.any(
                                        (item) => item.id == change.medicineId,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _changeRow(
    KitChange change,
    String? me,
    DateTime now, {
    required bool exists,
  }) => ActionRow(
    title: changeTitle(change),
    subtitle: changeSubtitle(change, me, now),
    trailing: exists ? null : const SizedBox.shrink(),
    onTap: exists
        ? () => context.push(AppRoutes.medicine(change.medicineId))
        : null,
  );

  Widget _people(
    Pharmacy kit,
    SharedKitSnapshot? snapshot,
    String? me,
    DateTime now,
  ) {
    if (snapshot == null) {
      return ActionGroup(
        children: [
          ActionRow(
            title: kit.isOwn ? 'Вы' : kit.ownerLabel,
            subtitle: KitRole.owner.label,
            trailing: const SizedBox.shrink(),
            onTap: null,
          ),
        ],
      );
    }
    final owner = snapshot.role == KitRole.owner;
    return ActionGroup(
      children: [
        for (final person in snapshot.people)
          ActionRow(
            title: person.id == me ? 'Вы' : personName(person),
            subtitle: personSubtitle(person),
            // Only the owner changes the rights of others.
            trailing: owner && person.id != me ? null : const SizedBox.shrink(),
            onTap: owner && person.id != me
                ? () => _openPerson(kit, person)
                : null,
          ),
        for (final invite in snapshot.invites)
          ActionRow(
            title: 'Приглашение по ссылке',
            subtitle: inviteSubtitle(invite, now),
            onTap: () => _openInvite(kit, invite),
          ),
      ],
    );
  }

  List<Widget> _inviteBlock(
    Pharmacy kit,
    CloudAccount? account, {
    required bool available,
  }) {
    if (!available) {
      return const [_Note('В этой версии общий доступ недоступен.')];
    }
    if (account != null && account.cloudEnabled) {
      return [
        AppButton(label: 'Пригласить', onPressed: () => _invite(kit, account)),
      ];
    }
    if (account != null && !account.needsConsent) {
      return const [_Note('Общий доступ пока недоступен для вашего аккаунта.')];
    }
    return [
      AppButton(
        label: account == null ? 'Войти и пригласить' : 'Подписать согласие',
        onPressed: () => _openAccount(account),
      ),
      const SizedBox(height: 12),
      _Note(
        account == null
            ? 'Чтобы аптечку видели другие, она хранится в облаке — для этого '
                  'нужен аккаунт.'
            : 'Чтобы аптечку видели другие, она хранится в облаке — для этого '
                  'нужно согласие на обработку данных о здоровье.',
      ),
    ];
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: TextAlign.center,
    style: AppTypography.bodySmall.copyWith(
      color: context.palette.textSecondary,
    ),
  );
}

const _roles = [KitRole.edit, KitRole.view];

/// «Общий доступ / Приглашение» (837:9914). When the link was not sent from
/// the share sheet (closed, or a computer without one), the sheet offers it
/// again and «Скопировать ссылку»: the server does not keep the link.
class _InviteForm extends ConsumerStatefulWidget {
  const _InviteForm({required this.kitId, required this.onShared});

  final String kitId;

  /// The kit's id after sharing, even if the sheet is closed by a swipe.
  final ValueChanged<String> onShared;

  @override
  ConsumerState<_InviteForm> createState() => _InviteFormState();
}

class _InviteFormState extends ConsumerState<_InviteForm> {
  KitRole _role = KitRole.edit;
  bool _busy = false;
  String? _error;
  String? _link;
  late String _kitId = widget.kitId;

  Future<void> _create() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(sharedKitsProvider.notifier)
          .invite(_kitId, _role);
      _kitId = result.kitId;
      widget.onShared(_kitId);
      if (!mounted) return;
      final origin = kIsWeb ? Uri.base : ref.read(accountApiProvider)!.baseUri;
      setState(() => _link = inviteLink(origin, result.invite.token!));
      await _share();
    } on AccountApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() async {
    var sent = false;
    try {
      sent = await ref.read(shareLinkProvider)(_link!);
    } catch (_) {
      // No share sheet here: the buttons stay.
    }
    if (sent && mounted) Navigator.pop(context, _kitId);
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _link!));
    if (!mounted) return;
    showAppToast(context, 'Ссылка скопирована', bottomOffset: 24);
    Navigator.pop(context, _kitId);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final link = _link;
    if (link != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Ссылка готова. Отправьте её одному человеку: после ответа она '
            'перестанет работать.',
            style: AppTypography.bodySmall.copyWith(
              color: palette.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          AppButton(label: 'Отправить ссылку', onPressed: _share),
          const SizedBox(height: 8),
          AppButton.secondary(label: 'Скопировать ссылку', onPressed: _copy),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSegmented(
          labels: [for (final role in _roles) role.label],
          selected: _roles.indexOf(_role),
          onChanged: (i) => setState(() => _role = _roles[i]),
        ),
        const SizedBox(height: 12),
        Text(
          roleHint(_role),
          style: AppTypography.bodySmall.copyWith(color: palette.textSecondary),
        ),
        const SizedBox(height: 12),
        AppButton(
          label: 'Отправить приглашение',
          onPressed: _busy ? null : _create,
        ),
        const SizedBox(height: 12),
        if (_error case final error?)
          FieldCaption(error, error: true)
        else
          const _Note('Ссылка действует 7 дней. Для входа нужен аккаунт.'),
      ],
    );
  }
}

/// «Общий доступ / Участник» (1695:25632): the rights, what the person did
/// and «Закрыть доступ».
class _PersonForm extends StatefulWidget {
  const _PersonForm({
    required this.kit,
    required this.person,
    required this.onRole,
    required this.onRemove,
  });

  final Pharmacy kit;
  final KitPerson person;
  final ValueChanged<KitRole> onRole;
  final VoidCallback onRemove;

  @override
  State<_PersonForm> createState() => _PersonFormState();
}

class _PersonFormState extends State<_PersonForm> {
  late KitRole _role = widget.person.role;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppSegmented(
        labels: [for (final role in _roles) role.label],
        selected: _roles.indexOf(_role),
        onChanged: (i) {
          if (_roles[i] == _role) return;
          setState(() => _role = _roles[i]);
          widget.onRole(_role);
        },
      ),
      const SizedBox(height: 12),
      Text(
        (_role == KitRole.view
                ? 'Может смотреть лекарства, места и сроки.'
                : 'Может добавлять и списывать лекарства, менять места и '
                      'сроки.') +
            personDetails(widget.person, DateTime.now()),
        style: AppTypography.bodySmall.copyWith(
          color: context.palette.textSecondary,
        ),
      ),
      const SizedBox(height: 12),
      AppButton.secondary(label: 'Закрыть доступ', onPressed: widget.onRemove),
      const SizedBox(height: 12),
      _Note(
        '${personName(widget.person)} больше не увидит «${widget.kit.name}». '
        'Добавленные лекарства останутся.',
      ),
    ],
  );
}

/// Members see each other's names: asks for one while the account still
/// has the server's «Мой аккаунт» (not drawn). `true` — there is a name.
Future<bool> ensureAccountName(BuildContext context, WidgetRef ref) async {
  final account = ref.read(accountProvider).asData?.value.account;
  if (account == null) return false;
  if (account.name != CloudAccount.defaultName) return true;
  final named = await showAppSheet<bool>(
    context: context,
    title: 'Как вас зовут?',
    subtitle: 'Имя увидят участники общей аптечки.',
    builder: (_) => const _NameForm(),
  );
  return named ?? false;
}

class _NameForm extends ConsumerStatefulWidget {
  const _NameForm();

  @override
  ConsumerState<_NameForm> createState() => _NameFormState();
}

class _NameFormState extends ConsumerState<_NameForm> {
  final _name = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(accountProvider.notifier).rename(_name.text);
      if (mounted) Navigator.pop(context, true);
    } on AccountApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppField(
        label: 'Имя',
        controller: _name,
        autofocus: true,
        placeholderWhenEmpty: true,
        textCapitalization: TextCapitalization.words,
        onSubmitted: (_) => _busy ? null : _save(),
      ),
      if (_error case final error?) ...[
        const SizedBox(height: 8),
        FieldCaption(error, error: true),
      ],
      const SizedBox(height: 12),
      AppButton(label: 'Продолжить', onPressed: _busy ? null : _save),
    ],
  );
}
