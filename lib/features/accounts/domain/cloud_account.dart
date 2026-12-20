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
    this.leafletSearch = false,
    this.cloudOffered = false,
    this.consentVersion,
    this.consentSignedAt,
    this.consentCurrent = false,
  });

  // Session capability, never restored from the offline cache.
  final bool leafletSearch;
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

  /// The server keeps kits once the health-data consent is signed
  /// (`cloudOffered`); [consentVersion] is the edition to sign.
  final bool cloudOffered;
  final String? consentVersion;

  /// When the person signed the consent; `null` — not signed or revoked.
  final DateTime? consentSignedAt;

  /// The signed edition is the current one. An older one keeps the cloud
  /// closed until the new edition is signed.
  final bool consentCurrent;

  /// The consent is signed (any edition) and can be revoked.
  bool get consentSigned => consentSignedAt != null;

  /// The cloud is offered but closed: sign (or sign again) to open it.
  bool get needsConsent => cloudOffered && !cloudEnabled;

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
  String get methodsLabel => [?email, if (hasYandex) 'Яндекс ID'].join(' · ');

  /// Name the server gives a new account until the person changes it.
  static const defaultName = 'Мой аккаунт';

  CloudAccount copyWith({String? name}) => CloudAccount(
    id: id,
    name: name ?? this.name,
    email: email,
    hasYandex: hasYandex,
    createdAt: createdAt,
    cloudEnabled: cloudEnabled,
    leafletSearch: leafletSearch,
    cloudOffered: cloudOffered,
    consentVersion: consentVersion,
    consentSignedAt: consentSignedAt,
    consentCurrent: consentCurrent,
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
    final consent = json['healthConsent'];
    final signed = consent is Map ? consent['signedAt'] : null;
    return CloudAccount(
      id: json['id'] as String,
      name: json['name'] as String,
      email: subject('email'),
      hasYandex: subject('yandex') != null,
      createdAt: created is int
          ? DateTime.fromMillisecondsSinceEpoch(created * 1000)
          : null,
      cloudEnabled: json['cloudEnabled'] == true,
      leafletSearch: json['leafletSearch'] == true,
      cloudOffered: json['cloudOffered'] == true,
      consentVersion: json['healthConsentVersion'] as String?,
      consentSignedAt: signed is int
          ? DateTime.fromMillisecondsSinceEpoch(signed * 1000)
          : null,
      consentCurrent: consent is Map && consent['current'] == true,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'hasYandex': hasYandex,
    'createdAt': createdAt?.toIso8601String(),
    'cloudEnabled': cloudEnabled,
    'cloudOffered': cloudOffered,
    'consentVersion': consentVersion,
    'consentSignedAt': consentSignedAt?.toIso8601String(),
    'consentCurrent': consentCurrent,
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
    cloudOffered: json['cloudOffered'] as bool? ?? false,
    consentVersion: json['consentVersion'] as String?,
    consentSignedAt: json['consentSignedAt'] == null
        ? null
        : DateTime.parse(json['consentSignedAt'] as String),
    consentCurrent: json['consentCurrent'] as bool? ?? false,
  );

  @override
  bool operator ==(Object other) =>
      other is CloudAccount &&
      other.id == id &&
      other.leafletSearch == leafletSearch &&
      other.name == name &&
      other.email == email &&
      other.hasYandex == hasYandex &&
      other.createdAt == createdAt &&
      other.cloudEnabled == cloudEnabled &&
      other.cloudOffered == cloudOffered &&
      other.consentVersion == consentVersion &&
      other.consentSignedAt == consentSignedAt &&
      other.consentCurrent == consentCurrent;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    email,
    hasYandex,
    createdAt,
    leafletSearch,
    cloudEnabled,
    cloudOffered,
    consentVersion,
    consentSignedAt,
    consentCurrent,
  );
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

  /// Sign the health-data consent: entering the code is the person's
  /// simple electronic signature (`web/legal/terms.html`, section 4).
  consent,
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
