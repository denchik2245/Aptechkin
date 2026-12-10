import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/app_toast.dart';
import 'package:aptechka/core/ui/illustrated_card.dart';
import 'package:aptechka/core/ui/nav_bars.dart';
import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
import 'package:aptechka/features/accounts/application/shared_kits_controller.dart';
import 'package:aptechka/features/accounts/data/sign_in_return.dart';
import 'package:aptechka/features/accounts/domain/account_errors.dart';
import 'package:aptechka/features/accounts/domain/shared_kit.dart';
import 'package:aptechka/features/accounts/presentation/shared_access_screen.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/onboarding/data/onboarding_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

const _invitation = 'assets/illustrations/sharing/invitation.webp';
const _closed = 'assets/illustrations/sharing/access-closed.webp';

/// Space of the floating tab bar under the card.
const _tabBar = 95.0;

class _Page extends StatelessWidget {
  const _Page({required this.title, required this.onBack, required this.child});

  final String title;
  final VoidCallback onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.palette.background,
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          TitleNavBar(title: title, onBack: onBack),
          Expanded(child: child),
        ],
      ),
    ),
  );
}

/// «Общий доступ / Приглашение получено» (1695:25654) and «… — без
/// аккаунта» (1696:26166): who invites, where, what one will be able to do.
/// An answered, revoked or old link says so (not drawn).
class InvitationScreen extends ConsumerStatefulWidget {
  const InvitationScreen({required this.token, super.key});

  final String token;

  @override
  ConsumerState<InvitationScreen> createState() => _InvitationScreenState();
}

class _InvitationScreenState extends ConsumerState<InvitationScreen> {
  InvitePreview? _invite;
  String? _errorCode;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _invite = null;
      _errorCode = null;
    });
    try {
      final api = ref.read(accountApiProvider);
      if (api == null) throw const AccountApiException.network();
      final invite = await api.previewInvite(widget.token);
      if (mounted) setState(() => _invite = invite);
    } on AccountApiException catch (error) {
      if (mounted) setState(() => _errorCode = error.code);
    }
  }

  void _home() => context.go(AppRoutes.kits);

  Future<void> _accept() async {
    // The invitation is the introduction: the onboarding does not follow.
    await OnboardingStore.complete();
    if (!mounted) return;
    final account = ref.read(accountProvider).asData?.value.account;
    if (account == null || account.needsConsent) {
      await SignInReturn.set(AppRoutes.invitation(widget.token));
      if (!mounted) return;
      context.go(AppRoutes.settings);
      context.push(
        account == null
            ? AppRoutes.settingsSignInEmail
            : AppRoutes.settingsConsent,
      );
      return;
    }
    if (!await ensureAccountName(context, ref) || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(sharedKitsProvider.notifier).accept(widget.token);
      if (!mounted) return;
      showAppToast(context, 'Аптечка «${_invite!.kitName}» теперь у вас');
      context.go(AppRoutes.inventory);
    } on AccountApiException catch (error) {
      if (!mounted) return;
      showAppToast(context, error.message);
      if (error.status == 410 || error.status == 404) await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decline() async {
    setState(() => _busy = true);
    try {
      await ref.read(accountApiProvider)!.declineInvite(widget.token);
      if (!mounted) return;
      showAppToast(context, 'Вы отказались от приглашения');
      _home();
    } on AccountApiException catch (error) {
      if (mounted) showAppToast(context, error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openKit(String kitId) async {
    await ref.read(sharedKitsProvider.notifier).sync();
    await ref.read(appControllerProvider.notifier).selectPharmacy(kitId);
    if (mounted) context.go(AppRoutes.inventory);
  }

  @override
  Widget build(BuildContext context) =>
      _Page(title: 'Приглашение', onBack: _home, child: _card());

  Widget _card() {
    final invite = _invite;
    if (_errorCode case final code?) {
      final missing = code == 'invite_not_found';
      return IllustratedCard(
        image: _closed,
        title: missing ? 'Приглашение не найдено' : 'Не удалось открыть',
        text: missing
            ? 'Проверьте, что ссылка скопирована целиком, или попросите новую.'
            : accountErrorText(code),
        primaryLabel: missing ? 'К моим аптечкам' : 'Повторить',
        onPrimary: missing ? _home : _load,
        bottomInset: _tabBar,
      );
    }
    if (invite == null) return const SizedBox.shrink();
    final account = ref.watch(accountProvider).asData?.value.account;
    final mine = ref
        .watch(appControllerProvider)
        .asData
        ?.value
        .pharmacies
        .where((kit) => kit.id == invite.kitId)
        .firstOrNull;
    if (mine != null) {
      return IllustratedCard(
        image: _invitation,
        title: 'Эта аптечка уже у вас',
        text: '«${mine.name}» есть в списке ваших аптечек.',
        primaryLabel: 'Открыть аптечку',
        onPrimary: () => _openKit(invite.kitId),
        bottomInset: _tabBar,
      );
    }
    if (invite.status != InviteStatus.pending) {
      return IllustratedCard(
        image: _closed,
        title: switch (invite.status) {
          InviteStatus.expired => 'Ссылка устарела',
          InviteStatus.revoked => 'Приглашение отозвано',
          _ => 'На приглашение уже ответили',
        },
        text: 'Чтобы попасть в аптечку, попросите владельца о новой ссылке.',
        primaryLabel: 'К моим аптечкам',
        onPrimary: _home,
        bottomInset: _tabBar,
      );
    }
    // Non-breaking spaces, so the kit's name stays on one line (Figma).
    final kitName = invite.kitName.replaceAll(' ', ' ');
    final private =
        'Ваши аптечки и курсы лечения ${invite.ownerName} не увидит.';
    return IllustratedCard(
      image: _invitation,
      title: '${invite.ownerName} приглашает вас в аптечку «$kitName»',
      text: account == null
          ? 'Чтобы принять, войдите в аккаунт. $private'
          : account.needsConsent
          ? 'Чтобы принять, подпишите согласие на хранение в облаке. $private'
          : invite.role == KitRole.view
          ? 'Вы сможете смотреть лекарства, места и сроки. $private'
          : 'Вы сможете добавлять и списывать лекарства, менять места и '
                'сроки. $private',
      primaryLabel: account == null
          ? 'Войти и принять'
          : account.needsConsent
          ? 'Подписать и принять'
          : 'Принять',
      onPrimary: _busy ? null : _accept,
      secondaryLabel: 'Отказаться',
      onSecondary: _busy ? null : _decline,
      bottomInset: _tabBar,
    );
  }
}

/// «Общая аптечка / Доступ закрыт» (837:9717). The kit has already left the
/// phone; «Понятно» closes the notice.
class AccessClosedScreen extends ConsumerWidget {
  const AccessClosedScreen({required this.kitId, super.key});

  final String kitId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kit = ref
        .watch(sharedKitsProvider)
        .closed
        .where((item) => item.id == kitId)
        .firstOrNull;
    Future<void> close() async {
      final controller = ref.read(sharedKitsProvider.notifier);
      context.go(AppRoutes.kits);
      await controller.dismissClosed(kitId);
    }

    return _Page(
      title: kit?.name ?? '',
      onBack: close,
      child: kit == null
          ? const SizedBox.shrink()
          : IllustratedCard(
              image: _closed,
              title: 'Доступ к аптечке закрыт',
              text:
                  '${kit.ownerName} больше не делится аптечкой «${kit.name}». '
                  'Она пропала из списка, ваши аптечки не изменились.',
              primaryLabel: 'Понятно',
              onPrimary: close,
              bottomInset: _tabBar,
            ),
    );
  }
}
