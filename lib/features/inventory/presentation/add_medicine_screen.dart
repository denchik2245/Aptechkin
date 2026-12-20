import 'dart:math' as math;

import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/action_group.dart';
import 'package:aptechka/core/ui/app_alert.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_chip.dart';
import 'package:aptechka/core/ui/app_field.dart';
import 'package:aptechka/core/ui/app_segmented.dart';
import 'package:aptechka/core/ui/app_select.dart';
import 'package:aptechka/core/ui/app_toast.dart';
import 'package:aptechka/core/ui/date_time_sheets.dart';
import 'package:aptechka/core/ui/form_section.dart';
import 'package:aptechka/core/ui/nav_bars.dart';
import 'package:aptechka/core/ui/status_banner.dart';
import 'package:aptechka/core/ui/stock_control.dart';
import 'package:aptechka/core/ui/switch_row.dart';
import 'package:aptechka/core/utils/date_labels.dart';
import 'package:aptechka/core/utils/drug_text.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/data/drug_catalog_service.dart';
import 'package:aptechka/features/inventory/application/package_photos.dart';
import 'package:aptechka/features/inventory/data/drug_photo_catalog.dart';
import 'package:aptechka/features/inventory/presentation/package_photo_picker.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/bound_code.dart';
import 'package:aptechka/features/inventory/domain/drug_catalog_variant.dart';
import 'package:aptechka/features/inventory/domain/kit_operations.dart';
import 'package:aptechka/features/inventory/domain/package_form.dart';
import 'package:aptechka/features/inventory/domain/package_status.dart';
import 'package:aptechka/features/inventory/presentation/add_medicine_sheets.dart';
import 'package:aptechka/features/inventory/presentation/drug_name_field.dart';
import 'package:aptechka/features/inventory/presentation/inventory_sheets.dart';
import 'package:aptechka/features/inventory/presentation/widgets/catalog_item.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:aptechka/features/medicines/domain/medicine_purpose.dart';
import 'package:aptechka/features/medicines/domain/stock_level.dart';
import 'package:aptechka/features/onboarding/data/onboarding_store.dart';
import 'package:aptechka/features/scanner/application/add_batch.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// What «Изменить упаковку» returns besides `true` (saved).
enum PackageEditResult {
  /// «Убрать из аптечки»: the card runs its removal sheet.
  remove,
}

/// «Добавление препарата · 2 · Форма упаковки» (890:15547); with [editId]
/// it is «Изменение / Изменить упаковку» (894:18072).
class AddMedicineScreen extends ConsumerStatefulWidget {
  const AddMedicineScreen({
    this.editId,
    this.initialEntry,
    this.initialVariant,
    this.catalogGtin,
    this.catalogGtins,
    this.scannedGtin,
    this.boundCode,
    this.initialKitId,
    this.initialName,
    this.scannedExpiry,
    this.scanSource,
    this.batch = false,
    super.key,
  });

  /// The package to edit; `null` adds a new one.
  final String? editId;

  /// Opened by «Подробнее» on the scanner's quick card (890:15548): saving
  /// adds the package to the batch and goes back to the camera.
  final bool batch;

  /// Expiry read from a DataMatrix code (GS1 AI 17).
  final DateTime? scannedExpiry;

  /// `dataMatrix` or `barcode` when the form opens after a scan.
  final String? scanSource;

  final DrugCatalogEntry? initialEntry;
  final String? catalogGtin;
  final DrugCatalogVariant? initialVariant;
  final List<String>? catalogGtins;
  final String? scannedGtin;

  /// A scanned code the catalog does not know: the drug was then found by
  /// name. It is saved on the package whatever the drug.
  final String? boundCode;

  /// The kit to add to («Добавить упаковку» from a card).
  final String? initialKitId;
  final String? initialName;

  @override
  ConsumerState<AddMedicineScreen> createState() => _AddMedicineScreenState();
}

class _AddMedicineScreenState extends ConsumerState<AddMedicineScreen> {
  final _name = TextEditingController();
  final _dosage = TextEditingController();
  DrugCatalogEntry? _selectedEntry;
  DrugCatalogVariant? _selectedVariant;

  /// «Изменить» on the catalog item: name, dosage and form become editable.
  bool _editingDrug = false;
  String _form = '';
  String _unit = '';
  String? _gtin;

  /// The physical package's code that edits of the drug do not drop: a
  /// code the catalog does not know, or the code of the edited package.
  late String? _boundCode = widget.boundCode;

  /// Pieces in a whole package, when the catalog says so.
  int? _packageSize;
  bool _started = false;
  int _quantity = 1;
  bool _quantityEdited = false;
  StockLevel _level = StockLevel.full;
  bool _countDevice = false;

  ExpiryChoice _expiryChoice = ExpiryChoice.date;
  DateTime? _expiry;

  bool _opened = false;
  DateTime? _openedAt;
  int? _afterOpeningDays;

  late String? _kitId = widget.initialKitId;

  /// `null` until the kit is known: then the first place is suggested.
  String? _place;

  List<MedicinePurpose> _purposes = const [];
  String _customPurpose = '';
  String _notes = '';
  bool _showNote = false;

  /// A photo chosen in the form: kept on the device only on «Сохранить».
  Uint8List? _newPhoto;

  /// The edited package's own photo; `null` after «Удалить фото».
  String? _photoId;

  bool _submitted = false;
  bool _saving = false;
  int _catalogRevision = 0;

  /// The package being edited.
  Medicine? _original;

  /// [_signature] when the edit form opened: «Выйти без сохранения?» is
  /// asked only after a change.
  String? _initialSignature;

  bool get _editing => widget.editId != null;

  /// The edit form waits for the saved package (a cold start on its URL).
  bool _loading = false;

  bool _pieces = false;
  bool get _powder =>
      isPowder(_form) && !_unit.toLowerCase().startsWith('флакон');
  bool get _canChooseStock =>
      _powder || stockModeFor(_form, unit: _unit) == StockMode.level;
  StockMode get _mode {
    if (_canChooseStock) return _pieces ? StockMode.count : StockMode.level;
    return stockModeFor(_form, unit: _unit);
  }

  Widget _stockChoice() => AppSegmented(
    labels: _powder
        ? const ['Банка', 'Пакетики']
        : const ['Примерно', 'По штукам'],
    selected: _pieces ? 1 : 0,
    onChanged: (index) => setState(() {
      _pieces = index == 1;
      if (_powder) {
        _started = _pieces
            ? _packageSize != null && _quantity < _packageSize!
            : _level != StockLevel.full;
      } else if (!_pieces && _started) {
        if (_level == StockLevel.full) _level = StockLevel.moreThanHalf;
        _openedAt ??= DateUtils.dateOnly(DateTime.now());
      }
    }),
  );

  bool get _catalogMode => _selectedEntry != null && !_editingDrug;

  @override
  void initState() {
    super.initState();
    if (widget.editId != null) {
      Medicine? find(AppState state) =>
          state.medicines.where((item) => item.id == widget.editId).firstOrNull;
      final loaded = ref.read(appControllerProvider).asData?.value;
      if (loaded != null) {
        if (find(loaded) case final package?) _fillFromPackage(package);
        return;
      }
      _loading = true;
      ref.read(appControllerProvider.future).then((state) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          if (find(state) case final package?) _fillFromPackage(package);
        });
      });
      return;
    }
    _name.text = readableDrugName(widget.initialName ?? '');
    final entry = widget.initialEntry;
    final variant = widget.initialVariant;
    _expiry = widget.scannedExpiry;
    if (widget.scannedGtin != null) {
      _gtin = widget.scannedGtin;
      _resolveScannedGtin(widget.scannedGtin!, _catalogRevision);
    } else if (variant != null) {
      _fillEntry(variant.entry, variant: variant);
    } else if (entry != null) {
      _fillEntry(entry);
    } else if (widget.catalogGtin != null ||
        widget.catalogGtins?.isNotEmpty == true) {
      _restoreCatalogSelection();
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _dosage.dispose();
    super.dispose();
  }

  /// «Изменить упаковку»: every field from the saved package.
  void _fillFromPackage(Medicine package) {
    _original = package;
    _name.text = readableDrugName(package.name);
    _dosage.text = package.dosage;
    _form = package.form;
    _unit = package.unit;
    _pieces = package.stockLevel == null && (_powder || package.unit == 'шт.');
    _gtin = package.gtin;
    _boundCode = package.gtin;
    if (package.catalogEntryId != null) {
      final entry = packageAsCatalogEntry(package);
      _selectedEntry = entry;
      _selectedVariant = DrugCatalogVariant([entry]);
      _name.text = entry.displayName;
      final described = describeDrugPackage(entry);
      final unit = entry.unit.trim().toLowerCase();
      _packageSize =
          described.quantity != null &&
              (unit == described.quantityUnit || unit == 'шт.')
          ? described.quantity
          : null;
    }
    _quantity = package.quantity;
    _quantityEdited = true;
    _level = package.stockLevel ?? StockLevel.full;
    _countDevice = package.tracksStock;
    _started =
        _level != StockLevel.full ||
        (_packageSize != null && _quantity < _packageSize!);
    _expiryChoice = package.noExpiry
        ? ExpiryChoice.none
        : package.expiryDate == null
        ? ExpiryChoice.later
        : ExpiryChoice.date;
    _expiry = package.expiryDate;
    _opened = package.openedAt != null;
    _openedAt = package.openedAt;
    _afterOpeningDays = package.afterOpeningDays;
    _kitId = package.pharmacyId;
    _place = package.location.trim();
    _purposes = package.purposes;
    _customPurpose = package.customPurpose ?? '';
    _showNote = package.noteVisible;
    _notes = package.notes ?? '';
    _photoId = package.photoId;
    _initialSignature = _signature;
  }

  String get _signature => [
    _name.text,
    _dosage.text,
    _form,
    _unit,
    _pieces,
    _quantity,
    _level,
    _countDevice,
    _expiryChoice,
    _expiry,
    _opened,
    _openedAt,
    _afterOpeningDays,
    _kitId,
    _place,
    _purposes.join(','),
    _customPurpose,
    _notes,
    _showNote,
    _photoId,
    _newPhoto == null ? '' : identityHashCode(_newPhoto),
  ].join('|');

  void _fillEntry(DrugCatalogEntry entry, {DrugCatalogVariant? variant}) {
    _selectedEntry = entry;
    _selectedVariant = variant ?? DrugCatalogVariant([entry]);
    _editingDrug = false;
    _name.text = entry.displayName;
    _dosage.text = entry.dosage;
    _form = entry.form;
    _unit = catalogCountUnit(entry);
    _pieces = _powder && stockModeFor(_form, unit: _unit) == StockMode.count;
    _fillPackage(entry);
  }

  /// A new package: the whole amount from the catalog, a full bottle.
  /// An amount the user already set stays.
  void _fillPackage(DrugCatalogEntry? entry) {
    final package = entry == null ? null : describeDrugPackage(entry);
    final unit = _unit.trim().toLowerCase();
    _packageSize =
        package?.quantity != null &&
            (unit == package!.quantityUnit || unit == 'шт.')
        ? package.quantity
        : null;
    _level = StockLevel.full;
    if (_quantityEdited) {
      _started = _packageSize != null && _quantity < _packageSize!;
      return;
    }
    _started = false;
    _quantity = _packageSize ?? 1;
  }

  Future<void> _restoreCatalogSelection() async {
    final revision = _catalogRevision;
    try {
      final codes = widget.catalogGtins ?? [widget.catalogGtin!];
      final service = ref.read(drugCatalogServiceProvider);
      final records = await Future.wait(codes.map(service.findByGtin));
      if (!mounted || revision != _catalogRevision) return;
      final variants = groupDrugCatalogVariants(
        records.whereType<DrugCatalogEntry>(),
      );
      if (records.every((entry) => entry != null) && variants.length == 1) {
        final variant = variants.single;
        setState(() => _fillEntry(variant.entry, variant: variant));
        return;
      }
    } catch (_) {
      if (!mounted || revision != _catalogRevision) return;
    }
    if (!mounted) return;
    showAppToast(
      context,
      'Не удалось загрузить препарат. Заполните его сами',
      bottomOffset: 24,
    );
  }

  Future<void> _resolveScannedGtin(String gtin, int revision) async {
    DrugCatalogEntry? entry;
    try {
      entry = await ref.read(drugCatalogServiceProvider).findByGtin(gtin);
    } catch (_) {
      entry = null;
    }
    if (!mounted || revision != _catalogRevision) return;
    // Not in the catalog: a package saved with this code knows the drug.
    final state = ref.read(appControllerProvider).asData?.value;
    final saved = entry != null || state == null
        ? null
        : packageWithCode(state, gtin, kitId: _kitId);
    setState(() {
      _gtin = gtin;
      if (entry != null) {
        _fillEntry(entry);
        _gtin = gtin;
      } else {
        _boundCode = gtin;
        if (saved != null) {
          _fillEntry(packageAsCatalogEntry(saved));
        } else {
          _selectedEntry = null;
          _selectedVariant = null;
        }
      }
    });
  }

  void _selectEntry(DrugCatalogEntry entry) {
    _catalogRevision++;
    // A name match does not identify the physical package's barcode.
    setState(() {
      _fillEntry(entry);
      _gtin = null;
    });
  }

  /// A different name detaches the catalog entry and drops what it filled
  /// in; values the user corrected stay.
  void _nameChanged(String _) {
    _catalogRevision++;
    final previous = _selectedEntry;
    setState(() {
      _gtin = null;
      if (previous == null || previous.displayName == _name.text) return;
      _selectedEntry = null;
      _selectedVariant = null;
      if (_dosage.text == previous.dosage) _dosage.clear();
      if (_form == previous.form) {
        _form = '';
        _unit = '';
      }
      _packageSize = null;
      if (!_quantityEdited) _quantity = 1;
      _started = false;
    });
  }

  void _characteristicChanged(String _) {
    _catalogRevision++;
    setState(() => _gtin = null);
  }

  /// The catalog identity is kept while name, dosage and form match it.
  bool get _matchesCatalog {
    final entry = _selectedEntry;
    return entry != null &&
        entry.displayName == _name.text &&
        entry.dosage == _dosage.text &&
        entry.form == _form;
  }

  String get _countUnit {
    if (_powder) return 'пакетиков';
    if (_pieces && _canChooseStock) return 'шт.';
    final unit = _unit.trim().toLowerCase();
    final countable =
        unit.isNotEmpty &&
        unit != 'мл' &&
        !unit.startsWith('флакон') &&
        !unit.startsWith('тюбик');
    return countable ? _unit.trim() : countUnitFor(_form);
  }

  String get _saveUnit => switch (_mode) {
    StockMode.level => _powder ? 'банка' : containerFor(_form),
    StockMode.off => 'шт.',
    StockMode.count => _countUnit,
  };

  PackageFormErrors get _errors => _submitted
      ? validatePackageForm(
          name: _name.text,
          form: _form,
          expiryChoice: _expiryChoice,
          expiry: _expiry,
        )
      : const PackageFormErrors();

  bool get _dirty => _editing
      ? _original != null && _signature != _initialSignature
      : _name.text.trim().isNotEmpty ||
            _dosage.text.trim().isNotEmpty ||
            _form.isNotEmpty ||
            _expiry != null;

  /// «Выход / Выйти без сохранения» (894:18018).
  Future<void> _close() async {
    if (_dirty) {
      final name = _name.text.trim();
      final leave = await showAppAlert(
        context: context,
        title: 'Выйти без сохранения?',
        message: _editing
            ? 'Изменения не сохранятся'
            : name.isEmpty
            ? 'Упаковка не добавится в аптечку'
            : '$name не добавится в аптечку',
        confirmLabel: 'Выйти',
        cancelLabel: 'Остаться',
      );
      if (!leave || !mounted) return;
    }
    context.pop();
  }

  Future<void> _pickForm() async {
    final option = await showDrugFormSheet(context, current: _form);
    if (option == null || !mounted) return;
    _catalogRevision++;
    setState(() {
      _form = option.form;
      _pieces = false;
      _unit = option.unit;
      _gtin = null;
      _packageSize = null;
      _started = false;
      _quantity = 1;
      _level = StockLevel.full;
    });
  }

  Future<void> _pickExpiry() async {
    final date = await showExpirySheet(context, current: _expiry);
    if (date != null && mounted) setState(() => _expiry = date);
  }

  void _toggleExpiryChoice(ExpiryChoice choice) => setState(
    () => _expiryChoice = _expiryChoice == choice ? ExpiryChoice.date : choice,
  );

  Future<void> _pickOpenedAt() async {
    final now = DateTime.now();
    final date = await showDateSheet(
      context,
      title: 'Дата вскрытия',
      subtitle: 'Не помните точно — укажите примерно',
      initial: _openedAt ?? now,
      first: DateTime(now.year - 5),
      last: now,
    );
    if (date != null && mounted) setState(() => _openedAt = date);
  }

  Future<void> _pickAfterOpening() async {
    final pick = await showAfterOpeningSheet(
      context,
      current: _afterOpeningDays,
    );
    if (pick != null && mounted) {
      setState(() => _afterOpeningDays = pick.days);
    }
  }

  Future<void> _pickKit(AppState state) async {
    final kitId = await showKitPickerSheet(
      context,
      state: state,
      current: _kitId ?? state.selectedPharmacyId,
    );
    if (kitId == null || !mounted) return;
    setState(() {
      _kitId = kitId;
      _place = null;
    });
  }

  Future<void> _addPlace(AppState state, String kitId) async {
    final name = await showPlaceEditor(context, state: state, kitId: kitId);
    if (name == null || !mounted) return;
    await ref.read(appControllerProvider.notifier).addPlace(kitId, name);
    if (mounted) setState(() => _place = name);
  }

  Future<void> _pickPurpose() async {
    final pick = await showPurposeSheet(
      context,
      medicineName: _name.text,
      purposes: _purposes,
      custom: _customPurpose,
    );
    if (pick == null || !mounted) return;
    setState(() {
      _purposes = pick.purposes;
      _customPurpose = pick.custom;
    });
  }

  Future<void> _editNote() async {
    final note = await showNoteSheet(context, current: _notes);
    if (note != null && mounted) setState(() => _notes = note);
  }

  Future<void> _save(AppState state, {bool addAnother = false}) async {
    setState(() => _submitted = true);
    final errors = _errors;
    if (!errors.isEmpty) {
      if (errors.name != null || errors.form != null) {
        setState(() => _editingDrug = true);
      }
      return;
    }
    final kitId = _kitId ?? state.selectedPharmacyId;
    final place = _place ?? state.placesOf(kitId).firstOrNull ?? '';
    final selected = _selectedEntry;
    final matched = _matchesCatalog;
    String? catalogValue(String? value) =>
        value == null || value.isEmpty ? null : value;
    final mode = _mode;
    final level = mode == StockMode.level;
    if (_original case final original?) {
      await _saveEdit(original, kitId: kitId, place: place);
      return;
    }
    setState(() => _saving = true);
    try {
      final scanned =
          widget.scannedGtin != null ||
          widget.boundCode != null ||
          widget.scanSource != null;
      if (scanned && _newPhoto == null) {
        final pick = await finalPackagePhoto(context, ref, _name.text.trim());
        if (!mounted || pick == null) return;
        if (pick is PhotoTaken) _newPhoto = pick.bytes;
      }
      final photo = _newPhoto;
      final photoId = photo == null
          ? null
          : await storePackagePhoto(ref, photo);
      final id = await ref
          .read(appControllerProvider.notifier)
          .addMedicine(
            pharmacyId: kitId,
            name: matched ? selected!.name : _name.text,
            activeIngredient: matched ? selected!.activeIngredient : null,
            form: _form,
            dosage: _dosage.text,
            quantity:
                mode == StockMode.count ||
                    (mode == StockMode.off && _countDevice)
                ? _quantity
                : 1,
            unit: _saveUnit,
            stockLevel: level ? _level : null,
            // An own medicine saved without an amount is not counted.
            tracksStock:
                (mode != StockMode.off || _countDevice) && !_amountUnknown,
            expiryDate: _expiryChoice == ExpiryChoice.date ? _expiry : null,
            noExpiry: _expiryChoice == ExpiryChoice.none,
            location: place,
            openedAt: level && _started ? _openedAt : null,
            afterOpeningDays: level && _started ? _afterOpeningDays : null,
            gtin: _gtin ?? _boundCode,
            catalogEntryId: matched && _selectedVariant?.isAmbiguous != true
                ? savedCatalogEntryId(selected!)
                : null,
            manufacturer: matched ? catalogValue(selected!.manufacturer) : null,
            packageDescription: matched
                ? catalogValue(selected!.packageDescription)
                : null,
            registrationId: matched
                ? catalogValue(selected!.registrationId)
                : null,
            registrationStatus: matched
                ? catalogValue(selected!.registrationStatus)
                : null,
            catalogVersion: matched
                ? catalogValue(selected!.sourceVersion)
                : null,
            purposes: _purposes,
            customPurpose: _customPurpose,
            notes: _notes,
            showNote: _showNote,
            photoId: photoId,
          );
      if (!mounted) return;
      final router = GoRouter.of(context);
      final batch = ref.read(addBatchProvider.notifier);
      if (widget.batch) {
        if (id != null) batch.add(id);
        context.pop(true);
        return;
      }
      if (addAnother) {
        // «Несколько упаковок подряд» (890:15548): this package starts the
        // batch, the next ones come from the scanner's quick card.
        batch.clear();
        if (id != null) batch.add(id);
        router.pushReplacement(AppRoutes.scannerMore);
        return;
      }
      if (id == null) {
        context.pop(true);
        return;
      }
      // «После сохранения / Карточка новой упаковки» (894:18224): the new
      // package's card over its kit, toast «… добавлен в «Дом» · Ещё одно».
      final savedName = readableDrugName(
        matched ? selected!.name : _name.text.trim(),
      );
      final kitName = state.kitById(kitId)?.name ?? '';
      // Figma 685:1080: ask about notifications once, after the first save.
      // The toast would cover the prompt's main button, so it is not shown
      // then: the prompt is the next step anyway.
      final prompt = OnboardingStore.shouldPromptNotifications;
      if (!prompt) {
        showAppToast(
          context,
          '$savedName добавлен в «$kitName»',
          actionLabel: 'Ещё одно',
          onAction: () => router.push(AppRoutes.scanner),
        );
      }
      await ref.read(appControllerProvider.notifier).selectPharmacy(kitId);
      router.go(AppRoutes.inventory);
      router.push(AppRoutes.medicine(id));
      if (prompt) router.push(AppRoutes.notificationsPrompt);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// «Сохранить изменения»: the package keeps its id, dates and reference
  /// texts; the drug, stock, expiry, place and «Ещё» come from the form.
  Future<void> _saveEdit(
    Medicine original, {
    required String kitId,
    required String place,
  }) async {
    final selected = _selectedEntry;
    final matched = _matchesCatalog;
    final sameDrug = readableDrugName(original.name) == _name.text.trim();
    String? keep(String? Function(DrugCatalogEntry) catalog, String? own) {
      if (matched) {
        final value = catalog(selected!);
        return value == null || value.isEmpty ? null : value;
      }
      return sameDrug ? own : null;
    }

    final mode = _mode;
    final level = mode == StockMode.level;
    setState(() => _saving = true);
    final photo = _newPhoto;
    final photoId = photo == null
        ? _photoId
        : await storePackagePhoto(ref, photo);
    if (!mounted) return;
    final updated = Medicine(
      photoId: photoId,
      photoAt: photo != null
          ? DateTime.now()
          : photoId == null
          ? null
          : original.photoAt,
      id: original.id,
      pharmacyId: kitId,
      name: matched
          ? selected!.name
          : sameDrug
          ? original.name
          : _name.text.trim(),
      activeIngredient: keep(
        (e) => e.activeIngredient,
        original.activeIngredient,
      ),
      form: _form,
      dosage: _dosage.text.trim(),
      quantity:
          mode == StockMode.count || (mode == StockMode.off && _countDevice)
          ? _quantity
          : 1,
      unit: _saveUnit,
      stockLevel: level ? _level : null,
      tracksStock: mode != StockMode.off || _countDevice,
      expiryDate: _expiryChoice == ExpiryChoice.date ? _expiry : null,
      noExpiry: _expiryChoice == ExpiryChoice.none,
      location: place,
      openedAt: level ? (_opened ? _openedAt : null) : original.openedAt,
      afterOpeningDays: level
          ? (_opened ? _afterOpeningDays : null)
          : original.afterOpeningDays,
      gtin: _gtin ?? _boundCode,
      catalogEntryId: matched && _selectedVariant?.isAmbiguous != true
          ? savedCatalogEntryId(selected!)
          : null,
      manufacturer: keep((e) => e.manufacturer, original.manufacturer),
      packageDescription: keep(
        (e) => e.packageDescription,
        original.packageDescription,
      ),
      registrationId: keep((e) => e.registrationId, original.registrationId),
      registrationStatus: keep(
        (e) => e.registrationStatus,
        original.registrationStatus,
      ),
      catalogVersion: keep((e) => e.sourceVersion, original.catalogVersion),
      purposes: _purposes,
      customPurpose: _customPurpose.trim().isEmpty
          ? null
          : _customPurpose.trim(),
      showNote: _showNote,
      notes: _notes.trim().isEmpty ? null : _notes.trim(),
      description: original.description,
      usage: original.usage,
      storage: original.storage,
      addedAt: original.addedAt,
      updatedAt: original.updatedAt,
      stockUpdatedAt: original.stockUpdatedAt,
    );
    try {
      final photos = ref.read(photoSyncProvider.notifier);
      await ref.read(appControllerProvider.notifier).replacePackage(updated);
      final old = original.photoId;
      if (old != null && old != photoId) await photos.forget(old);
      if (mounted) context.pop(true);
    } catch (_) {
      if (mounted) {
        showAppToast(
          context,
          'Не удалось сохранить упаковку. Повторите попытку.',
          bottomOffset: 24,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = ref.watch(appControllerProvider).asData?.value;
    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            TitleNavBar.modal(
              title: _editing ? 'Изменить упаковку' : 'Новая упаковка',
              onBack: _close,
            ),
            Expanded(
              child: state == null || _loading
                  ? const SizedBox.shrink()
                  : _editing && _original == null
                  ? Center(
                      child: Text(
                        'Упаковка не найдена',
                        style: AppTypography.bodyMedium.copyWith(
                          color: palette.textSecondary,
                        ),
                      ),
                    )
                  : Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: AppSpacing.maxContentWidth,
                        ),
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.page,
                            8,
                            AppSpacing.page,
                            24,
                          ),
                          // Keyed, so the name field keeps its state and
                          // focus when a banner or section appears above it.
                          children: [
                            for (final (i, (id, section)) in _sections(
                              state,
                            ).indexed)
                              KeyedSubtree(
                                key: ValueKey('section-$id'),
                                child: Padding(
                                  padding: EdgeInsets.only(top: i > 0 ? 24 : 0),
                                  child: section,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
            ),
            if (state != null && !_loading && (!_editing || _original != null))
              _bottomBar(state),
          ],
        ),
      ),
    );
  }

  /// Figma 890:15547 (2026-11-28): Препарат → Срок годности → Упаковка
  /// (Остаток when editing) → Где лежит → Ещё. The scan banners are gone;
  /// «Заполните сами» stays for a medicine that is not in the catalog.
  List<(String, Widget)> _sections(AppState state) {
    final errors = _errors;
    final mode = _mode;
    return [
      if (!_editing && _selectedEntry == null)
        (
          'banner',
          const StatusBanner(
            tone: StatusBannerTone.info,
            title: 'Заполните сами',
            text:
                'Препарата нет в справочнике. Хватит названия, формы и срока — '
                'остальное позже',
          ),
        ),
      ('drug', _drugSection(errors)),
      ('expiry', _expirySection(errors)),
      if (mode == StockMode.off)
        ('stock', _deviceStockSection())
      else if (_editing)
        ('package', _remainderSection())
      else
        ('package', _packageSection()),
      ('place', _placeSection(state)),
      ('more', _moreSection()),
    ];
  }

  /// «bottom bar»: pinned to the bottom on the screen background with a
  /// line on top — «Сохранить» and «Сохранить и добавить ещё», or
  /// «Сохранить изменения» and «Убрать из аптечки» when editing.
  Widget _bottomBar(AppState state) {
    final palette = context.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.background,
        border: Border(top: BorderSide(color: palette.divider, width: 0.5)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.page,
          12,
          AppSpacing.page,
          math.max(34.0, MediaQuery.viewPaddingOf(context).bottom),
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSpacing.maxContentWidth - 2 * AppSpacing.page,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppButton(
                  key: const ValueKey('package-save'),
                  label: _saving
                      ? 'Сохраняем…'
                      : _editing
                      ? 'Сохранить изменения'
                      : 'Сохранить',
                  onPressed: _saving ? null : () => _save(state),
                ),
                if (_editing || !widget.batch) ...[
                  const SizedBox(height: 4),
                  Center(
                    child: _editing
                        ? AppTextButton(
                            label: 'Убрать из аптечки',
                            color: palette.fail,
                            onPressed: () =>
                                context.pop(PackageEditResult.remove),
                          )
                        : AppTextButton(
                            label: 'Сохранить и добавить ещё',
                            color: palette.brandPrimary,
                            onPressed: _saving
                                ? null
                                : () => _save(state, addAnother: true),
                          ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _drugSection(PackageFormErrors errors) {
    if (_catalogMode) {
      return FormSection(
        title: 'Препарат',
        children: [
          CatalogItemCard(
            photo: _newPhoto,
            entry: _selectedEntry!,
            showPhoto: _selectedVariant?.isAmbiguous != true,
            onChange: () => setState(() => _editingDrug = true),
          ),
        ],
      );
    }
    final formOption = drugFormOptions
        .where((option) => option.form == _form)
        .firstOrNull;
    return FormSection(
      title: 'Препарат',
      children: [
        DrugNameField(
          controller: _name,
          error: errors.name != null,
          onChanged: _nameChanged,
          onSelected: _selectEntry,
        ),
        if (errors.name != null) FieldCaption(errors.name!, error: true),
        AppField(
          fieldKey: const ValueKey('drug-dosage-input'),
          label: 'Дозировка, например 500 мг',
          controller: _dosage,
          placeholderWhenEmpty: true,
          onChanged: _characteristicChanged,
        ),
        AppSelect(
          key: const ValueKey('drug-form-input'),
          label: 'Форма',
          required: true,
          error: errors.form != null,
          value: _form.isEmpty
              ? null
              : formOption?.form ?? readableDrugText(_form),
          onTap: _pickForm,
        ),
        if (errors.form != null) FieldCaption(errors.form!, error: true),
      ],
    );
  }

  /// «Упаковка» (890:15551, 890:16052, 890:16557): «Новая» from the
  /// catalog is a line «Целая упаковка — 20 таблеток» / «Полный флакон —
  /// 100 мл»; the counter or the level is only for «Уже начата». A liquid
  /// that is «Уже начата» is opened: its date and term are here too. An own
  /// medicine keeps the counter for «Новая»: its size is unknown.
  Widget _packageSection() {
    final size = _powder && !_pieces ? null : _packageSize;
    final level = _mode == StockMode.level;
    final fromCatalog = _selectedEntry != null && !_editingDrug;
    final whole = fromCatalog && !_started && (level || size != null);
    return FormSection(
      title: 'Упаковка',
      children: [
        if (!_powder)
          AppSegmented(
            labels: const ['Новая', 'Уже начата'],
            selected: _started ? 1 : 0,
            onChanged: (index) => setState(() {
              _started = index == 1;
              if (!_started) {
                _quantity = size ?? _quantity;
                _level = StockLevel.full;
              } else {
                if (_level == StockLevel.full) _level = StockLevel.moreThanHalf;
                if (level) _openedAt ??= DateUtils.dateOnly(DateTime.now());
              }
            }),
          ),
        if (_canChooseStock) _stockChoice(),
        if (whole && !_pieces && !_powder)
          FieldCaption(
            level
                ? fullContainerLabel(_form, _selectedEntry!)
                : 'Целая упаковка — ${quantityLabel(size!, _countUnit)}',
          )
        else if (level) ...[
          StockLevelBar(
            labels: [for (final item in StockLevel.values) item.label],
            level: _level.index,
            caption: _started || _powder ? '' : 'новый ${containerFor(_form)}',
            onChanged: (index) => setState(() {
              _level = StockLevel.values[index];
              _started = _level != StockLevel.full;
              if (_started) _openedAt ??= DateUtils.dateOnly(DateTime.now());
            }),
          ),
          if (_started) ...[
            AppSelect(
              label: 'Дата вскрытия',
              required: true,
              value: _openedAt == null ? null : compactDate(_openedAt!),
              onTap: _pickOpenedAt,
            ),
            AppSelect(
              label: 'Срок после вскрытия',
              value: _afterOpeningDays == null
                  ? null
                  : afterOpeningLabel(_afterOpeningDays!),
              onTap: _pickAfterOpening,
            ),
            const FieldCaption(
              'Смотрите в инструкции: «после вскрытия хранить не более…»',
            ),
          ],
        ] else
          _counter(
            title: _started || _powder ? 'Осталось' : 'В упаковке',
            caption: size == null
                ? ''
                : _started || _powder
                ? 'из $size в упаковке'
                : 'целая упаковка',
          ),
        if (_form.isEmpty)
          const FieldCaption(
            'Единица зависит от формы: таблетки, капсулы, свечи — штуками; '
            'капли, сиропы, мази — примерно или по штукам',
          ),
      ],
    );
  }

  /// «Изменить упаковку» (894:18072): «Остаток» without «Новая / Уже
  /// начата» — «Осталось 14 таблеток из 20 в упаковке».
  Widget _remainderSection() {
    final size = _powder && !_pieces ? null : _packageSize;
    return FormSection(
      title: 'Остаток',
      children: [
        if (_canChooseStock) _stockChoice(),
        if (_mode == StockMode.level)
          StockLevelBar(
            labels: [for (final item in StockLevel.values) item.label],
            level: _level.index,
            caption: '',
            onChanged: (index) =>
                setState(() => _level = StockLevel.values[index]),
          )
        else
          _counter(caption: size == null ? '' : 'из $size в упаковке'),
      ],
    );
  }

  /// An own medicine starts without an amount: «Не указано», «−» pale
  /// (890:16557).
  bool get _amountUnknown =>
      !_editing &&
      _selectedEntry == null &&
      _packageSize == null &&
      !_quantityEdited &&
      _mode == StockMode.count;

  Widget _counter({String caption = '', String title = 'Осталось'}) {
    final unknown = _amountUnknown;
    return StockCounter(
      key: const ValueKey('package-quantity'),
      onValueTap: () async {
        final count = await showQuantitySheet(
          context,
          current: unknown ? null : _quantity,
          allowZero: _editing,
        );
        if (count == null || !mounted) return;
        setState(() {
          _quantity = count;
          _quantityEdited = true;
          if (_packageSize != null && count < _packageSize!) _started = true;
        });
      },
      title: title,
      value: unknown ? 'Не указано' : quantityLabel(_quantity, _countUnit),
      caption: _pieces && _canChooseStock && caption.isEmpty && !_editing
          ? 'Нажмите, чтобы ввести число'
          : unknown
          ? ''
          : caption,
      // A saved package may be used up; a new one has at least one.
      onMinus: !unknown && _quantity > (_editing ? 0 : 1)
          ? () => setState(() {
              _quantity--;
              _quantityEdited = true;
              if (_packageSize != null) _started = true;
            })
          : null,
      onPlus: () => setState(() {
        if (unknown) {
          _quantity = 1;
        } else {
          _quantity++;
        }
        _quantityEdited = true;
      }),
    );
  }

  /// «Форма / Без срока годности» (890:16408): devices are not counted.
  Widget _deviceStockSection() => FormSection(
    title: 'Остаток',
    children: [
      SwitchRow(
        title: 'Считать остаток',
        value: _countDevice,
        onChanged: (value) => setState(() => _countDevice = value),
      ),
      if (_countDevice) _counter(),
      if (!_countDevice) const FieldCaption('Для приборов количество не важно'),
    ],
  );

  Widget _expirySection(PackageFormErrors errors) => FormSection(
    title: 'Срок годности',
    children: [
      if (_expiryChoice == ExpiryChoice.date) ...[
        AppSelect(
          key: const ValueKey('package-expiry-input'),
          label: 'Месяц и год',
          required: true,
          error: errors.expiry != null,
          value: _expiry == null ? null : monthYearLabel(_expiry!),
          onTap: _pickExpiry,
        ),
        if (errors.expiry != null) FieldCaption(errors.expiry!, error: true),
      ],
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          AppChip(
            label: 'Укажу позже',
            selected: _expiryChoice == ExpiryChoice.later,
            onTap: () => _toggleExpiryChoice(ExpiryChoice.later),
          ),
          AppChip(
            label: 'Без срока годности',
            selected: _expiryChoice == ExpiryChoice.none,
            onTap: () => _toggleExpiryChoice(ExpiryChoice.none),
          ),
        ],
      ),
      if (_expiryChoice == ExpiryChoice.later)
        const FieldCaption(
          'Напомним указать срок. В карточке будет «Срок не указан»',
        ),
      if (_expiryChoice == ExpiryChoice.none)
        const FieldCaption(
          'Для приборов, бинтов и пластырей. Предупреждений о сроке не будет',
        ),
    ],
  );

  Widget _placeSection(AppState state) {
    final kitId = _kitId ?? state.selectedPharmacyId;
    final kit = state.kitById(kitId);
    final places = state.placesOf(kitId);
    final place = _place ?? places.firstOrNull ?? '';
    return FormSection(
      title: 'Где лежит',
      children: [
        AppSelect(
          key: const ValueKey('package-kit-input'),
          label: 'Аптечка',
          required: true,
          value: kit?.name,
          onTap: () => _pickKit(state),
        ),
        // One scrolling ribbon, «+ Новое место» first (2026-11-28).
        SingleChildScrollView(
          key: const ValueKey('package-location-input'),
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            children: [
              AppChip(
                label: '+ Новое место',
                selected: false,
                onTap: () => _addPlace(state, kitId),
              ),
              for (final item in places) ...[
                const SizedBox(width: 8),
                AppChip(
                  label: item,
                  icon: item == place ? 'pin-16-white' : 'pin-16-brand',
                  selected: item == place,
                  onTap: () =>
                      setState(() => _place = item == place ? '' : item),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _pickPhoto() async {
    final pick = await pickPackagePhoto(
      context,
      ref,
      canRemove: _newPhoto != null || _photoId != null,
    );
    if (!mounted || pick == null) return;
    setState(() {
      switch (pick) {
        case PhotoTaken(:final bytes):
          _newPhoto = bytes;
        case PhotoSkipped():
          return;
        case PhotoRemoved():
          _newPhoto = null;
          _photoId = null;
      }
    });
  }

  Widget _moreSection() {
    final entry = _selectedEntry;
    final ownPhoto = _newPhoto != null || _photoId != null;
    final catalogPhoto =
        entry != null &&
        _selectedVariant?.isAmbiguous != true &&
        ref.watch(drugPhotoProvider(entry.gtin)).asData?.value != null;
    return FormSection(
      title: 'Ещё',
      hint: 'Можно заполнить позже — в карточке упаковки',
      children: [
        ActionGroup(
          children: [
            ActionRow(
              title: 'Для чего',
              subtitle: purposesLabel(_purposes, _customPurpose),
              onTap: _pickPurpose,
            ),
            ActionRow(
              title: 'Фото упаковки',
              subtitle: ownPhoto
                  ? 'Своё фото'
                  : catalogPhoto
                  ? 'Из справочника'
                  : null,
              onTap: _pickPhoto,
            ),
            SwitchRow(
              title: 'Показывать заметку',
              value: _showNote,
              onChanged: (value) => setState(() => _showNote = value),
            ),
            if (_showNote)
              ActionRow(
                title: 'Заметка',
                subtitle: _notes.isEmpty ? null : _notes,
                onTap: _editNote,
              ),
          ],
        ),
      ],
    );
  }
}
