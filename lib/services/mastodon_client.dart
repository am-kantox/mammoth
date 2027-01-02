import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../core/e2ee_service.dart';
import '../core/exif_stripper.dart';
import '../core/link_sanitizer.dart';
import '../models/account.dart';
import '../models/notification_item.dart';
import '../models/server_tools.dart';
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
    this.scopes = MastodonClient.defaultScopes,
  });

  final String clientId;
  final String clientSecret;
  final String redirectUri;
  final String scopes;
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
    this.requestTimeout = defaultRequestTimeout,
  }) : _http = httpClient ?? http.Client();

  final String instanceUrl;
  final String? accessToken;
  final http.Client _http;
  final Duration requestTimeout;

  static const Duration defaultRequestTimeout = Duration(seconds: 15);
  static const String oobRedirectUri = 'urn:ietf:wg:oauth:2.0:oob';
  static const String defaultScopes = 'read write follow push';
  static const String pixelfedScopes = 'read write follow';
  static const int defaultMaxStatusCharacters = 500;

  static final Map<String, int> _maxCharsCache = <String, int>{};

  /// Returns a previously fetched character limit for [instanceUrl], if cached.
  static int? cachedMaxStatusCharacters(String instanceUrl) =>
      _maxCharsCache[instanceUrl];

  /// Clears the in-memory per-instance character-limit cache (useful in tests).
  static void clearMaxStatusCharactersCache() => _maxCharsCache.clear();

  /// Parses the server's status character limit from an `/api/v2/instance` or
  /// `/api/v1/instance` JSON payload (`configuration.statuses.max_characters`
  /// or `max_toot_chars`). Returns `null` if unavailable or non-positive.
  static int? parseMaxStatusCharacters(Map<String, dynamic> data) {
    final config = data['configuration'];
    if (config is Map<String, dynamic>) {
      final statuses = config['statuses'];
      if (statuses is Map<String, dynamic>) {
        final maxChars = (statuses['max_characters'] as num?)?.toInt();
        if (maxChars != null && maxChars > 0) return maxChars;
      }
    }
    final legacy = (data['max_toot_chars'] as num?)?.toInt();
    if (legacy != null && legacy > 0) return legacy;
    return null;
  }

  /// Queries the server's allowed status character limit from
  /// `/api/v2/instance`, falling back to `/api/v1/instance`.
  ///
  /// Caches positive results per [instanceUrl]. Returns `null` on error or if
  /// the server does not advertise a limit.
  Future<int?> fetchMaxStatusCharacters({bool bypassCache = false}) async {
    if (!bypassCache) {
      final cached = _maxCharsCache[instanceUrl];
      if (cached != null) return cached;
    }
    for (final path in const ['/api/v2/instance', '/api/v1/instance']) {
      try {
        final resp = await _http
            .get(_uri(path), headers: _headers())
            .timeout(const Duration(seconds: 6));
        if (resp.statusCode < 200 ||
            resp.statusCode >= 300 ||
            resp.body.isEmpty) {
          continue;
        }
        final data = jsonDecode(resp.body);
        if (data is Map<String, dynamic>) {
          final parsed = parseMaxStatusCharacters(data);
          if (parsed != null) {
            _maxCharsCache[instanceUrl] = parsed;
            return parsed;
          }
        }
      } catch (_) {
        // Try next endpoint or return null.
      }
    }
    return null;
  }

  /// Detects server software (e.g. `'pixelfed'`, `'gotosocial'`, `'akkoma'`,
  /// `'pleroma'`, `'mastodon'`) from `/api/v1/instance`. Returns `''` on error.
  Future<String> detectServerSoftware() async {
    try {
      final resp = await _http
          .get(_uri('/api/v1/instance'), headers: _headers())
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode < 200 ||
          resp.statusCode >= 300 ||
          resp.body.isEmpty) {
        return '';
      }
      final data = jsonDecode(resp.body);
      if (data is! Map<String, dynamic>) return '';
      final version = (data['version'] as String? ?? '').toLowerCase();
      if (version.contains('pixelfed')) return 'pixelfed';
      if (version.contains('gotosocial')) return 'gotosocial';
      if (version.contains('akkoma')) return 'akkoma';
      if (version.contains('pleroma')) return 'pleroma';
      if (version.isNotEmpty) return 'mastodon';
    } catch (_) {
      // Optional best-effort detection.
    }
    return '';
  }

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
  ///
  /// Falls back to `'read write follow'` if the instance rejects `push`
  /// (common on Pixelfed and some Mastodon-compatible servers).
  Future<MastodonOAuthApp> registerApp({
    String redirectUri = oobRedirectUri,
    String? scopes,
  }) async {
    final requestedScopes = scopes ?? defaultScopes;
    var resp = await _http.post(
      _uri('/api/v1/apps'),
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: jsonEncode({
        'client_name': 'Mammoth',
        'redirect_uris': redirectUri,
        'scopes': requestedScopes,
        'website': 'https://amic.oeditus.com',
      }),
    );
    var effectiveScopes = requestedScopes;
    if ((resp.statusCode == 400 || resp.statusCode == 422) &&
        requestedScopes != pixelfedScopes) {
      effectiveScopes = pixelfedScopes;
      resp = await _http.post(
        _uri('/api/v1/apps'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({
          'client_name': 'Mammoth',
          'redirect_uris': redirectUri,
          'scopes': effectiveScopes,
          'website': 'https://amic.oeditus.com',
        }),
      );
    }
    final data = _decodeResponse(resp) as Map<String, dynamic>;
    return MastodonOAuthApp(
      clientId: data['client_id'] as String,
      clientSecret: data['client_secret'] as String,
      redirectUri: redirectUri,
      scopes: effectiveScopes,
    );
  }

  /// Step 2 of OAuth2: build the browser authorization URL.
  Uri buildAuthorizeUri(MastodonOAuthApp app) {
    return _uri('/oauth/authorize', {
      'client_id': app.clientId,
      'scope': app.scopes,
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
        'scope': app.scopes,
      }),
    );
    final data = _decodeResponse(resp) as Map<String, dynamic>;
    return data['access_token'] as String;
  }

  /// Verifies the access token and returns a populated [Account].
  Future<Account> verifyCredentials({
    String? clientId,
    String? clientSecret,
    String software = '',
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
      software: software,
      emojis: parseCustomEmojis(data['emojis']),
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

    final resp = await _http
        .get(_uri(path, query), headers: _headers())
        .timeout(requestTimeout);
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
    final resp = await _http
        .get(_uri('/api/v1/statuses/$statusId'), headers: _headers())
        .timeout(requestTimeout);
    return Status.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  Future<StatusContext> fetchStatusContext(String statusId) async {
    final resp = await _http
        .get(_uri('/api/v1/statuses/$statusId/context'), headers: _headers())
        .timeout(requestTimeout);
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
  ///
  /// Uses `/api/v2/media` first and falls back to `/api/v1/media` on 404/405
  /// for Pixelfed and older Mastodon-compatible instances.
  Future<MediaAttachment> uploadMedia({
    required Uint8List bytes,
    required String filename,
    String? description,
    required bool stripExif,
  }) async {
    final payload = stripExif ? ExifStripper.strip(bytes) : bytes;

    Future<http.Response> sendTo(String path) async {
      final request = http.MultipartRequest('POST', _uri(path));
      request.headers.addAll(_headers());
      request.files.add(
        http.MultipartFile.fromBytes('file', payload, filename: filename),
      );
      if (description != null && description.trim().isNotEmpty) {
        request.fields['description'] = description.trim();
      }
      final streamed = await _http.send(request);
      return http.Response.fromStream(streamed);
    }

    var response = await sendTo('/api/v2/media');
    if (response.statusCode == 404 || response.statusCode == 405) {
      response = await sendTo('/api/v1/media');
    }
    final data = _decodeResponse(response) as Map<String, dynamic>;
    return MediaAttachment.fromMastodonJson(data);
  }

  /// Publishes a status or reply, sanitizing outgoing links when [sanitizeLinks] is true.
  /// When [quotedStatusId] is provided, attaches it as a Mastodon 4.5+ quote post.
  /// When [scheduledAt] is provided, schedules the status on the server.
  Future<Status> postStatus({
    required String text,
    required bool sanitizeLinks,
    String? inReplyToId,
    String? quotedStatusId,
    String? spoilerText,
    String visibility = 'public',
    List<String> mediaIds = const [],
    DateTime? scheduledAt,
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
        if (quotedStatusId != null && quotedStatusId.isNotEmpty)
          'quoted_status_id': quotedStatusId,
        if (spoilerText != null && spoilerText.trim().isNotEmpty)
          'spoiler_text': spoilerText.trim(),
        if (mediaIds.isNotEmpty) 'media_ids': mediaIds,
        if (scheduledAt != null)
          'scheduled_at': scheduledAt.toUtc().toIso8601String(),
      }),
    );
    return Status.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// Fetches the raw editable source text and content warning of a status
  /// (`GET /api/v1/statuses/:id/source`).
  Future<StatusSource> fetchStatusSource(String statusId) async {
    final resp = await _http.get(
      _uri('/api/v1/statuses/$statusId/source'),
      headers: _headers(),
    );
    return StatusSource.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// Edits an existing Mastodon status (`PUT /api/v1/statuses/:id`),
  /// sanitizing outgoing links when [sanitizeLinks] is true.
  Future<Status> editStatus({
    required String statusId,
    required String text,
    required bool sanitizeLinks,
    String? spoilerText,
    List<String> mediaIds = const [],
    List<Map<String, String>> mediaAttributes = const [],
  }) async {
    final effectiveText = sanitizeLinks
        ? LinkSanitizer.sanitizeText(text)
        : text;
    final payload = <String, dynamic>{
      'status': effectiveText,
      'spoiler_text': spoilerText?.trim() ?? '',
      'media_ids': mediaIds,
      if (mediaAttributes.isNotEmpty) 'media_attributes': mediaAttributes,
    };
    final resp = await _http.put(
      _uri('/api/v1/statuses/$statusId'),
      headers: _headers(jsonContent: true),
      body: jsonEncode(payload),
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
  ///
  /// Retries with `application/x-www-form-urlencoded` (and once without `lang`)
  /// if the server rejects the JSON body with 400/406/415/422.
  Future<
    ({String contentHtml, String? detectedSourceLanguage, String provider})
  >
  translateStatus(String statusId, {required String targetLang}) async {
    final uri = _uri('/api/v1/statuses/$statusId/translate');
    final lang = targetLang.trim().toLowerCase();

    var resp = await _http.post(
      uri,
      headers: _headers(jsonContent: true),
      body: jsonEncode({'lang': lang}),
    );

    if (resp.statusCode == 400 ||
        resp.statusCode == 406 ||
        resp.statusCode == 415 ||
        resp.statusCode == 422) {
      resp = await _http.post(uri, headers: _headers(), body: {'lang': lang});
    }

    if (resp.statusCode == 400 || resp.statusCode == 422) {
      resp = await _http.post(uri, headers: _headers());
    }

    final data = _decodeResponse(resp) as Map<String, dynamic>;
    final rawContent = (data['content'] as String? ?? '').trim();
    final rawSpoiler = (data['spoiler_text'] as String? ?? '').trim();
    final combinedHtml = rawSpoiler.isNotEmpty && rawContent.isNotEmpty
        ? '<p><strong>$rawSpoiler</strong></p>$rawContent'
        : (rawContent.isNotEmpty ? rawContent : rawSpoiler);
    if (combinedHtml.isEmpty) {
      throw MastodonApiException(
        resp.statusCode,
        'Server returned an empty translation',
      );
    }
    final rawProvider = (data['provider'] as String? ?? '').trim();
    return (
      contentHtml: combinedHtml,
      detectedSourceLanguage: data['detected_source_language'] as String?,
      provider: rawProvider.isNotEmpty
          ? rawProvider
          : Uri.parse(instanceUrl).host,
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
    final resp = await _http
        .get(_uri('/api/v1/notifications', query), headers: _headers())
        .timeout(requestTimeout);
    final data = _decodeResponse(resp) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(ActivityNotification.fromMastodonJson)
        .toList();
  }

  /// Fetches the server-side last-read notification marker (`GET /api/v1/markers`).
  Future<String?> fetchNotificationLastReadId() async {
    final resp = await _http
        .get(
          _uri('/api/v1/markers', {'timeline[]': 'notifications'}),
          headers: _headers(),
        )
        .timeout(requestTimeout);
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

  // ---------------------------------------------------------------------------
  // Server-side Filters v2 (`/api/v2/filters`)
  // ---------------------------------------------------------------------------

  Future<List<ServerFilter>> fetchFilters() async {
    final resp = await _http.get(_uri('/api/v2/filters'), headers: _headers());
    final data = _decodeResponse(resp) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(ServerFilter.fromMastodonJson)
        .toList();
  }

  Future<ServerFilter> createFilter({
    required String title,
    required List<String> context,
    String filterAction = 'warn',
    int? expiresInSeconds,
    List<FilterKeyword> keywords = const [],
  }) async {
    final resp = await _http.post(
      _uri('/api/v2/filters'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({
        'title': title.trim(),
        'context': context,
        'filter_action': filterAction,
        'expires_in': ?expiresInSeconds,
        if (keywords.isNotEmpty)
          'keywords_attributes': [
            for (final kw in keywords)
              {'keyword': kw.keyword.trim(), 'whole_word': kw.wholeWord},
          ],
      }),
    );
    return ServerFilter.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  Future<ServerFilter> updateFilter(
    String filterId, {
    required String title,
    required List<String> context,
    String filterAction = 'warn',
    int? expiresInSeconds,
    List<({String? id, String keyword, bool wholeWord, bool destroy})>?
    keywordsAttributes,
  }) async {
    final resp = await _http.put(
      _uri('/api/v2/filters/$filterId'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({
        'title': title.trim(),
        'context': context,
        'filter_action': filterAction,
        'expires_in': ?expiresInSeconds,
        if (keywordsAttributes != null)
          'keywords_attributes': [
            for (final kw in keywordsAttributes)
              {
                if (kw.id != null && kw.id!.isNotEmpty) 'id': kw.id,
                'keyword': kw.keyword.trim(),
                'whole_word': kw.wholeWord,
                if (kw.destroy) '_destroy': true,
              },
          ],
      }),
    );
    return ServerFilter.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  Future<void> deleteFilter(String filterId) async {
    final resp = await _http.delete(
      _uri('/api/v2/filters/$filterId'),
      headers: _headers(),
    );
    _decodeResponse(resp);
  }

  // ---------------------------------------------------------------------------
  // Moderation: Mutes, Blocks & Domain Blocks
  // ---------------------------------------------------------------------------

  Future<AccountRelationship> muteAccount(
    String accountId, {
    bool notifications = true,
    int duration = 0,
  }) async {
    final resp = await _http.post(
      _uri('/api/v1/accounts/$accountId/mute'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({'notifications': notifications, 'duration': duration}),
    );
    return AccountRelationship.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// `POST /api/v1/accounts/:id/unmute`.
  Future<AccountRelationship> unmuteAccount(String accountId) async {
    final resp = await _http.post(
      _uri('/api/v1/accounts/$accountId/unmute'),
      headers: _headers(),
    );
    return AccountRelationship.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// `POST /api/v1/accounts/:id/block`.
  Future<AccountRelationship> blockAccount(String accountId) async {
    final resp = await _http.post(
      _uri('/api/v1/accounts/$accountId/block'),
      headers: _headers(),
    );
    return AccountRelationship.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// `POST /api/v1/accounts/:id/unblock`.
  Future<AccountRelationship> unblockAccount(String accountId) async {
    final resp = await _http.post(
      _uri('/api/v1/accounts/$accountId/unblock'),
      headers: _headers(),
    );
    return AccountRelationship.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// `GET /api/v1/mutes` — accounts the user has muted.
  Future<List<StatusAccount>> fetchMutes({int limit = 40}) async {
    final resp = await _http.get(
      _uri('/api/v1/mutes', {'limit': '$limit'}),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(StatusAccount.fromMastodonJson)
        .toList();
  }

  /// `GET /api/v1/blocks` — accounts the user has blocked.
  Future<List<StatusAccount>> fetchBlocks({int limit = 40}) async {
    final resp = await _http.get(
      _uri('/api/v1/blocks', {'limit': '$limit'}),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(StatusAccount.fromMastodonJson)
        .toList();
  }

  /// `GET /api/v1/domain_blocks` — blocked domains.
  Future<List<String>> fetchDomainBlocks({int limit = 40}) async {
    final resp = await _http.get(
      _uri('/api/v1/domain_blocks', {'limit': '$limit'}),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as List<dynamic>;
    return data.map((e) => e.toString()).where((s) => s.isNotEmpty).toList();
  }

  /// `POST /api/v1/domain_blocks`.
  Future<void> blockDomain(String domain) async {
    final resp = await _http.post(
      _uri('/api/v1/domain_blocks'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({'domain': domain.trim().toLowerCase()}),
    );
    _decodeResponse(resp);
  }

  /// `DELETE /api/v1/domain_blocks` — the domain travels in the request body,
  /// so this needs a raw [http.Request] rather than `_http.delete`.
  Future<void> unblockDomain(String domain) async {
    final req = http.Request('DELETE', _uri('/api/v1/domain_blocks'))
      ..headers.addAll(_headers(jsonContent: true))
      ..body = jsonEncode({'domain': domain.trim().toLowerCase()});
    final resp = await http.Response.fromStream(await _http.send(req));
    _decodeResponse(resp);
  }

  // ---------------------------------------------------------------------------
  // Lists (`/api/v1/lists` & `/api/v1/timelines/list/:id`)
  // ---------------------------------------------------------------------------

  /// `GET /api/v1/lists` — custom lists for the authenticated account.
  Future<List<UserList>> fetchLists() async {
    final resp = await _http
        .get(_uri('/api/v1/lists'), headers: _headers())
        .timeout(requestTimeout);
    final data = _decodeResponse(resp) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(UserList.fromMastodonJson)
        .toList();
  }

  /// `POST /api/v1/lists` — creates a list. [repliesPolicy] is one of
  /// `list`, `followed`, or `none`.
  Future<UserList> createList({
    required String title,
    String repliesPolicy = 'list',
    bool exclusive = false,
  }) async {
    final resp = await _http.post(
      _uri('/api/v1/lists'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({
        'title': title.trim(),
        'replies_policy': repliesPolicy,
        'exclusive': exclusive,
      }),
    );
    return UserList.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// `PUT /api/v1/lists/:id` — renames a list and/or changes its policies.
  Future<UserList> updateList(
    String listId, {
    required String title,
    String? repliesPolicy,
    bool? exclusive,
  }) async {
    final resp = await _http.put(
      _uri('/api/v1/lists/$listId'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({
        'title': title.trim(),
        'replies_policy': ?repliesPolicy,
        'exclusive': ?exclusive,
      }),
    );
    return UserList.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// `DELETE /api/v1/lists/:id`.
  Future<void> deleteList(String listId) async {
    final resp = await _http.delete(
      _uri('/api/v1/lists/$listId'),
      headers: _headers(),
    );
    _decodeResponse(resp);
  }

  /// `GET /api/v1/lists/:id/accounts` — members of a list.
  Future<List<StatusAccount>> fetchListAccounts(
    String listId, {
    int limit = 40,
  }) async {
    final resp = await _http.get(
      _uri('/api/v1/lists/$listId/accounts', {'limit': '$limit'}),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(StatusAccount.fromMastodonJson)
        .toList();
  }

  /// `POST /api/v1/lists/:id/accounts` — adds accounts to a list.
  Future<void> addAccountsToList(String listId, List<String> accountIds) async {
    final resp = await _http.post(
      _uri('/api/v1/lists/$listId/accounts'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({'account_ids': accountIds}),
    );
    _decodeResponse(resp);
  }

  /// `DELETE /api/v1/lists/:id/accounts` — removes accounts from a list.
  Future<void> removeAccountsFromList(
    String listId,
    List<String> accountIds,
  ) async {
    final req = http.Request('DELETE', _uri('/api/v1/lists/$listId/accounts'))
      ..headers.addAll(_headers(jsonContent: true))
      ..body = jsonEncode({'account_ids': accountIds});
    final resp = await http.Response.fromStream(await _http.send(req));
    _decodeResponse(resp);
  }

  /// `GET /api/v1/timelines/list/:id` — a list's timeline, paginated by
  /// `max_id` (taken from the `Link: rel="next"` header when present).
  Future<TimelinePage> fetchListTimelinePage(
    String listId, {
    int limit = 30,
    String? maxId,
  }) async {
    final query = <String, String>{'limit': '$limit', 'max_id': ?maxId};
    final resp = await _http
        .get(_uri('/api/v1/timelines/list/$listId', query), headers: _headers())
        .timeout(requestTimeout);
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

  // ---------------------------------------------------------------------------
  // Followed Hashtags (`/api/v1/followed_tags` & `/api/v1/timelines/tag/:tag`)
  // ---------------------------------------------------------------------------

  /// `GET /api/v1/followed_tags` — hashtags the account follows.
  Future<List<FollowedTag>> fetchFollowedTags({int limit = 100}) async {
    final resp = await _http.get(
      _uri('/api/v1/followed_tags', {'limit': '$limit'}),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(FollowedTag.fromMastodonJson)
        .toList();
  }

  /// `POST /api/v1/tags/:tag/follow` — accepts `#tag` or `tag`.
  Future<FollowedTag> followTag(String tag) async {
    final clean = tag.trim().replaceFirst(RegExp(r'^#'), '');
    final resp = await _http.post(
      _uri('/api/v1/tags/${Uri.encodeComponent(clean)}/follow'),
      headers: _headers(),
    );
    return FollowedTag.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// `POST /api/v1/tags/:tag/unfollow`.
  Future<FollowedTag> unfollowTag(String tag) async {
    final clean = tag.trim().replaceFirst(RegExp(r'^#'), '');
    final resp = await _http.post(
      _uri('/api/v1/tags/${Uri.encodeComponent(clean)}/unfollow'),
      headers: _headers(),
    );
    return FollowedTag.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// `GET /api/v1/timelines/tag/:tag` — a hashtag's timeline.
  Future<TimelinePage> fetchTagTimelinePage(
    String tag, {
    int limit = 30,
    String? maxId,
  }) async {
    final clean = tag.trim().replaceFirst(RegExp(r'^#'), '');
    final query = <String, String>{'limit': '$limit', 'max_id': ?maxId};
    final resp = await _http.get(
      _uri('/api/v1/timelines/tag/${Uri.encodeComponent(clean)}', query),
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

  // ---------------------------------------------------------------------------
  // Favourites (`/api/v1/favourites`)
  // ---------------------------------------------------------------------------

  /// `GET /api/v1/favourites` — posts the account has favourited.
  Future<List<Status>> fetchFavourites({int limit = 40}) async {
    final resp = await _http.get(
      _uri('/api/v1/favourites', {'limit': '$limit'}),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(Status.fromMastodonJson)
        .toList();
  }

  // ---------------------------------------------------------------------------
  // Follow Requests (`/api/v1/follow_requests`)
  // ---------------------------------------------------------------------------

  /// `GET /api/v1/follow_requests` — pending follow requests (locked accounts).
  Future<List<StatusAccount>> fetchFollowRequests({int limit = 40}) async {
    final resp = await _http.get(
      _uri('/api/v1/follow_requests', {'limit': '$limit'}),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(StatusAccount.fromMastodonJson)
        .toList();
  }

  /// `POST /api/v1/follow_requests/:id/authorize`.
  Future<AccountRelationship> authorizeFollowRequest(String accountId) async {
    final resp = await _http.post(
      _uri('/api/v1/follow_requests/$accountId/authorize'),
      headers: _headers(),
    );
    return AccountRelationship.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// `POST /api/v1/follow_requests/:id/reject`.
  Future<AccountRelationship> rejectFollowRequest(String accountId) async {
    final resp = await _http.post(
      _uri('/api/v1/follow_requests/$accountId/reject'),
      headers: _headers(),
    );
    return AccountRelationship.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  // ---------------------------------------------------------------------------
  // Scheduled Statuses (`/api/v1/scheduled_statuses`)
  // ---------------------------------------------------------------------------

  /// `GET /api/v1/scheduled_statuses` — queued posts awaiting publication.
  Future<List<ScheduledStatus>> fetchScheduledStatuses({int limit = 40}) async {
    final resp = await _http.get(
      _uri('/api/v1/scheduled_statuses', {'limit': '$limit'}),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(ScheduledStatus.fromMastodonJson)
        .toList();
  }

  /// `PUT /api/v1/scheduled_statuses/:id` — reschedules a queued post.
  Future<ScheduledStatus> updateScheduledStatus(
    String id, {
    required DateTime scheduledAt,
  }) async {
    final resp = await _http.put(
      _uri('/api/v1/scheduled_statuses/$id'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({'scheduled_at': scheduledAt.toUtc().toIso8601String()}),
    );
    return ScheduledStatus.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// `DELETE /api/v1/scheduled_statuses/:id` — cancels a queued post.
  Future<void> cancelScheduledStatus(String id) async {
    final resp = await _http.delete(
      _uri('/api/v1/scheduled_statuses/$id'),
      headers: _headers(),
    );
    _decodeResponse(resp);
  }

  // ---------------------------------------------------------------------------
  // Server Announcements (`/api/v1/announcements`)
  // ---------------------------------------------------------------------------

  /// `GET /api/v1/announcements` — server announcements.
  Future<List<ServerAnnouncement>> fetchAnnouncements() async {
    final resp = await _http.get(
      _uri('/api/v1/announcements'),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(ServerAnnouncement.fromMastodonJson)
        .toList();
  }

  /// `POST /api/v1/announcements/:id/dismiss`.
  Future<void> dismissAnnouncement(String id) async {
    final resp = await _http.post(
      _uri('/api/v1/announcements/$id/dismiss'),
      headers: _headers(),
    );
    _decodeResponse(resp);
  }

  // ---------------------------------------------------------------------------
  // Trending (`/api/v1/trends/*`)
  // ---------------------------------------------------------------------------

  /// `GET /api/v1/trends/tags`.
  Future<List<TrendingTag>> fetchTrendingTags({int limit = 20}) async {
    final resp = await _http.get(
      _uri('/api/v1/trends/tags', {'limit': '$limit'}),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(TrendingTag.fromMastodonJson)
        .toList();
  }

  /// `GET /api/v1/trends/statuses`.
  Future<List<Status>> fetchTrendingStatuses({int limit = 20}) async {
    final resp = await _http.get(
      _uri('/api/v1/trends/statuses', {'limit': '$limit'}),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(Status.fromMastodonJson)
        .toList();
  }

  /// `GET /api/v1/trends/links` — trending news links (Mastodon 3.5+).
  Future<List<TrendingLink>> fetchTrendingLinks({int limit = 20}) async {
    final resp = await _http.get(
      _uri('/api/v1/trends/links', {'limit': '$limit'}),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(TrendingLink.fromMastodonJson)
        .toList();
  }

  // ---------------------------------------------------------------------------
  // Direct Conversations (`/api/v1/conversations`) & E2EE Key Publishing
  // ---------------------------------------------------------------------------

  /// `GET /api/v1/conversations` — direct-message threads.
  Future<List<DirectConversation>> fetchConversations({int limit = 30}) async {
    final resp = await _http.get(
      _uri('/api/v1/conversations', {'limit': '$limit'}),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(DirectConversation.fromMastodonJson)
        .toList();
  }

  /// `POST /api/v1/conversations/:id/read` — clears a thread's unread badge.
  Future<DirectConversation> markConversationRead(String id) async {
    final resp = await _http.post(
      _uri('/api/v1/conversations/$id/read'),
      headers: _headers(),
    );
    return DirectConversation.fromMastodonJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  /// `DELETE /api/v1/conversations/:id` — deletes a DM thread.
  Future<void> deleteConversation(String id) async {
    final resp = await _http.delete(
      _uri('/api/v1/conversations/$id'),
      headers: _headers(),
    );
    _decodeResponse(resp);
  }

  /// Publishes [publicKey] (`mkey1:...`) into the authenticated account's
  /// Mastodon profile metadata fields (`PATCH /api/v1/accounts/update_credentials`),
  /// preserving existing fields.
  Future<void> publishE2eePublicKey(E2eePublicKey publicKey) async {
    final verifyResp = await _http.get(
      _uri('/api/v1/accounts/verify_credentials'),
      headers: _headers(),
    );
    final verifyData = _decodeResponse(verifyResp) as Map<String, dynamic>;
    final source = verifyData['source'] as Map<String, dynamic>? ?? const {};
    final rawFields = (source['fields'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();

    final fields = <Map<String, String>>[];
    var replaced = false;
    for (final f in rawFields) {
      final name = (f['name'] as String? ?? '').trim();
      final value = (f['value'] as String? ?? '').trim();
      if (name.toLowerCase() == kE2eeProfileFieldName.toLowerCase() ||
          name.toLowerCase() == 'e2ee key') {
        fields.add({
          'name': kE2eeProfileFieldName,
          'value': publicKey.encode(),
        });
        replaced = true;
      } else if (name.isNotEmpty || value.isNotEmpty) {
        fields.add({'name': name, 'value': value});
      }
    }
    if (!replaced) {
      if (fields.length >= 4) {
        fields[3] = {
          'name': kE2eeProfileFieldName,
          'value': publicKey.encode(),
        };
      } else {
        fields.add({
          'name': kE2eeProfileFieldName,
          'value': publicKey.encode(),
        });
      }
    }

    final resp = await _http.patch(
      _uri('/api/v1/accounts/update_credentials'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({'fields_attributes': fields}),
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
