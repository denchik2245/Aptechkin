import 'dart:math' as math;

import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/platform/app_settings.dart';
import 'package:aptechka/core/platform/web_launch.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/utils/date_labels.dart';
import 'package:aptechka/core/widgets/design_icon.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/onboarding/data/onboarding_store.dart';
import 'package:aptechka/features/onboarding/presentation/onboarding_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Figma 685:1080 «Запрос уведомлений — после первого лекарства», shown
/// once before the system permission request. In a Safari tab on an iPhone
/// it is 1356:16667 «iPhone, открыто в Safari»: web pushes come only to the
/// app opened from the home screen, so the prompt explains how to add it.
/// A home-screen web app has its own storage on iOS, so it starts with the
/// onboarding and asks again there.
class NotificationsPromptScreen extends ConsumerWidget {
  const NotificationsPromptScreen({this.safariTab, super.key});

  /// Overrides the platform check (tests).
  final bool? safariTab;

  Future<void> _close(
    BuildContext context,
    WidgetRef ref, {
    required bool enable,
  }) async {
    // First, straight from the tap: in a browser on an iPhone the request
    // shows only inside the tap, not after an `await`.
    final asking = enable ? requestNotificationPermission() : null;
    await OnboardingStore.markNotificationPromptShown();
    if (enable) {
      final controller = ref.read(appControllerProvider.notifier);
      final settings = ref.read(appControllerProvider).requireValue.settings;
      await controller.updateSettings(settings.copyWith(expiryAlerts: true));
      await asking;
    }
    if (!context.mounted) return;
    context.canPop() ? context.pop() : context.go(AppRoutes.inventory);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final safari = safariTab ?? isIphoneSafariTab;
    final state = ref.watch(appControllerProvider).asData?.value;
    final latest = state?.medicines.lastOrNull;
    final name = latest == null
        ? 'Нурофен, 200 мг'
        : [latest.name, latest.dosage].whereType<String>().join(', ');
    final expiry = latest?.effectiveExpiryDate;
    final kit = state?.selectedPharmacyOrNull?.name ?? 'Дом';
    final bottomInset = math.max(
      34.0,
      MediaQuery.viewPaddingOf(context).bottom,
    );
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) OnboardingStore.markNotificationPromptShown();
      },
      child: Scaffold(
        backgroundColor: palette.background,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              const SizedBox(height: AppSpacing.navBar),
              Expanded(
                child: safari
                    ? const OnboardingHero(
                        height: 409,
                        children: [
                          HeroItem(
                            0,
                            -111,
                            HeroImage('notifications-iphone', size: 280),
                          ),
                          HeroItem(0, 82, HowToAddCard()),
                        ],
                      )
                    : OnboardingHero(
                        height: 388,
                        children: [
                          const HeroItem(
                            0,
                            -3,
                            HeroImage('notifications', size: 330),
                          ),
                          HeroItem(
                            0,
                            -146.5,
                            PushPreview(
                              title: name,
                              body: '13:00 · 1 таблетка · после еды',
                            ),
                          ),
                          HeroItem(
                            0,
                            136.5,
                            PushPreview(
                              title: 'Проверьте аптечку «$kit»',
                              body:
                                  '${latest?.name ?? 'Нурофен'} истекает '
                                  '${expiry == null ? '12 декабря' : shortDate(expiry)}',
                            ),
                          ),
                        ],
                      ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, bottomInset),
                child: Column(
                  children: [
                    OnboardingText(
                      // Line breaks as in Figma (685:1080, 1356:16667).
                      title: safari
                          ? 'Уведомления\nна iPhone'
                          : 'Не пропустите\nважное',
                      text: safari
                          ? 'Safari присылает их, только если открыть '
                                'Аптечкин с экрана «Домой»'
                          : 'Напомним о приёме лекарств и подскажем, если в '
                                'аптечке что-то истекает. Частоту можно '
                                'настроить',
                    ),
                    const SizedBox(height: 32),
                    SizedBox(
                      width: double.infinity,
                      child: AppButton(
                        label: safari ? 'Понятно' : 'Включить уведомления',
                        onPressed: () => _close(context, ref, enable: !safari),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: AppButton.secondary(
                        label: 'Не сейчас',
                        onPressed: () => _close(context, ref, enable: false),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// «HowToAdd» (1356:16712): three numbered steps to add the site to the
/// home screen. The first open in Safari (`HomeScreenTipScreen`) ends with
/// its own [lastStep], without notifications.
class HowToAddCard extends StatelessWidget {
  const HowToAddCard({
    this.lastStep = 'Откройте Аптечкин с экрана «Домой» и включите уведомления',
    super.key,
  });

  final String lastStep;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget step(int n, String text, [String? icon]) => Row(
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: palette.brandPrimary,
            shape: BoxShape.circle,
          ),
          child: Text(
            '$n',
            style: AppTypography.labelLarge.copyWith(
              color: palette.textOnAccent,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: AppTypography.bodySmall.copyWith(color: palette.textPrimary),
          ),
        ),
        if (icon != null) ...[
          const SizedBox(width: 12),
          DesignIcon(icon, size: 24),
        ],
      ],
    );
    return Container(
      width: 358,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surfaceCard,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: AppShadows.soft(palette),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Как добавить на экран «Домой»',
            style: AppTypography.bodyMedium.copyWith(
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          step(1, 'Нажмите «Поделиться» в Safari', 'safari-share-24'),
          const SizedBox(height: 12),
          step(2, 'Выберите «На экран „Домой“»', 'safari-add-home-24'),
          const SizedBox(height: 12),
          step(3, lastStep),
        ],
      ),
    );
  }
}
