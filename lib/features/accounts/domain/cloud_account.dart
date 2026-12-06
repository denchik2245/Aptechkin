/// The signed-in account as the account server (`server/`) describes it.
///
/// It is cached on the device (name and address, no tokens) so the app can
/// show who is signed in without a network round trip and when offline.
class CloudAccount {
  const CloudAccount({
    required this.id,
    required this.name,
    this.email,
    this.hasYandex = false,
    this.createdAt,
    this.cloudEnabled = false,
  });

  final String id;
  final String name;

  /// Confirmed address of the «почта» sign-in method, if the account has one.
  final String? email;
  final bool hasYandex;
  final DateTime? createdAt;

  /// The server keeps this account's kits (`GET /api/cloud`). For now only
  /// the operator's own account (APP_ADMIN_EMAILS); for others kits stay on
  /// the phone.
  final bool cloudEnabled;

  /// Letter on the round avatar («А» for «Анна»); the address when the name
  /// is the server default.
  String get initial {
    final source = name.trim().isNotEmpty && name != defaultName
        ? name.trim()
        : (email ?? name).trim();
    return source.isEmpty
        ? '?'
        : String.fromCharCode(source.runes.first).toUpperCase();
  }

  /// The line under the name: the address and the other sign-in methods
  /// («anna@example.test · Яндекс ID»).
  String get methodsLabel =>
      [?email, if (hasYandex) 'Яндекс ID'].join(' · ');

  /// Name the server gives a new account until the person changes it.
  static const defaultName = 'Мой аккаунт';

  CloudAccount copyWith({String? name}) => CloudAccount(
    id: id,
    name: name ?? this.name,
    email: email,
    hasYandex: hasYandex,
    createdAt: createdAt,
    cloudEnabled: cloudEnabled,
  );

  /// Parses `GET /api/account`.
  factory CloudAccount.fromServer(Map<String, Object?> json) {
    final identities = (json['identities'] as List? ?? const [])
        .map((item) => Map<String, Object?>.from(item as Map))
        .toList();
    String? subject(String provider) => identities
        .where((item) => item['provider'] == provider)
        .map((item) => item['subject'] as String?)
        .firstOrNull;
    final created = json['createdAt'];
    return CloudAccount(
      id: json['id'] as String,
      name: json['name'] as String,
      email: subject('email'),
      hasYandex: subject('yandex') != null,
      createdAt: created is int
          ? DateTime.fromMillisecondsSinceEpoch(created * 1000)
          : null,
      cloudEnabled: json['cloudEnabled'] == true,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'hasYandex': hasYandex,
    'createdAt': createdAt?.toIso8601String(),
    'cloudEnabled': cloudEnabled,
  };

  factory CloudAccount.fromJson(Map<String, Object?> json) => CloudAccount(
    id: json['id'] as String,
    name: json['name'] as String,
    email: json['email'] as String?,
    hasYandex: json['hasYandex'] as bool? ?? false,
    createdAt: json['createdAt'] == null
        ? null
        : DateTime.parse(json['createdAt'] as String),
    cloudEnabled: json['cloudEnabled'] as bool? ?? false,
  );

  @override
  bool operator ==(Object other) =>
      other is CloudAccount &&
      other.id == id &&
      other.name == name &&
      other.email == email &&
      other.hasYandex == hasYandex &&
      other.createdAt == createdAt &&
      other.cloudEnabled == cloudEnabled;

  @override
  int get hashCode =>
      Object.hash(id, name, email, hasYandex, createdAt, cloudEnabled);
}

/// What the app knows about the account on this device.
class AccountState {
  const AccountState({
    this.account,
    this.offline = false,
    this.available = true,
  });

  /// `null` — not signed in.
  final CloudAccount? account;

  /// The account is shown from the device cache: the server did not answer.
  final bool offline;

  /// This build knows where the account server is (`APTECHKIN_API`; the web
  /// build always uses its own origin).
  final bool available;

  bool get signedIn => account != null;
}

/// A one-time code sent by mail (`POST /api/auth/email/start`).
class EmailChallenge {
  const EmailChallenge({
    required this.id,
    required this.binding,
    required this.email,
    required this.purpose,
    this.retryAfter = const Duration(seconds: 60),
    this.devCode,
  });

  final String id;
  final String binding;

  /// The address the code went to (for `reauth` — the account's own).
  final String email;
  final EmailPurpose purpose;
  final Duration retryAfter;

  /// Development server only, for addresses at `example.test`: the code is
  /// returned instead of being mailed.
  final String? devCode;
}

enum EmailPurpose {
  /// Sign in or create an account.
  signin,

  /// Confirm the person at an open session again (before deletion).
  reauth,
}

/// The account's copy of the kits (`GET /api/cloud`): revision 0 and no
/// data — nothing saved yet.
class CloudSnapshot {
  const CloudSnapshot({required this.revision, this.data, this.updatedAt});

  final int revision;
  final Map<String, Object?>? data;
  final DateTime? updatedAt;

  factory CloudSnapshot.fromServer(Map<String, Object?> json) {
    final updated = json['updatedAt'];
    final data = json['data'];
    return CloudSnapshot(
      revision: json['revision'] as int? ?? 0,
      data: data is Map ? Map<String, Object?>.from(data) : null,
      updatedAt: updated is int
          ? DateTime.fromMillisecondsSinceEpoch(updated * 1000)
          : null,
    );
  }
}
