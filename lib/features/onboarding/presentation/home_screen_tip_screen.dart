import 'dart:math' as math;

import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/features/onboarding/data/onboarding_store.dart';
import 'package:aptechka/features/onboarding/presentation/notifications_prompt_screen.dart';
import 'package:aptechka/features/onboarding/presentation/onboarding_widgets.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// First open of the web version in a Safari tab on an iPhone: how to add
/// Аптечкин to the home screen and open it as an app. Layout of 1356:16667
/// «Запрос уведомлений — iPhone, открыто в Safari» (not drawn separately).
/// Shown once, before the onboarding: a home-screen app has its own
/// storage, so medicines added in the tab do not move there.
class HomeScreenTipScreen extends StatelessWidget {
  const HomeScreenTipScreen({super.key});

  Future<void> _continue(BuildContext context) async {
    await OnboardingStore.markHomeScreenTipShown();
    if (!context.mounted) return;
    // The router sends to the onboarding if it is not done yet.
    context.go(AppRoutes.kits);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final bottomInset = math.max(
      34.0,
      MediaQuery.viewPaddingOf(context).bottom,
    );
    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const SizedBox(height: AppSpacing.navBar),
            const Expanded(
              child: OnboardingHero(
                height: 409,
                children: [
                  HeroItem(
                    0,
                    -111,
                    HeroImage('notifications-iphone', size: 280),
                  ),
                  HeroItem(
                    0,
                    82,
                    HowToAddCard(
                      lastStep: 'Откройте Аптечкин с экрана «Домой»',
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, bottomInset),
              child: Column(
                children: [
                  const OnboardingText(
                    title: 'Как обычное\nприложение',
                    text:
                        'С экрана «Домой» Аптечкин открывается на весь экран '
                        'и присылает уведомления. Лекарства из Safari туда '
                        'не переносятся',
                  ),
                  const SizedBox(height: 32),
                  SizedBox(
                    width: double.infinity,
                    child: AppButton.secondary(
                      label: 'Продолжить в Safari',
                      onPressed: () => _continue(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
