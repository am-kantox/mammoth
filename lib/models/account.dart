enum ServerKind {
  mastodon,
  amic,
}

class PresetInstance {
  const PresetInstance({
    required this.name,
    required this.host,
    required this.kind,
    required this.subtitle,
  });

  final String name;
  final String host;
  final ServerKind kind;
  final String subtitle;

  String get baseUrl => 'https://$host';
}

/// Built-in target instances requested for Mammoth.
const List<PresetInstance> kPresetInstances = [
  PresetInstance(
    name: 'Mastodon.social',
    host: 'mastodon.social',
    kind: ServerKind.mastodon,
    subtitle: 'Flagship Mastodon instance',
  ),
  PresetInstance(
    name: 'Mastodon.ml',
    host: 'mastodon.ml',
    kind: ServerKind.mastodon,
    subtitle: 'Mastodon.ml community instance',
  ),
  PresetInstance(
    name: 'Infosec.exchange',
    host: 'infosec.exchange',
    kind: ServerKind.mastodon,
    subtitle: 'Information security Fediverse instance',
  ),
  PresetInstance(
    name: 'Amic',
    host: 'amic.oeditus.com',
    kind: ServerKind.amic,
    subtitle: 'ActivityPub accounts & Fediverse discovery graph',
  ),
];

/// Represents a connected Mastodon or Amic account (multi-account support).
class Account {
  const Account({
    required this.id,
    required this.kind,
    required this.instanceUrl,
    required this.username,
    required this.acct,
    required this.displayName,
    this.avatarUrl = '',
    this.actorId = '',
    this.accessToken,
    this.sessionCookie,
    this.csrfToken,
    this.clientId,
    this.clientSecret,
    this.isReadOnly = false,
  });

  /// Unique local account identifier (e.g. `mastodon:alice@mastodon.social`).
  final String id;
  final ServerKind kind;

  /// Normalized base URL without trailing slash (e.g. `https://mastodon.social`).
  final String instanceUrl;
  final String username;
  final String acct;
  final String displayName;
  final String avatarUrl;

  /// ActivityPub actor URI (useful for Amic graph/suggestions queries).
  final String actorId;

  /// Mastodon OAuth2 Bearer token.
  final String? accessToken;

  /// Amic `amic_session=...` cookie value.
  final String? sessionCookie;

  /// Amic `X-CSRF-Token` header value for mutating `/v1/me/*` requests.
  final String? csrfToken;

  final String? clientId;
  final String? clientSecret;

  /// True for guest/browse-only Mastodon instances without OAuth token.
  final bool isReadOnly;

  String get host {
    final uri = Uri.tryParse(instanceUrl);
    return uri?.host.isNotEmpty == true ? uri!.host : instanceUrl;
  }

  String get fullHandle {
    if (acct.contains('@')) {
      return acct.startsWith('@') ? acct : '@$acct';
    }
    return '@$username@$host';
  }

  /// Best ActivityPub handle or URI to query Amic discovery with.
  String get amicIdentity =>
      actorId.isNotEmpty ? actorId : fullHandle;

  Account copyWith({
    String? displayName,
    String? avatarUrl,
    String? actorId,
    String? accessToken,
    String? sessionCookie,
    String? csrfToken,
    bool? isReadOnly,
  }) {
    return Account(
      id: id,
      kind: kind,
      instanceUrl: instanceUrl,
      username: username,
      acct: acct,
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      actorId: actorId ?? this.actorId,
      accessToken: accessToken ?? this.accessToken,
      sessionCookie: sessionCookie ?? this.sessionCookie,
      csrfToken: csrfToken ?? this.csrfToken,
      clientId: clientId,
      clientSecret: clientSecret,
      isReadOnly: isReadOnly ?? this.isReadOnly,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'instanceUrl': instanceUrl,
        'username': username,
        'acct': acct,
        'displayName': displayName,
        'avatarUrl': avatarUrl,
        'actorId': actorId,
        'accessToken': accessToken,
        'sessionCookie': sessionCookie,
        'csrfToken': csrfToken,
        'clientId': clientId,
        'clientSecret': clientSecret,
        'isReadOnly': isReadOnly,
      };

  factory Account.fromJson(Map<String, dynamic> json) {
    return Account(
      id: json['id'] as String,
      kind: ServerKind.values.firstWhere(
        (k) => k.name == json['kind'],
        orElse: () => ServerKind.mastodon,
      ),
      instanceUrl: json['instanceUrl'] as String,
      username: json['username'] as String? ?? '',
      acct: json['acct'] as String? ?? '',
      displayName: json['displayName'] as String? ?? '',
      avatarUrl: json['avatarUrl'] as String? ?? '',
      actorId: json['actorId'] as String? ?? '',
      accessToken: json['accessToken'] as String?,
      sessionCookie: json['sessionCookie'] as String?,
      csrfToken: json['csrfToken'] as String?,
      clientId: json['clientId'] as String?,
      clientSecret: json['clientSecret'] as String?,
      isReadOnly: json['isReadOnly'] as bool? ?? false,
    );
  }
}

/// Normalizes user-entered instance hosts (e.g. `mastodon.ml` -> `https://mastodon.ml`).
String normalizeInstanceUrl(String input) {
  var trimmed = input.trim();
  if (trimmed.isEmpty) return '';
  if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
    trimmed = 'https://$trimmed';
  }
  while (trimmed.endsWith('/')) {
    trimmed = trimmed.substring(0, trimmed.length - 1);
  }
  return trimmed;
}
