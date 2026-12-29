import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../core/exif_stripper.dart';
import '../core/link_sanitizer.dart';
import '../models/account.dart';
import '../models/notification_item.dart';
import '../models/status.dart';

class MastodonApiException implements Exception {
  MastodonApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => 'MastodonApiException($statusCode): $message';
}

class MastodonOAuthApp {
  const MastodonOAuthApp({
    required this.clientId,
    required this.clientSecret,
    required this.redirectUri,
  });

  final String clientId;
  final String clientSecret;
  final String redirectUri;
}

enum TimelineKind { home, local, federated }

class MastodonSearchResult {
  const MastodonSearchResult({
    this.accounts = const [],
    this.statuses = const [],
    this.hashtags = const [],
  });

  final List<StatusAccount> accounts;
  final List<Status> statuses;
  final List<String> hashtags;

  bool get isEmpty => accounts.isEmpty && statuses.isEmpty && hashtags.isEmpty;
}

/// Mastodon-compatible ActivityPub client supporting mastodon.social,
/// mastodon.ml, infosec.exchange, and any other Mastodon API instance.
class MastodonClient {
  MastodonClient({
    required this.instanceUrl,
    this.accessToken,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final String instanceUrl;
  final String? accessToken;
  final http.Client _http;

  static const String oobRedirectUri = 'urn:ietf:wg:oauth:2.0:oob';
  static const String defaultScopes = 'read write follow push';

  Map<String, String> _headers({bool jsonContent = false}) => {
    'Accept': 'application/json',
    if (jsonContent) 'Content-Type': 'application/json',
    if (accessToken != null && accessToken!.isNotEmpty)
      'Authorization': 'Bearer $accessToken',
  };

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = Uri.parse(instanceUrl);
    return base.replace(
      path: '${base.path}$path',
      queryParameters: query?.isEmpty == true ? null : query,
    );
  }

  dynamic _decodeResponse(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) return const <String, dynamic>{};
      return jsonDecode(response.body);
    }
    var msg = response.reasonPhrase ?? 'HTTP ${response.statusCode}';
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['error'] != null) {
        msg = decoded['error'].toString();
      }
    } catch (_) {}
    throw MastodonApiException(response.statusCode, msg);
  }

  /// Step 1 of OAuth2: register Mammoth as an OAuth application on the instance.
  Future<MastodonOAuthApp> registerApp({
    String redirectUri = oobRedirectUri,
  }) async {
    final resp = await _http.post(
      _uri('/api/v1/apps'),
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: jsonEncode({
        'client_name': 'Mammoth',
        'redirect_uris': redirectUri,
        'scopes': defaultScopes,
        'website': 'https://amic.oeditus.com',
      }),
    );
    final data = _decodeResponse(resp) as Map<String, dynamic>;
    return MastodonOAuthApp(
      clientId: data['client_id'] as String,
      clientSecret: data['client_secret'] as String,
      redirectUri: redirectUri,
    );
  }

  /// Step 2 of OAuth2: build the browser authorization URL.
  Uri buildAuthorizeUri(MastodonOAuthApp app) {
    return _uri('/oauth/authorize', {
      'client_id': app.clientId,
      'scope': defaultScopes,
      'redirect_uri': app.redirectUri,
      'response_type': 'code',
    });
  }

  /// Step 3 of OAuth2: exchange authorization [code] for a Bearer access token.
  Future<String> exchangeAuthorizationCode({
    required MastodonOAuthApp app,
    required String code,
  }) async {
    final resp = await _http.post(
      _uri('/oauth/token'),
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: jsonEncode({
        'client_id': app.clientId,
        'client_secret': app.clientSecret,
        'redirect_uri': app.redirectUri,
        'grant_type': 'authorization_code',
        'code': code.trim(),
        'scope': defaultScopes,
      }),
    );
    final data = _decodeResponse(resp) as Map<String, dynamic>;
    return data['access_token'] as String;
  }

  /// Verifies the access token and returns a populated [Account].
  Future<Account> verifyCredentials({
    String? clientId,
    String? clientSecret,
  }) async {
    final resp = await _http.get(
      _uri('/api/v1/accounts/verify_credentials'),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as Map<String, dynamic>;
    final username = data['username'] as String? ?? '';
    final host = Uri.parse(instanceUrl).host;
    final acct = data['acct'] as String? ?? username;
    return Account(
      id: 'mastodon:$username@$host',
      kind: ServerKind.mastodon,
      instanceUrl: instanceUrl,
      username: username,
      acct: acct.contains('@') ? acct : '$username@$host',
      displayName: (data['display_name'] as String? ?? '').trim().isNotEmpty
          ? data['display_name'] as String
          : username,
      avatarUrl:
          data['avatar_static'] as String? ?? data['avatar'] as String? ?? '',
      actorId: data['url'] as String? ?? '$instanceUrl/users/$username',
      accessToken: accessToken,
      clientId: clientId,
      clientSecret: clientSecret,
      isReadOnly: false,
    );
  }

  Future<TimelinePage> fetchTimelinePage(
    TimelineKind kind, {
    int limit = 30,
    String? maxId,
  }) async {
    final query = <String, String>{'limit': '$limit', 'max_id': ?maxId};

    String path;
    switch (kind) {
      case TimelineKind.home:
        path = '/api/v1/timelines/home';
      case TimelineKind.local:
        path = '/api/v1/timelines/public';
        query['local'] = 'true';
      case TimelineKind.federated:
        path = '/api/v1/timelines/public';
    }

    final resp = await _http.get(_uri(path, query), headers: _headers());
    final data = _decodeResponse(resp) as List<dynamic>;
    final statuses = data
        .whereType<Map<String, dynamic>>()
        .map(Status.fromMastodonJson)
        .toList();
    final nextMaxId =
        parseNextMaxIdFromLinkHeader(resp.headers['link']) ??
        (statuses.isNotEmpty ? statuses.last.paginationId : null);
    return TimelinePage(statuses: statuses, nextMaxId: nextMaxId);
  }

  Future<List<Status>> fetchTimeline(
    TimelineKind kind, {
    int limit = 30,
    String? maxId,
  }) async {
    final page = await fetchTimelinePage(kind, limit: limit, maxId: maxId);
    return page.statuses;
  }

  Future<Status> fetchStatus(String statusId) async {
    final resp = await _http.get(
      _uri('/api/v1/statuses/$statusId'),
      headers: _headers(),
    );
    return Status.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  Future<StatusContext> fetchStatusContext(String statusId) async {
    final resp = await _http.get(
      _uri('/api/v1/statuses/$statusId/context'),
      headers: _headers(),
    );
    return StatusContext.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// Resolves a remote or local status URL via `/api/v2/search?resolve=true`.
  Future<Status?> resolveStatusUrl(String url) async {
    final resp = await _http.get(
      _uri('/api/v2/search', {
        'q': url.trim(),
        'type': 'statuses',
        'resolve': 'true',
        'limit': '1',
      }),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as Map<String, dynamic>;
    final statuses = data['statuses'] as List<dynamic>? ?? const [];
    if (statuses.isEmpty) return null;
    return Status.fromMastodonJson(statuses.first as Map<String, dynamic>);
  }

  /// Fetches bookmarked statuses for the authenticated account.
  Future<List<Status>> fetchBookmarks({int limit = 40}) async {
    final resp = await _http.get(
      _uri('/api/v1/bookmarks', {'limit': '$limit'}),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(Status.fromMastodonJson)
        .toList();
  }

  /// Searches posts, accounts, and hashtags via `/api/v2/search`.
  Future<MastodonSearchResult> search(
    String query, {
    String? type,
    bool resolve = true,
    int limit = 20,
  }) async {
    final params = <String, String>{
      'q': query.trim(),
      'limit': '$limit',
      if (resolve && accessToken != null && accessToken!.isNotEmpty)
        'resolve': 'true',
      if (type != null && type.isNotEmpty) 'type': type,
    };
    final resp = await _http.get(
      _uri('/api/v2/search', params),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as Map<String, dynamic>;
    final accounts = (data['accounts'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(StatusAccount.fromMastodonJson)
        .toList(growable: false);
    final statuses = (data['statuses'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(Status.fromMastodonJson)
        .toList(growable: false);
    final hashtags = (data['hashtags'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((h) => '${h['name'] ?? ''}')
        .where((name) => name.isNotEmpty)
        .toList(growable: false);
    return MastodonSearchResult(
      accounts: accounts,
      statuses: statuses,
      hashtags: hashtags,
    );
  }

  /// Uploads a media attachment, optionally stripping EXIF/XMP/IPTC metadata
  /// losslessly before transmission.
  Future<MediaAttachment> uploadMedia({
    required Uint8List bytes,
    required String filename,
    String? description,
    required bool stripExif,
  }) async {
    final payload = stripExif ? ExifStripper.strip(bytes) : bytes;
    final request = http.MultipartRequest('POST', _uri('/api/v2/media'));
    request.headers.addAll(_headers());
    request.files.add(
      http.MultipartFile.fromBytes('file', payload, filename: filename),
    );
    if (description != null && description.trim().isNotEmpty) {
      request.fields['description'] = description.trim();
    }

    final streamed = await _http.send(request);
    final response = await http.Response.fromStream(streamed);
    final data = _decodeResponse(response) as Map<String, dynamic>;
    return MediaAttachment.fromMastodonJson(data);
  }

  /// Publishes a status or reply, sanitizing outgoing links when [sanitizeLinks] is true.
  Future<Status> postStatus({
    required String text,
    required bool sanitizeLinks,
    String? inReplyToId,
    String? spoilerText,
    String visibility = 'public',
    List<String> mediaIds = const [],
  }) async {
    final effectiveText = sanitizeLinks
        ? LinkSanitizer.sanitizeText(text)
        : text;
    final resp = await _http.post(
      _uri('/api/v1/statuses'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({
        'status': effectiveText,
        'visibility': visibility,
        if (inReplyToId != null && inReplyToId.isNotEmpty)
          'in_reply_to_id': inReplyToId,
        if (spoilerText != null && spoilerText.trim().isNotEmpty)
          'spoiler_text': spoilerText.trim(),
        if (mediaIds.isNotEmpty) 'media_ids': mediaIds,
      }),
    );
    return Status.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  Future<Status> toggleFavourite(Status status) async {
    final action = status.favourited ? 'unfavourite' : 'favourite';
    final resp = await _http.post(
      _uri('/api/v1/statuses/${status.id}/$action'),
      headers: _headers(),
    );
    return Status.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  Future<Status> toggleReblog(Status status) async {
    final action = status.reblogged ? 'unreblog' : 'reblog';
    final resp = await _http.post(
      _uri('/api/v1/statuses/${status.id}/$action'),
      headers: _headers(),
    );
    return Status.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  Future<Status> toggleBookmark(Status status) async {
    final action = status.bookmarked ? 'unbookmark' : 'bookmark';
    final resp = await _http.post(
      _uri('/api/v1/statuses/${status.id}/$action'),
      headers: _headers(),
    );
    return Status.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// Fetches full profile details for an account by ID (`GET /api/v1/accounts/:id`).
  Future<AccountProfile> fetchAccount(String accountId) async {
    final resp = await _http.get(
      _uri('/api/v1/accounts/$accountId'),
      headers: _headers(),
    );
    return AccountProfile.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// Looks up an account by `acct` handle (`GET /api/v1/accounts/lookup`).
  Future<AccountProfile> lookupAccount(String acct) async {
    final cleaned = acct.trim().replaceFirst(RegExp(r'^@'), '');
    final resp = await _http.get(
      _uri('/api/v1/accounts/lookup', {'acct': cleaned}),
      headers: _headers(),
    );
    return AccountProfile.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// Fetches a page of statuses authored by [accountId] with pagination cursor.
  Future<TimelinePage> fetchAccountStatusesPage(
    String accountId, {
    int limit = 20,
    String? maxId,
    bool excludeReplies = false,
    bool onlyMedia = false,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      'max_id': ?maxId,
      if (excludeReplies) 'exclude_replies': 'true',
      if (onlyMedia) 'only_media': 'true',
    };
    final resp = await _http.get(
      _uri('/api/v1/accounts/$accountId/statuses', query),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as List<dynamic>;
    final statuses = data
        .whereType<Map<String, dynamic>>()
        .map(Status.fromMastodonJson)
        .toList();
    final nextMaxId =
        parseNextMaxIdFromLinkHeader(resp.headers['link']) ??
        (statuses.isNotEmpty ? statuses.last.paginationId : null);
    return TimelinePage(statuses: statuses, nextMaxId: nextMaxId);
  }

  /// Fetches statuses authored by [accountId] (`GET /api/v1/accounts/:id/statuses`).
  Future<List<Status>> fetchAccountStatuses(
    String accountId, {
    int limit = 20,
    String? maxId,
    bool excludeReplies = false,
    bool onlyMedia = false,
  }) async {
    final page = await fetchAccountStatusesPage(
      accountId,
      limit: limit,
      maxId: maxId,
      excludeReplies: excludeReplies,
      onlyMedia: onlyMedia,
    );
    return page.statuses;
  }

  /// Fetches the authenticated user's relationship with [accountId].
  Future<AccountRelationship?> fetchRelationship(String accountId) async {
    final resp = await _http.get(
      _uri('/api/v1/accounts/relationships', {'id[]': accountId}),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as List<dynamic>;
    if (data.isEmpty || data.first is! Map<String, dynamic>) return null;
    return AccountRelationship.fromMastodonJson(
      data.first as Map<String, dynamic>,
    );
  }

  /// Follows [accountId] (`POST /api/v1/accounts/:id/follow`).
  Future<AccountRelationship> followAccount(String accountId) async {
    final resp = await _http.post(
      _uri('/api/v1/accounts/$accountId/follow'),
      headers: _headers(),
    );
    return AccountRelationship.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// Unfollows [accountId] (`POST /api/v1/accounts/:id/unfollow`).
  Future<AccountRelationship> unfollowAccount(String accountId) async {
    final resp = await _http.post(
      _uri('/api/v1/accounts/$accountId/unfollow'),
      headers: _headers(),
    );
    return AccountRelationship.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// Sets or clears the private personal note for [accountId]
  /// (`POST /api/v1/accounts/:id/note`).
  Future<AccountRelationship> setAccountNote(
    String accountId,
    String comment,
  ) async {
    final resp = await _http.post(
      _uri('/api/v1/accounts/$accountId/note'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({'comment': comment}),
    );
    return AccountRelationship.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// Translates a status using the instance's `/api/v1/statuses/:id/translate`
  /// endpoint (Mastodon 4.0+).
  Future<
    ({String contentHtml, String? detectedSourceLanguage, String provider})
  >
  translateStatus(String statusId, {required String targetLang}) async {
    final resp = await _http.post(
      _uri('/api/v1/statuses/$statusId/translate'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({'lang': targetLang}),
    );
    final data = _decodeResponse(resp) as Map<String, dynamic>;
    return (
      contentHtml: data['content'] as String? ?? '',
      detectedSourceLanguage: data['detected_source_language'] as String?,
      provider: data['provider'] as String? ?? Uri.parse(instanceUrl).host,
    );
  }

  /// Fetches notifications for the authenticated account (`GET /api/v1/notifications`).
  Future<List<ActivityNotification>> fetchNotifications({
    int limit = 30,
    String? sinceId,
    String? maxId,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      'since_id': ?sinceId,
      'max_id': ?maxId,
    };
    final resp = await _http.get(
      _uri('/api/v1/notifications', query),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(ActivityNotification.fromMastodonJson)
        .toList();
  }

  /// Fetches the server-side last-read notification marker (`GET /api/v1/markers`).
  Future<String?> fetchNotificationLastReadId() async {
    final resp = await _http.get(
      _uri('/api/v1/markers', {'timeline[]': 'notifications'}),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as Map<String, dynamic>;
    final notif = data['notifications'] as Map<String, dynamic>?;
    final id = notif?['last_read_id']?.toString();
    return (id != null && id.isNotEmpty) ? id : null;
  }

  /// Updates the server-side last-read notification marker (`POST /api/v1/markers`).
  Future<void> markNotificationsRead(String lastReadId) async {
    final resp = await _http.post(
      _uri('/api/v1/markers'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({
        'notifications': {'last_read_id': lastReadId},
      }),
    );
    _decodeResponse(resp);
  }

  void close() => _http.close();
}

/// A paginated slice of statuses returned by Mastodon timeline endpoints.
class TimelinePage {
  const TimelinePage({required this.statuses, this.nextMaxId});

  final List<Status> statuses;
  final String? nextMaxId;
}

/// Extracts the `max_id` query parameter from a Mastodon HTTP `Link` header's
/// `rel="next"` entry (which points to older statuses).
String? parseNextMaxIdFromLinkHeader(String? linkHeader) {
  if (linkHeader == null || linkHeader.trim().isEmpty) return null;
  final match = RegExp(
    r'<([^>]+)>\s*;\s*[^,]*\brel="?next"?',
    caseSensitive: false,
  ).firstMatch(linkHeader);
  if (match == null) return null;
  final uri = Uri.tryParse(match.group(1)!);
  final maxId = uri?.queryParameters['max_id']?.trim();
  if (maxId == null || maxId.isEmpty) return null;
  return maxId;
}
