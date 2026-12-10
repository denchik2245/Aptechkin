import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/app_toast.dart';
import 'package:aptechka/core/ui/nav_bars.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

export 'package:aptechka/core/utils/date_labels.dart' show shortDate;
export 'package:aptechka/features/reminders/domain/treatment_today.dart'
    show medicineTitle;

String timeText(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// The page of the course screens: «nav bar / title» and a scrolling column.
class TreatmentPage extends StatelessWidget {
  const TreatmentPage({
    required this.title,
    required this.children,
    this.onBack,
    this.bottomBar,
    this.controller,
    super.key,
  });
  final String title;
  final List<Widget> children;
  final VoidCallback? onBack;
  final Widget? bottomBar;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: bottomBar,
    body: SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppSpacing.maxContentWidth,
          ),
          child: Column(
            children: [
              TitleNavBar(
                title: title,
                onBack:
                    onBack ??
                    () => context.canPop()
                        ? context.pop()
                        : context.go(AppRoutes.reminders),
              ),
              Expanded(
                child: ListView(
                  controller: controller,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.page,
                    6,
                    AppSpacing.page,
                    40,
                  ),
                  children: children,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A section of the course form (1864:29268): Body/Large title and the
/// content 8 pt apart, 24 pt above.
class TreatmentSection extends StatelessWidget {
  const TreatmentSection(
    this.title, {
    this.children = const [],
    this.trailing,
    super.key,
  });
  final String title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  style: AppTypography.bodyLarge.copyWith(
                    color: context.palette.textPrimary,
                  ),
                ),
              ),
            ),
            ?trailing,
          ],
        ),
        for (final child in children) ...[
          const SizedBox(height: AppSpacing.cardGap),
          child,
        ],
      ],
    ),
  );
}

/// White 16 pt card.
class TreatmentCard extends StatelessWidget {
  const TreatmentCard({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: context.palette.surfaceCard,
      borderRadius: BorderRadius.circular(AppRadius.md),
    ),
    child: child,
  );
}

/// Body/Small `text/secondary`: hints under fields and empty lists.
class TreatmentNote extends StatelessWidget {
  const TreatmentNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: AppTypography.bodySmall.copyWith(
      color: context.palette.textSecondary,
    ),
  );
}

Future<void> treatmentAction(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
  } catch (_) {
    if (context.mounted) {
      showAppToast(context, 'Не удалось сохранить. Попробуйте ещё раз');
    }
  }
}
