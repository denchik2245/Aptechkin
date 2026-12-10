import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/action_group.dart';
import 'package:aptechka/core/ui/app_sheet.dart';
import 'package:aptechka/core/widgets/design_icon.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/domain/package_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'treatment_widgets.dart';

/// «Список покупок» (not drawn): a tap on a row marks it as bought.
Future<void> showTreatmentShopping(
  BuildContext context,
  WidgetRef ref,
  Iterable<String> ids,
) async {
  final controller = ref.read(appControllerProvider.notifier);
  final current = ref.read(appControllerProvider).requireValue;
  await treatmentAction(
    context,
    () => controller.setTreatmentShopping({
      ...current.treatmentShoppingIds,
      ...ids,
    }),
  );
  if (!context.mounted) return;
  await showAppSheet<void>(
    context: context,
    title: 'Список покупок',
    builder: (_) => Consumer(
      builder: (context, ref, _) {
        final state = ref.watch(appControllerProvider).requireValue;
        final medicines = state.medicines
            .where((m) => state.treatmentShoppingIds.contains(m.id))
            .toList();
        if (medicines.isEmpty) {
          return const TreatmentNote('Всё куплено');
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const TreatmentNote('Нажмите на лекарство, когда купите'),
            const SizedBox(height: 12),
            ActionGroup(
              children: [
                for (final m in medicines)
                  ActionRow(
                    title: medicineTitle(m),
                    subtitle: 'В аптечке: ${amountLabel(m).toLowerCase()}',
                    trailing: DesignIcon(
                      'treatment-check',
                      size: 24,
                      color: context.palette.divider,
                    ),
                    onTap: () => treatmentAction(
                      context,
                      () => controller.setTreatmentShopping(
                        state.treatmentShoppingIds
                            .where((id) => id != m.id)
                            .toSet(),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    ),
  );
}
