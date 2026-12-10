/// «Общий доступ» as the server (`server/kits.py`) describes it.
library;

/// Who a person is in a shared kit: its owner, a member who may change
/// packages («Может изменять») or one who only reads («Только просмотр»).
enum KitRole {
  owner,
  edit,
  view;

  static KitRole parse(Object? value) => switch (value) {
    'owner' => KitRole.owner,
    'edit' => KitRole.edit,
    _ => KitRole.view,
  };

  bool get canEdit => this != KitRole.view;

  /// «Владелец», «Может изменять», «Только просмотр».
  String get label => switch (this) {
    KitRole.owner => 'Владелец',
    KitRole.edit => 'Может изменять',
    KitRole.view => 'Только просмотр',
  };
}

DateTime? _time(Object? value) =>
    value is int ? DateTime.fromMillisecondsSinceEpoch(value * 1000) : null;

class KitPerson {
  const KitPerson({
    required this.id,
    required this.name,
    required this.role,
    this.joinedAt,
    this.added = 0,
    this.lastChangeAt,
  });

  final String id;

  /// `null` — the account was deleted («Бывший участник»).
  final String? name;
  final KitRole role;
  final DateTime? joinedAt;

  /// Packages this person added (kept 30 days).
  final int added;
  final DateTime? lastChangeAt;

  factory KitPerson.fromServer(Map<String, Object?> json) => KitPerson(
    id: json['id']! as String,
    name: json['name'] as String?,
    role: KitRole.parse(json['role']),
    joinedAt: _time(json['joinedAt']),
    added: json['added'] as int? ?? 0,
    lastChangeAt: _time(json['lastChangeAt']),
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'role': role.name,
    'joinedAt': _seconds(joinedAt),
    'added': added,
    'lastChangeAt': _seconds(lastChangeAt),
  };
}

int? _seconds(DateTime? value) =>
    value == null ? null : value.millisecondsSinceEpoch ~/ 1000;

/// A link sent and not yet answered.
class KitInvite {
  const KitInvite({
    required this.id,
    required this.role,
    required this.expiresAt,
    this.token,
  });

  final String id;
  final KitRole role;
  final DateTime expiresAt;

  /// Only right after creating it: the server keeps a hash.
  final String? token;

  factory KitInvite.fromServer(Map<String, Object?> json) => KitInvite(
    id: json['id']! as String,
    role: KitRole.parse(json['role']),
    expiresAt: _time(json['expiresAt'])!,
    token: json['token'] as String?,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'role': role.name,
    'expiresAt': _seconds(expiresAt),
  };
}

/// What a save changed in one package («Недавние изменения»).
enum KitChangeKind { added, removed, moved, stock, opened, edited }

class KitChange {
  const KitChange({
    required this.at,
    required this.byId,
    required this.byName,
    required this.kind,
    required this.medicineId,
    required this.medicine,
    this.detail = '',
  });

  final DateTime at;
  final String byId;
  final String? byName;
  final KitChangeKind kind;
  final String medicineId;
  final String medicine;

  /// The new place for [KitChangeKind.moved]; JSON of the amounts for
  /// [KitChangeKind.stock].
  final String detail;

  factory KitChange.fromServer(Map<String, Object?> json) {
    final by = Map<String, Object?>.from(json['by']! as Map);
    return KitChange(
      at: _time(json['at'])!,
      byId: by['id']! as String,
      byName: by['name'] as String?,
      kind: KitChangeKind.values.firstWhere(
        (kind) => kind.name == json['kind'],
        orElse: () => KitChangeKind.edited,
      ),
      medicineId: json['medicineId']! as String,
      medicine: json['medicine'] as String? ?? '',
      detail: json['detail'] as String? ?? '',
    );
  }

  Map<String, Object?> toJson() => {
    'at': _seconds(at),
    'by': {'id': byId, 'name': byName},
    'kind': kind.name,
    'medicineId': medicineId,
    'medicine': medicine,
    'detail': detail,
  };
}

/// One shared kit: its document (`{"pharmacy", "medicines"}`), who takes
/// part and what changed lately.
class SharedKitSnapshot {
  const SharedKitSnapshot({
    required this.id,
    required this.role,
    required this.revision,
    required this.data,
    required this.owner,
    this.members = const [],
    this.invites = const [],
    this.changes = const [],
    this.updatedAt,
    this.updatedById,
    this.updatedByName,
  });

  final String id;
  final KitRole role;
  final int revision;
  final Map<String, Object?> data;
  final KitPerson owner;
  final List<KitPerson> members;

  /// Only the owner sees them.
  final List<KitInvite> invites;
  final List<KitChange> changes;
  final DateTime? updatedAt;
  final String? updatedById;
  final String? updatedByName;

  /// The owner first, then the members in the order they joined.
  List<KitPerson> get people => [owner, ...members];

  factory SharedKitSnapshot.fromServer(Map<String, Object?> json) {
    List<Map<String, Object?>> list(String key) => [
      for (final item in (json[key] as List? ?? const []))
        Map<String, Object?>.from(item as Map),
    ];
    final updatedBy = json['updatedBy'];
    return SharedKitSnapshot(
      id: json['id']! as String,
      role: KitRole.parse(json['role']),
      revision: json['revision'] as int? ?? 0,
      data: Map<String, Object?>.from(json['data']! as Map),
      owner: KitPerson.fromServer(
        Map<String, Object?>.from(json['owner']! as Map),
      ),
      members: list('members').map(KitPerson.fromServer).toList(),
      invites: list('invites').map(KitInvite.fromServer).toList(),
      changes: list('changes').map(KitChange.fromServer).toList(),
      updatedAt: _time(json['updatedAt']),
      updatedById: updatedBy is Map ? updatedBy['id'] as String? : null,
      updatedByName: updatedBy is Map ? updatedBy['name'] as String? : null,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'role': role.name,
    'revision': revision,
    'data': data,
    'owner': owner.toJson(),
    'members': [for (final item in members) item.toJson()],
    'invites': [for (final item in invites) item.toJson()],
    'changes': [for (final item in changes) item.toJson()],
    'updatedAt': _seconds(updatedAt),
    'updatedBy': updatedById == null
        ? null
        : {'id': updatedById, 'name': updatedByName},
  };

  SharedKitSnapshot copyWith({
    int? revision,
    Map<String, Object?>? data,
    DateTime? updatedAt,
  }) => SharedKitSnapshot(
    id: id,
    role: role,
    revision: revision ?? this.revision,
    data: data ?? this.data,
    owner: owner,
    members: members,
    invites: invites,
    changes: changes,
    updatedAt: updatedAt ?? this.updatedAt,
    updatedById: updatedById,
    updatedByName: updatedByName,
  );
}

/// What an invitation link opens.
enum InviteStatus { pending, accepted, declined, revoked, expired }

class InvitePreview {
  const InvitePreview({
    required this.kitId,
    required this.kitName,
    required this.ownerName,
    required this.role,
    required this.status,
    this.icon,
    this.yourRole,
  });

  final String kitId;

  /// Empty, like the owner's name, once the link is answered or old.
  final String kitName;
  final String? icon;
  final String ownerName;
  final KitRole role;
  final InviteStatus status;

  /// The signed-in person already takes part in the kit.
  final KitRole? yourRole;

  factory InvitePreview.fromServer(Map<String, Object?> json) => InvitePreview(
    kitId: json['kitId']! as String,
    kitName: json['kitName'] as String? ?? '',
    icon: json['icon'] as String?,
    ownerName: json['ownerName'] as String? ?? 'Владелец',
    role: KitRole.parse(json['role']),
    status: InviteStatus.values.firstWhere(
      (status) => status.name == json['status'],
      orElse: () => InviteStatus.expired,
    ),
    yourRole: json['yourRole'] == null ? null : KitRole.parse(json['yourRole']),
  );
}
