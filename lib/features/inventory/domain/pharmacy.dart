import 'package:aptechka/features/inventory/domain/kit_icon.dart';

/// «у Ольги», «у Сергея»: the owner's name after «у». Female names ending
/// in «а»/«я» take «и»/«ы», male names on a consonant take «а».
String ownerGenitive(String name) {
  if (name.isEmpty) return 'владельца';
  final last = name[name.length - 1];
  final stem = name.substring(0, name.length - 1);
  if (last == 'а') {
    return 'гкхжчшщ'.contains(stem.isEmpty ? '' : stem[stem.length - 1])
        ? '$stemи'
        : '$stemы';
  }
  if (last == 'я') return '$stemи';
  if (last == 'й') return '$stemя';
  if (last == 'ь') return '$stemя';
  return '$nameа';
}

class Pharmacy {
  const Pharmacy({
    required this.id,
    required this.name,
    required this.ownerLabel,
    required this.isShared,
    required this.canEdit,
    this.ownerAccountId,
    this.icon = KitIcon.home,
    this.checkedAt,
    this.createdAt,
    this.places = const [],
  });

  final String id;
  final String name;

  /// Owner's display name; «Вы» for the user's own kits.
  final String ownerLabel;
  final bool isShared;
  final bool canEdit;
  final String? ownerAccountId;
  final KitIcon icon;

  /// When the contents were last checked or changed.
  final DateTime? checkedAt;

  /// When the kit was created; `null` for kits from older versions.
  final DateTime? createdAt;

  /// Storage places in the user's order («Места хранения»).
  final List<String> places;

  bool get isOwn => ownerLabel == 'Вы';

  /// The server keeps the kit as a shared one («Общий доступ»). The demo
  /// kits of old versions are marked shared but have no owner account.
  bool get inSharedCloud => isShared && ownerAccountId != null;

  /// Second line of the «kit card»: «Общая · владелец Ольга»,
  /// «Только просмотр · владелец Сергей», «Общая · вы владелец». A private
  /// own kit has none.
  String? get accessLabel {
    if (isOwn && !isShared) return null;
    final access = canEdit ? 'Общая' : 'Только просмотр';
    return isOwn ? '$access · вы владелец' : '$access · владелец $ownerLabel';
  }

  Pharmacy copyWith({
    String? name,
    KitIcon? icon,
    DateTime? checkedAt,
    String? ownerLabel,
    String? ownerAccountId,
    List<String>? places,
  }) => Pharmacy(
    places: places ?? this.places,
    id: id,
    name: name ?? this.name,
    ownerLabel: ownerLabel ?? this.ownerLabel,
    isShared: isShared,
    canEdit: canEdit,
    ownerAccountId: ownerAccountId ?? this.ownerAccountId,
    icon: icon ?? this.icon,
    checkedAt: checkedAt ?? this.checkedAt,
    createdAt: createdAt,
  );

  Pharmacy withOwner(String accountId) =>
      copyWith(ownerLabel: 'Вы', ownerAccountId: accountId);

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'ownerLabel': ownerLabel,
    'isShared': isShared,
    'canEdit': canEdit,
    'ownerAccountId': ownerAccountId,
    'icon': icon.name,
    'checkedAt': checkedAt?.toIso8601String(),
    'createdAt': createdAt?.toIso8601String(),
    'places': places,
  };

  factory Pharmacy.fromJson(Map<String, Object?> json) {
    final name = json['name']! as String;
    final icon = json['icon'] as String?;
    return Pharmacy(
      id: json['id']! as String,
      name: name,
      ownerLabel: json['ownerLabel'] as String? ?? 'Вы',
      isShared: json['isShared'] as bool? ?? false,
      canEdit: json['canEdit'] as bool? ?? true,
      ownerAccountId: json['ownerAccountId'] as String?,
      icon: icon == null ? KitIcon.suggest(name) : KitIcon.parse(icon),
      checkedAt: DateTime.tryParse(json['checkedAt'] as String? ?? ''),
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
      places: (json['places'] as List?)?.cast<String>() ?? const [],
    );
  }
}
