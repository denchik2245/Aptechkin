import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_sheet.dart';
import 'package:aptechka/core/ui/search_field.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/kit_operations.dart';
import 'package:aptechka/features/inventory/domain/kit_search.dart';
import 'package:aptechka/features/inventory/domain/package_detail.dart';
import 'package:aptechka/features/inventory/presentation/widgets/catalog_item.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:flutter/material.dart';

import 'treatment_widgets.dart';

/// Result of [showMedicinePicker]: `medicine == null` is «Нет в аптечке?
/// Добавить новое».
typedef MedicinePick = ({Medicine? medicine});

/// «Добавить препарат» (1033:18338): search and the packages of every kit.
/// [canAdd] shows the link to the add screen.
Future<MedicinePick?> showMedicinePicker(
  BuildContext context, {
  required AppState state,
  required String title,
  bool canAdd = false,
}) => showAppSheet<MedicinePick>(
  context: context,
  title: title,
  builder: (_) => _MedicinePicker(state: state, canAdd: canAdd),
);

/// «Дом · 10 пакетиков · срок до мая 2027».
String medicinePickDetails(AppState state, Medicine medicine, DateTime now) => [
  ?state.kitById(medicine.pharmacyId)?.name,
  otherPackageSubtitle(medicine, now),
].join(' · ');

class _MedicinePicker extends StatefulWidget {
  const _MedicinePicker({required this.state, required this.canAdd});
  final AppState state;
  final bool canAdd;

  @override
  State<_MedicinePicker> createState() => _MedicinePickerState();
}

class _MedicinePickerState extends State<_MedicinePicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final result = searchPackages(
      widget.state.medicines,
      _query,
      title: medicineTitle,
    );
    final found = result.hits.map((hit) => hit.package);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSearchField(
          hint: 'Поиск в аптечках',
          onChanged: (value) => setState(() => _query = value),
        ),
        const SizedBox(height: 16),
        // The sheet does not jump while the search narrows the list.
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 256),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (result.similar) const TreatmentNote('Похожие результаты'),
              if (found.isEmpty)
                TreatmentNote(
                  widget.state.medicines.isEmpty
                      ? 'В аптечках пока нет лекарств'
                      : 'Ничего не нашли. Проверьте название',
                ),
              for (final (i, m) in found.indexed) ...[
                if (i > 0) const SizedBox(height: AppSpacing.cardGap),
                CatalogListItem.package(
                  package: m,
                  title: medicineTitle(m),
                  details: medicinePickDetails(widget.state, m, now),
                  onTap: () => Navigator.pop(context, (medicine: m)),
                ),
              ],
            ],
          ),
        ),
        if (widget.canAdd) ...[
          const SizedBox(height: 12),
          AppButton.secondary(
            label: 'Добавить новое лекарство',
            onPressed: () => Navigator.pop(context, (medicine: null)),
          ),
        ],
      ],
    );
  }
}
