import 'package:aptechka/features/medicines/domain/medicine_purpose.dart';
import 'package:aptechka/features/medicines/domain/stock_level.dart';

enum MedicineStatus { okay, expiringSoon, expired, unknown }

class Medicine {
  const Medicine({
    required this.id,
    required this.name,
    required this.form,
    required this.dosage,
    required this.quantity,
    required this.unit,
    required this.location,
    this.pharmacyId = 'home',
    this.expiryDate,
    this.openedAt,
    this.afterOpeningDays,
    this.activeIngredient,
    this.gtin,
    this.notes,
    this.showNote,
    this.catalogEntryId,
    this.manufacturer,
    this.packageDescription,
    this.registrationId,
    this.registrationStatus,
    this.catalogVersion,
    this.purposes = const [],
    this.customPurpose,
    this.stockLevel,
    this.tracksStock = true,
    this.noExpiry = false,
    this.description,
    this.usage,
    this.storage,
    this.addedAt,
    this.updatedAt,
    this.stockUpdatedAt,
    this.photoId,
    this.photoAt,
  });

  final String id;
  final String pharmacyId;
  final String name;
  final String? activeIngredient;
  final String form;
  final String dosage;
  final int quantity;
  final String unit;
  final DateTime? expiryDate;
  final DateTime? openedAt;
  final int? afterOpeningDays;
  final String location;
  final String? gtin;
  final String? notes;
  final bool? showNote;

  bool get noteVisible => showNote ?? (notes?.trim().isNotEmpty ?? false);
  final String? catalogEntryId;
  final String? manufacturer;
  final String? packageDescription;
  final String? registrationId;
  final String? registrationStatus;
  final String? catalogVersion;

  /// «Для чего» marks (several can be chosen); the first one is the tag
  /// on the package card.
  final List<MedicinePurpose> purposes;

  /// «Свой вариант» of the «Для чего» sheet.
  final String? customPurpose;

  /// The package has [purpose] among its marks.
  bool isFor(MedicinePurpose purpose) => purposes.contains(purpose);

  /// «Температура, Головная боль»; `null` without marks.
  String? get purposeLabel => purposesLabel(purposes, customPurpose);

  /// Approximate remainder for drops, syrups and creams; `null` when the
  /// stock is counted in pieces.
  final StockLevel? stockLevel;

  /// `false` for devices: «Считать остаток» is off.
  final bool tracksStock;

  /// «Без срока годности»: devices, bandages, plasters. No expiry warnings.
  final bool noExpiry;

  /// Short description under the photo («Жаропонижающее и
  /// обезболивающее»); optional.
  final String? description;

  /// «Как применять» from the reference; optional.
  final String? usage;

  /// «Условия хранения» («Не выше 25 °C», «2–8 °C»); optional.
  final String? storage;

  /// When the package was added and last changed («Добавлено … · изменено …»).
  final DateTime? addedAt;
  final DateTime? updatedAt;

  /// When the remainder was last changed («обновлено 20 октября»).
  final DateTime? stockUpdatedAt;

  /// The package's own photo (`PackagePhotoStore`, on the server — `/api/photos`).
  /// `null` — the catalog photo or the placeholder.
  final String? photoId;

  /// When the own photo was taken («Фото от 12 июля 2026»).
  final DateTime? photoAt;

  String get dosageLabel => dosage.isEmpty ? 'Дозировка не указана' : dosage;

  String get groupKey =>
      '${name.trim().toLowerCase()}|${form.trim().toLowerCase()}|${dosage.trim().toLowerCase()}';

  DateTime? get afterOpeningExpiry {
    if (openedAt == null || afterOpeningDays == null) return null;
    // 365 is the persisted yearly option. Clamp leap day to February 28.
    if (afterOpeningDays == 365) {
      final start = openedAt!;
      return DateTime(
        start.year + 1,
        start.month,
        start.month == 2 && start.day == 29 ? 28 : start.day,
      );
    }
    return DateTime(
      openedAt!.year,
      openedAt!.month,
      openedAt!.day,
    ).add(Duration(days: afterOpeningDays!));
  }

  DateTime? get effectiveExpiryDate {
    final afterOpening = afterOpeningExpiry;
    if (expiryDate == null) return afterOpening;
    if (afterOpening == null) return expiryDate;
    return expiryDate!.isBefore(afterOpening) ? expiryDate : afterOpening;
  }

  bool get hasIncompleteExpiryData =>
      (expiryDate == null && !noExpiry) ||
      (openedAt != null && afterOpeningDays == null);

  MedicineStatus statusAt(DateTime now, {int warningDays = 30}) {
    final today = DateTime(now.year, now.month, now.day);
    final expiry = effectiveExpiryDate;
    if (expiry != null && expiry.isBefore(today)) return MedicineStatus.expired;
    if (hasIncompleteExpiryData) return MedicineStatus.unknown;
    // Only «Без срока годности» packages get here without a date.
    if (expiry == null) return MedicineStatus.okay;
    if (expiry.difference(today).inDays <= warningDays) {
      return MedicineStatus.expiringSoon;
    }
    return MedicineStatus.okay;
  }

  int? daysUntilExpiry(DateTime now) {
    final expiry = effectiveExpiryDate;
    if (expiry == null || hasIncompleteExpiryData) return null;
    final today = DateTime(now.year, now.month, now.day);
    return expiry.difference(today).inDays;
  }

  Medicine copyWith({
    String? id,
    String? pharmacyId,
    int? quantity,
    String? location,
    DateTime? expiryDate,
    bool clearExpiryDate = false,
    DateTime? openedAt,
    bool clearOpenedAt = false,
    int? afterOpeningDays,
    bool clearAfterOpeningDays = false,
    List<MedicinePurpose>? purposes,
    String? customPurpose,
    StockLevel? stockLevel,
    bool? tracksStock,
    bool? noExpiry,
    DateTime? addedAt,
    DateTime? updatedAt,
    DateTime? stockUpdatedAt,
    String? notes,
    bool? showNote,
    String? photoId,
    DateTime? photoAt,
    bool clearPhoto = false,
  }) => Medicine(
    photoId: clearPhoto ? null : photoId ?? this.photoId,
    photoAt: clearPhoto ? null : photoAt ?? this.photoAt,
    description: description,
    usage: usage,
    storage: storage,
    addedAt: addedAt ?? this.addedAt,
    updatedAt: updatedAt ?? this.updatedAt,
    stockUpdatedAt: stockUpdatedAt ?? this.stockUpdatedAt,
    purposes: purposes ?? this.purposes,
    customPurpose: customPurpose == null
        ? this.customPurpose
        : (customPurpose.trim().isEmpty ? null : customPurpose.trim()),
    stockLevel: stockLevel ?? this.stockLevel,
    tracksStock: tracksStock ?? this.tracksStock,
    noExpiry: noExpiry ?? this.noExpiry,
    id: id ?? this.id,
    pharmacyId: pharmacyId ?? this.pharmacyId,
    name: name,
    activeIngredient: activeIngredient,
    form: form,
    dosage: dosage,
    quantity: quantity ?? this.quantity,
    unit: unit,
    expiryDate: clearExpiryDate ? null : expiryDate ?? this.expiryDate,
    openedAt: clearOpenedAt ? null : openedAt ?? this.openedAt,
    afterOpeningDays: clearAfterOpeningDays
        ? null
        : afterOpeningDays ?? this.afterOpeningDays,
    location: location ?? this.location,
    gtin: gtin,
    showNote: showNote ?? this.showNote,
    notes: notes == null ? this.notes : (notes.isEmpty ? null : notes),
    catalogEntryId: catalogEntryId,
    manufacturer: manufacturer,
    packageDescription: packageDescription,
    registrationId: registrationId,
    registrationStatus: registrationStatus,
    catalogVersion: catalogVersion,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'pharmacyId': pharmacyId,
    'name': name,
    'activeIngredient': activeIngredient,
    'form': form,
    'dosage': dosage,
    'quantity': quantity,
    'unit': unit,
    'expiryDate': expiryDate?.toIso8601String(),
    'openedAt': openedAt?.toIso8601String(),
    'afterOpeningDays': afterOpeningDays,
    'location': location,
    'gtin': gtin,
    'notes': notes,
    if (showNote != null) 'showNote': showNote,
    'catalogEntryId': catalogEntryId,
    'manufacturer': manufacturer,
    'packageDescription': packageDescription,
    'registrationId': registrationId,
    'registrationStatus': registrationStatus,
    'catalogVersion': catalogVersion,
    'purposes': [for (final purpose in purposes) purpose.name],
    'customPurpose': customPurpose,
    'stockLevel': stockLevel?.name,
    'tracksStock': tracksStock,
    'noExpiry': noExpiry,
    'description': description,
    'usage': usage,
    'storage': storage,
    'addedAt': addedAt?.toIso8601String(),
    'updatedAt': updatedAt?.toIso8601String(),
    'stockUpdatedAt': stockUpdatedAt?.toIso8601String(),
    'photoId': photoId,
    'photoAt': photoAt?.toIso8601String(),
  };

  factory Medicine.fromJson(Map<String, Object?> json) => Medicine(
    id: json['id']! as String,
    pharmacyId: json['pharmacyId'] as String? ?? 'home',
    name: json['name']! as String,
    activeIngredient: json['activeIngredient'] as String?,
    form: json['form']! as String,
    dosage: json['dosage']! as String,
    quantity: json['quantity']! as int,
    unit: json['unit']! as String,
    expiryDate: json['expiryDate'] == null
        ? null
        : DateTime.parse(json['expiryDate']! as String),
    openedAt: json['openedAt'] == null
        ? null
        : DateTime.parse(json['openedAt']! as String),
    afterOpeningDays: json['afterOpeningDays'] as int?,
    location: json['location']! as String,
    gtin: json['gtin'] as String?,
    showNote: json['showNote'] as bool?,
    notes: json['notes'] as String?,
    catalogEntryId: json['catalogEntryId'] as String?,
    manufacturer: json['manufacturer'] as String?,
    packageDescription: json['packageDescription'] as String?,
    registrationId: json['registrationId'] as String?,
    registrationStatus: json['registrationStatus'] as String?,
    catalogVersion: json['catalogVersion'] as String?,
    // Before 890:15550 a package kept one `purpose`.
    purposes: [
      for (final name
          in json['purposes'] as List<Object?>? ?? [?json['purpose']])
        ?MedicinePurpose.parse(name as String?),
    ],
    customPurpose: json['customPurpose'] as String?,
    stockLevel: StockLevel.parse(json['stockLevel'] as String?),
    tracksStock: json['tracksStock'] as bool? ?? true,
    noExpiry: json['noExpiry'] as bool? ?? false,
    description: json['description'] as String?,
    usage: json['usage'] as String?,
    storage: json['storage'] as String?,
    addedAt: DateTime.tryParse(json['addedAt'] as String? ?? ''),
    updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
    stockUpdatedAt: DateTime.tryParse(json['stockUpdatedAt'] as String? ?? ''),
    photoId: json['photoId'] as String?,
    photoAt: DateTime.tryParse(json['photoAt'] as String? ?? ''),
  );
}
