import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/app_alert.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/features/demo/demo_mode.dart';
import 'package:flutter/material.dart';

class DemoBar extends StatelessWidget {
  const DemoBar(this.demo, {super.key});
  final DemoMode demo;

  @override
  Widget build(BuildContext context) => Material(
    color: context.palette.surfaceCard,
    child: SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppSpacing.maxContentWidth,
          ),
          child: Padding(
            padding: const EdgeInsets.only(left: 16, right: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Деморежим',
                    style: AppTypography.labelLarge.copyWith(
                      color: context.palette.textHeading,
                    ),
                  ),
                ),
                AppTextButton(
                  label: 'Начать заново',
                  color: context.palette.brandPrimary,
                  onPressed: () async {
                    if (await showAppAlert(
                      context: context,
                      title: 'Начать заново?',
                      message: 'Все изменения в этой вкладке исчезнут. Мы восстановим три исходные аптечки.',
                      confirmLabel: 'Сбросить',
                    )) {
                      demo.restart();
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
