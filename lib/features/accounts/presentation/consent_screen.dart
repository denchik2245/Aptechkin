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
import 'package:aptechka/features/accounts/presentation/sign_in_screen.dart';
import 'package:aptechka/features/settings/presentation/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// «Согласие на хранение в облаке» — not drawn in Figma. Medicines and
/// intake history may reveal health, so the server keeps kits only after
/// the person signs the consent (`web/legal/health-consent.html`) with a
/// code from the letter. Built from the components of «Настройки · 4».
///
/// Signed — «Сохранить аптечки в аккаунт» (1160:24930) replaces it.
class ConsentScreen extends ConsumerStatefulWidget {
  const ConsentScreen({super.key});

  @override
  ConsumerState<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends ConsumerState<ConsentScreen> {
  final _code = TextEditingController();
  EmailChallenge? _challenge;
  String? _error;
  bool _busy = false;
  DateTime? _resendAt;
  Timer? _ticker;

  @override
  void dispose() {
    _ticker?.cancel();
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    await _run(() async {
      final challenge = await ref.read(accountProvider.notifier).startConsent();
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

  Future<void> _sign() async {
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
    showAppToast(context, 'Согласие подписано');
    final target = await SignInReturn.take();
    if (!mounted) return;
    if (target != null) return openAfterSignIn(context, target);
    context.pushReplacement(AppRoutes.settingsSaveKits);
  }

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

  void _close() =>
      context.canPop() ? context.pop() : context.go(AppRoutes.settings);

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountProvider).asData?.value.account;
    final challenge = _challenge;
    return SettingsPage(
      title: 'Облако',
      children: [
        AccountTextCard(
          title: account != null && account.consentSigned
              ? 'Обновилось согласие'
              : 'Согласие на хранение в облаке',
          text: account != null && account.consentSigned
              ? 'Добавили фото упаковок и общие аптечки. Общую аптечку увидят '
                    'только те, кого вы пригласите. Пока вы не подпишете новый '
                    'текст, аптечки сохраняются только ${onThisDevice()}.'
              : 'Названия лекарств и история приёма могут говорить о '
                    'здоровье. По закону хранить их на сервере можно только с '
                    'вашего письменного согласия — его подписывают кодом из '
                    'письма.',
        ),
        SettingsSection(
          title: 'Что будет в облаке',
          footnote:
              'Сервер в России. Данные видите только вы, а общую аптечку — ещё '
              'и те, кого вы пригласите. Отозвать согласие можно в «Аккаунте»: '
              'копия в облаке сразу удалится, ваши аптечки останутся на '
              'телефоне.',
          child: SettingsGroup(
            children: [
              for (final (title, text) in const [
                (
                  'Аптечки и лекарства',
                  'Названия, сроки, остатки, места, заметки, фото',
                ),
                ('Курсы лечения', 'Расписания и отметки о приёме'),
                ('Список покупок', 'Что пора купить'),
              ])
                SettingsRow(
                  title: title,
                  subtitle: text,
                  trailing: SettingsTrailing.none,
                ),
            ],
          ),
        ),
        SettingsGroup(
          children: [
            SettingsRow(
              title: 'Текст согласия',
              subtitle: _edition(account?.consentVersion),
              onTap: () => openLegal(context, LegalDocument.healthConsent),
            ),
            SettingsRow(
              title: LegalDocument.privacy.title,
              onTap: () => openLegal(context, LegalDocument.privacy),
            ),
          ],
        ),
        if (challenge == null) ..._askStep(context) else ..._codeStep(context),
      ],
    );
  }

  List<Widget> _askStep(BuildContext context) {
    final palette = context.palette;
    return [
      if (_error case final error?)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: FieldCaption(error, error: true),
        ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppButton(
            label: 'Подписать кодом из письма',
            onPressed: _busy ? null : _send,
          ),
          const SizedBox(height: 4),
          Center(
            child: AppTextButton(
              label: 'Не сейчас',
              color: palette.textSecondary,
              onPressed: _busy ? null : _close,
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _codeStep(BuildContext context) {
    final palette = context.palette;
    final wait = _secondsToResend;
    final devCode = _challenge?.devCode;
    return [
      AccountFieldBlock(
        key: const ValueKey('consent-code'),
        field: AppField(
          label: 'Код из письма',
          controller: _code,
          autofocus: true,
          placeholderWhenEmpty: true,
          maxLength: 7,
          keyboardType: TextInputType.number,
          textCapitalization: TextCapitalization.none,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _busy ? null : _sign(),
        ),
        error: _error,
        caption: devCode == null
            ? 'Отправили на почту аккаунта. Ввод кода — ваша подпись под '
                  'согласием.'
            : 'Тестовый адрес — код $devCode',
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppButton(label: 'Подписать', onPressed: _busy ? null : _sign),
          const SizedBox(height: 12),
          Center(
            child: AppTextButton(
              label: wait > 0
                  ? 'Отправить ещё раз через ${wait ~/ 60}:'
                        '${(wait % 60).toString().padLeft(2, '0')}'
                  : 'Отправить код ещё раз',
              color: wait > 0 ? palette.textMuted : palette.brandPrimary,
              onPressed: wait > 0 || _busy ? null : _send,
            ),
          ),
        ],
      ),
    ];
  }

  /// «Редакция от 6 декабря 2026» from `2026-12-06`.
  static String? _edition(String? version) {
    final date = version == null ? null : DateTime.tryParse(version);
    if (date == null) return null;
    const months = [
      'января',
      'февраля',
      'марта',
      'апреля',
      'мая',
      'июня',
      'июля',
      'августа',
      'сентября',
      'октября',
      'ноября',
      'декабря',
    ];
    return 'Редакция от ${date.day} ${months[date.month - 1]} ${date.year}';
  }
}
