import 'package:aptechka/core/platform/device_words.dart';
import 'dart:async';

import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/platform/legal_links.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_field.dart';
import 'package:aptechka/core/ui/app_toast.dart';
import 'package:aptechka/core/ui/form_section.dart';
import 'package:aptechka/core/ui/settings_list.dart';
import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
import 'package:aptechka/features/accounts/data/sign_in_return.dart';
import 'package:aptechka/features/accounts/domain/account_errors.dart';
import 'package:aptechka/features/accounts/domain/cloud_account.dart';
import 'package:aptechka/features/accounts/presentation/account_screen.dart';
import 'package:aptechka/features/settings/presentation/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// «Настройки / Вход для сохранения в облаке» (1160:24802): the cloud tile
/// and «Сохраняйте аптечки в облаке», three reasons, «Войти по почте»,
/// «Пока без аккаунта» and the note. Signed in — «Аккаунт» instead.
///
/// «Войти с Яндекс ID» is left out until the server has Yandex sign-in, so
/// «Войти по почте» is the primary button.
class SignInScreen extends ConsumerWidget {
  const SignInScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(accountProvider).asData?.value;
    if (account?.signedIn ?? false) return const AccountScreen();
    final palette = context.palette;
    return SettingsPage(
      title: 'Сохранение в облаке',
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            children: [
              SettingsIconTile(
                'cloud',
                color: palette.brandPrimary,
                size: 64,
                radius: 20,
                iconSize: 28,
              ),
              const SizedBox(height: 16),
              Semantics(
                header: true,
                child: Text(
                  'Сохраняйте аптечки в облаке',
                  textAlign: TextAlign.center,
                  style: AppTypography.h2.copyWith(color: palette.textPrimary),
                ),
              ),
            ],
          ),
        ),
        SettingsGroup.icons(
          children: [
            for (final (icon, title, text) in const [
              ('check', 'Ничего не пропадёт', 'При смене или потере телефона'),
              (
                'family',
                'Общие аптечки с семьёй',
                'Изменения видят все участники',
              ),
              (
                'lock',
                'Лечение остаётся личным',
                'Курсы и приёмы видны только вам',
              ),
            ])
              SettingsRow(
                icon: icon,
                iconColor: palette.success,
                title: title,
                subtitle: text,
                trailing: SettingsTrailing.none,
              ),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppButton(
              label: 'Войти по почте',
              onPressed: () {
                if (account?.available ?? true) {
                  context.push(AppRoutes.settingsSignInEmail);
                } else {
                  showAppToast(context, 'В этой версии вход недоступен');
                }
              },
            ),
            const SizedBox(height: 12),
            Center(
              child: AppTextButton(
                label: 'Пока без аккаунта',
                onPressed: () {
                  SignInReturn.clear();
                  context.pop();
                },
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'После входа выберете, какие аптечки сохранить. Без входа всё '
                'продолжит работать ${onThisDevice()}.',
                style: AppTypography.bodySmall.copyWith(
                  color: palette.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 8),
            const LegalNote(),
          ],
        ),
      ],
    );
  }
}

/// «Входя, вы принимаете Пользовательское соглашение и Политику
/// конфиденциальности» with both titles as links (not drawn in Figma).
class LegalNote extends StatelessWidget {
  const LegalNote({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final style = AppTypography.bodySmall.copyWith(
      color: palette.textSecondary,
    );
    final link = AppTypography.bodySmall.copyWith(color: palette.brandPrimary);
    Widget open(String label, LegalDocument document) => Semantics(
      link: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openLegal(context, document),
        child: Text(label, style: link),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        children: [
          Text('Входя, вы принимаете ', style: style),
          open('Пользовательское соглашение', LegalDocument.terms),
          Text(' и ', style: style),
          open('Политику конфиденциальности', LegalDocument.privacy),
        ],
      ),
    );
  }
}

/// Opens [target] over its tab: «Общий доступ» over the kit, an invitation
/// by itself.
void openAfterSignIn(BuildContext context, String target) {
  final router = GoRouter.of(context);
  if (target.startsWith(AppRoutes.invitationRoot)) {
    router.go(target);
    return;
  }
  router.go(AppRoutes.inventory);
  router.push(target);
}

/// «Войти по почте» — not drawn in Figma: the address, then the six-digit
/// code from the letter, on the settings sub-screen layout with the form
/// field and buttons of the design system.
class EmailSignInScreen extends ConsumerStatefulWidget {
  const EmailSignInScreen({super.key});

  @override
  ConsumerState<EmailSignInScreen> createState() => _EmailSignInScreenState();
}

class _EmailSignInScreenState extends ConsumerState<EmailSignInScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  EmailChallenge? _challenge;
  String? _error;
  bool _busy = false;

  /// When «Отправить код ещё раз» becomes available.
  DateTime? _resendAt;
  Timer? _ticker;

  @override
  void dispose() {
    _ticker?.cancel();
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _email.text.trim();
    if (!looksLikeEmail(email)) {
      setState(() => _error = accountErrorText('invalid_email'));
      return;
    }
    await _run(() async {
      final challenge = await ref
          .read(accountProvider.notifier)
          .startEmail(email);
      _code.clear();
      _challenge = challenge;
      _resendAt = DateTime.now().add(challenge.retryAfter);
      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) return timer.cancel();
        setState(() {});
        if (_secondsToResend == 0) timer.cancel();
      });
    });
  }

  Future<void> _verify() async {
    final challenge = _challenge;
    if (challenge == null) return;
    if (normalizeOneTimeCode(_code.text) == null) {
      setState(() => _error = 'Введите 6 цифр из письма');
      return;
    }
    final done = await _run(
      () => ref.read(accountProvider.notifier).verify(challenge, _code.text),
    );
    if (!done || !mounted) return;
    // Back to the invitation or «Общий доступ» that asked to sign in; with
    // the consent still ahead it waits for that.
    final signedIn = ref.read(accountProvider).asData?.value.account;
    if (signedIn?.needsConsent != true) {
      final target = await SignInReturn.take();
      if (!mounted) return;
      if (target != null) return openAfterSignIn(context, target);
    }
    context.go(AppRoutes.settings);
    // «После входа выберете, какие аптечки сохранить» (1160:24930) — once
    // the health-data consent is signed. No toast over those screens:
    // it would cover their bottom buttons («Подписать кодом из письма»).
    final account = ref.read(accountProvider).asData?.value.account;
    if (account != null && account.cloudEnabled) {
      context.push(AppRoutes.settingsSaveKits);
    } else if (account != null && account.needsConsent) {
      context.push(AppRoutes.settingsConsent);
    } else {
      showAppToast(context, 'Вы вошли в аккаунт');
    }
  }

  /// Runs [action] with the buttons disabled; an error goes under the field.
  Future<bool> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      return true;
    } on AccountApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int get _secondsToResend {
    final at = _resendAt;
    if (at == null) return 0;
    final left = at.difference(DateTime.now()).inSeconds;
    return left < 0 ? 0 : left + 1;
  }

  void _changeEmail() => setState(() {
    _ticker?.cancel();
    _challenge = null;
    _error = null;
    _code.clear();
  });

  @override
  Widget build(BuildContext context) {
    final challenge = _challenge;
    return SettingsPage(
      title: 'Вход по почте',
      children: challenge == null
          ? _emailStep(context)
          : _codeStep(context, challenge),
    );
  }

  List<Widget> _emailStep(BuildContext context) => [
    const AccountTextCard(
      title: 'Ваша почта',
      text:
          'Пришлём письмо с кодом для входа. Пароль не нужен. Если аккаунта '
          'ещё нет, он появится сам.',
    ),
    // Keys: a new field for the code, so it takes the focus itself.
    AccountFieldBlock(
      key: const ValueKey('email'),
      field: AppField(
        label: 'Почта',
        controller: _email,
        autofocus: true,
        placeholderWhenEmpty: true,
        maxLength: 254,
        keyboardType: TextInputType.emailAddress,
        textCapitalization: TextCapitalization.none,
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _busy ? null : _send(),
      ),
      error: _error,
    ),
    AppButton(label: 'Получить код', onPressed: _busy ? null : _send),
    const LegalNote(),
  ];

  List<Widget> _codeStep(BuildContext context, EmailChallenge challenge) {
    final palette = context.palette;
    final wait = _secondsToResend;
    return [
      AccountTextCard(
        title: 'Код из письма',
        text:
            'Отправили на ${challenge.email}. Письмо может прийти через '
            'минуту — загляните и в «Спам».',
      ),
      AccountFieldBlock(
        key: const ValueKey('code'),
        field: AppField(
          label: 'Код',
          controller: _code,
          autofocus: true,
          placeholderWhenEmpty: true,
          maxLength: 7,
          keyboardType: TextInputType.number,
          textCapitalization: TextCapitalization.none,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _busy ? null : _verify(),
        ),
        error: _error,
        // The development server returns the code for @example.test
        // addresses instead of mailing it.
        caption: challenge.devCode == null
            ? null
            : 'Тестовый адрес — код ${challenge.devCode}',
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppButton(label: 'Войти', onPressed: _busy ? null : _verify),
          const SizedBox(height: 12),
          Center(
            child: AppTextButton(
              label: wait > 0
                  ? 'Отправить ещё раз через ${_clock(wait)}'
                  : 'Отправить код ещё раз',
              color: wait > 0 ? palette.textMuted : palette.brandPrimary,
              onPressed: wait > 0 || _busy ? null : _send,
            ),
          ),
          Center(
            child: AppTextButton(
              label: 'Другая почта',
              onPressed: _busy ? null : _changeEmail,
            ),
          ),
        ],
      ),
    ];
  }

  static String _clock(int seconds) =>
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

/// A form field with an error or a hint under it.
class AccountFieldBlock extends StatelessWidget {
  const AccountFieldBlock({
    required this.field,
    this.error,
    this.caption,
    super.key,
  });

  final Widget field;
  final String? error;
  final String? caption;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      field,
      if (error ?? caption case final text?) ...[
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: FieldCaption(text, error: error != null),
        ),
      ],
    ],
  );
}
