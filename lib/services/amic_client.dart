import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/link_sanitizer.dart';
import '../models/account.dart';
import '../models/amic_models.dart';

class AmicApiException implements Exception {
  AmicApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => 'AmicApiException($statusCode): $message';
}

class AmicAuthResult {
  const AmicAuthResult({
    required this.account,
    required this.me,
  });

  final Account account;
  final AmicMeResponse me;
}

/// Full client for Amic (`amic.oeditus.com`, OpenAPI 0.1.0).
///
/// Supports both:
/// - Authenticated local Amic accounts (`amic_session` cookie + `X-CSRF-Token`)
///   for profile, notes, follows, approved curation, history, bookmarks & sync.
/// - Public Fediverse discovery endpoints (`/v1/suggestions`, `/v1/bridges`,
///   `/v1/reciprocal`, `/v1/graph/{ap_id}`, `/v1/why-not`, `/v1/search`,
///   `/v1/crawl`, `/v1/summary`) usable by Mastodon accounts as well.
class AmicClient {
  AmicClient({
    this.instanceUrl = 'https://amic.oeditus.com',
    this.sessionCookie,
    this.csrfToken,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final String instanceUrl;
  String? sessionCookie;
  String? csrfToken;
  final http.Client _http;

  bool get isAuthenticated =>
      sessionCookie != null && sessionCookie!.isNotEmpty;

  Map<String, String> _headers({
    bool jsonContent = false,
    bool includeCsrf = false,
  }) =>
      {
        'Accept': 'application/json, application/activity+json',
        if (jsonContent) 'Content-Type': 'application/json',
        if (sessionCookie != null && sessionCookie!.isNotEmpty)
          'Cookie': sessionCookie!,
        if (includeCsrf && csrfToken != null && csrfToken!.isNotEmpty)
          'X-CSRF-Token': csrfToken!,
      };

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = Uri.parse(instanceUrl);
    return base.replace(
      path: '${base.path}$path',
      queryParameters: query?.isEmpty == true ? null : query,
    );
  }

  void _captureCookies(http.Response response) {
    final setCookie = response.headers['set-cookie'];
    if (setCookie == null || setCookie.isEmpty) return;
    final match = RegExp(r'amic_session=[^;,\s]+').firstMatch(setCookie);
    if (match != null) {
      sessionCookie = match.group(0);
    }
  }

  dynamic _decodeResponse(http.Response response) {
    _captureCookies(response);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) return const <String, dynamic>{};
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic> && decoded['csrf_token'] is String) {
        csrfToken = decoded['csrf_token'] as String;
      }
      return decoded;
    }
    var msg = response.reasonPhrase ?? 'HTTP ${response.statusCode}';
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        msg = (decoded['error'] ?? decoded['message'] ?? msg).toString();
      }
    } catch (_) {}
    throw AmicApiException(response.statusCode, msg);
  }

  // ---------------------------------------------------------------------------
  // Authentication & Session
  // ---------------------------------------------------------------------------

  Future<AmicAuthResult> login({
    required String username,
    required String password,
  }) async {
    final resp = await _http.post(
      _uri('/v1/auth/login'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({
        'username': username.trim(),
        'password': password,
      }),
    );
    _decodeResponse(resp);
    final me = await fetchMe();
    return AmicAuthResult(
      account: _accountFromMe(me),
      me: me,
    );
  }

  Future<AmicAuthResult> register({
    required String username,
    required String password,
    String? displayName,
    String? bio,
    String? inviteCode,
    String? registrationNote,
    bool discoverable = true,
  }) async {
    final resp = await _http.post(
      _uri('/v1/auth/register'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({
        'username': username.trim(),
        'password': password,
        'discoverable': discoverable,
        if (displayName != null && displayName.trim().isNotEmpty)
          'display_name': displayName.trim(),
        if (bio != null && bio.trim().isNotEmpty) 'bio': bio.trim(),
        if (inviteCode != null && inviteCode.trim().isNotEmpty)
          'invite_code': inviteCode.trim(),
        if (registrationNote != null && registrationNote.trim().isNotEmpty)
          'registration_note': registrationNote.trim(),
      }),
    );
    _decodeResponse(resp);
    final me = await fetchMe();
    return AmicAuthResult(
      account: _accountFromMe(me),
      me: me,
    );
  }

  Future<void> logout() async {
    final resp = await _http.post(
      _uri('/v1/auth/logout'),
      headers: _headers(includeCsrf: true),
    );
    _decodeResponse(resp);
    sessionCookie = null;
    csrfToken = null;
  }

  Future<AmicMeResponse> fetchMe() async {
    final resp = await _http.get(_uri('/v1/me'), headers: _headers());
    final data = _decodeResponse(resp) as Map<String, dynamic>;
    return AmicMeResponse.fromJson(data);
  }

  Future<AmicUser> updateProfile({
    String? displayName,
    String? bio,
    bool? discoverable,
  }) async {
    final resp = await _http.patch(
      _uri('/v1/me'),
      headers: _headers(jsonContent: true, includeCsrf: true),
      body: jsonEncode({
        'display_name': ?displayName,
        'bio': ?bio,
        'discoverable': ?discoverable,
      }),
    );
    final data = _decodeResponse(resp) as Map<String, dynamic>;
    return AmicUser.fromJson(
      (data['user'] as Map<String, dynamic>?) ?? data,
    );
  }

  Account _accountFromMe(AmicMeResponse me) {
    final user = me.user;
    final host = Uri.parse(instanceUrl).host;
    final username = user?.username ?? 'amic';
    return Account(
      id: 'amic:$username@$host',
      kind: ServerKind.amic,
      instanceUrl: instanceUrl,
      username: username,
      acct: user?.handle.isNotEmpty == true ? user!.handle : '@$username@$host',
      displayName: user?.displayName.isNotEmpty == true
          ? user!.displayName
          : username,
      actorId: user?.actorId ?? '$instanceUrl/users/$username',
      sessionCookie: sessionCookie,
      csrfToken: csrfToken,
      isReadOnly: false,
    );
  }

  // ---------------------------------------------------------------------------
  // Local Notes & ActivityPub Follow / Unfollow
  // ---------------------------------------------------------------------------

  Future<AmicNote> publishNote({
    required String content,
    required bool sanitizeLinks,
  }) async {
    final effective =
        sanitizeLinks ? LinkSanitizer.sanitizeText(content) : content;
    final resp = await _http.post(
      _uri('/v1/me/notes'),
      headers: _headers(jsonContent: true, includeCsrf: true),
      body: jsonEncode({'content': effective}),
    );
    final data = _decodeResponse(resp) as Map<String, dynamic>;
    final noteJson = (data['note'] as Map<String, dynamic>?) ?? data;
    return AmicNote.fromJson(noteJson);
  }

  Future<void> followActor(String actor) async {
    final resp = await _http.post(
      _uri('/v1/me/follow'),
      headers: _headers(jsonContent: true, includeCsrf: true),
      body: jsonEncode({'actor': actor.trim()}),
    );
    _decodeResponse(resp);
  }

  Future<void> unfollowActor(String actor) async {
    final req = http.Request('DELETE', _uri('/v1/me/follow'))
      ..headers.addAll(_headers(jsonContent: true, includeCsrf: true))
      ..body = jsonEncode({'actor': actor.trim()});
    final resp = await http.Response.fromStream(await _http.send(req));
    _decodeResponse(resp);
  }

  // ---------------------------------------------------------------------------
  // Discovery: Suggestions, Bridges, Reciprocal, Graph, Why-Not, Search, Crawl
  // ---------------------------------------------------------------------------

  Future<AmicSuggestionCollection> fetchSuggestions({
    required String personOfInterest,
    List<String> subjects = const [],
    List<String> languages = const [],
    int limit = 20,
    bool excludeBlocked = true,
  }) =>
      _postSuggestionEndpoint(
        '/v1/suggestions',
        personOfInterest: personOfInterest,
        subjects: subjects,
        languages: languages,
        limit: limit,
        excludeBlocked: excludeBlocked,
      );

  Future<AmicSuggestionCollection> fetchBridges({
    required String personOfInterest,
    List<String> subjects = const [],
    List<String> languages = const [],
    int limit = 20,
    bool excludeBlocked = true,
  }) =>
      _postSuggestionEndpoint(
        '/v1/bridges',
        personOfInterest: personOfInterest,
        subjects: subjects,
        languages: languages,
        limit: limit,
        excludeBlocked: excludeBlocked,
      );

  Future<AmicSuggestionCollection> fetchReciprocal({
    required String personOfInterest,
    List<String> subjects = const [],
    List<String> languages = const [],
    int limit = 20,
    bool excludeBlocked = true,
  }) =>
      _postSuggestionEndpoint(
        '/v1/reciprocal',
        personOfInterest: personOfInterest,
        subjects: subjects,
        languages: languages,
        limit: limit,
        excludeBlocked: excludeBlocked,
      );

  Future<AmicSuggestionCollection> _postSuggestionEndpoint(
    String path, {
    required String personOfInterest,
    required List<String> subjects,
    required List<String> languages,
    required int limit,
    required bool excludeBlocked,
  }) async {
    final resp = await _http.post(
      _uri(path),
      headers: _headers(jsonContent: true),
      body: jsonEncode({
        'type': 'amic:SuggestionRequest',
        'personOfInterest': personOfInterest.trim(),
        'limit': limit.clamp(1, 100),
        'excludeBlocked': excludeBlocked,
        if (subjects.isNotEmpty) 'subjects': subjects,
        if (languages.isNotEmpty) 'languages': languages,
      }),
    );
    return AmicSuggestionCollection.fromJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  Future<AmicGraphResponse> fetchGraph(String apIdOrHandle) async {
    final encoded = Uri.encodeComponent(apIdOrHandle.trim());
    final resp = await _http.get(
      _uri('/v1/graph/$encoded'),
      headers: _headers(),
    );
    return AmicGraphResponse.fromJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  Future<AmicWhyNot> fetchWhyNot({
    required String personOfInterest,
    required String candidateActor,
  }) async {
    final encodedPoi = Uri.encodeComponent(personOfInterest.trim());
    final encodedCandidate = Uri.encodeComponent(candidateActor.trim());
    final resp = await _http.get(
      _uri('/v1/why-not/$encodedPoi/$encodedCandidate'),
      headers: _headers(),
    );
    return AmicWhyNot.fromJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  Future<List<AmicSearchActor>> searchActors(String query, {int limit = 20}) async {
    final resp = await _http.get(
      _uri('/v1/search', {'q': query.trim(), 'limit': '$limit'}),
      headers: _headers(),
    );
    final data = _decodeResponse(resp) as Map<String, dynamic>;
    return (data['actors'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AmicSearchActor.fromJson)
        .toList();
  }

  Future<String> queueCrawl(String actorOrUrl) async {
    final resp = await _http.post(
      _uri('/v1/crawl'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({'actor': actorOrUrl.trim()}),
    );
    final data = _decodeResponse(resp) as Map<String, dynamic>;
    return data['message'] as String? ?? 'Crawl queued';
  }

  Future<AmicSummary> fetchSummary() async {
    final resp = await _http.get(_uri('/v1/summary'), headers: _headers());
    return AmicSummary.fromJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  // ---------------------------------------------------------------------------
  // Approved Suggestions Curation
  // ---------------------------------------------------------------------------

  Future<AmicApprovedDocument> fetchApproved() async {
    final resp = await _http.get(_uri('/v1/me/approved'), headers: _headers());
    return AmicApprovedDocument.fromJson(
      _decodeResponse(resp) as Map<String, dynamic>,
    );
  }

  Future<void> approveSuggestion(String actor) async {
    final resp = await _http.post(
      _uri('/v1/me/approved'),
      headers: _headers(jsonContent: true, includeCsrf: true),
      body: jsonEncode({'actor': actor.trim()}),
    );
    _decodeResponse(resp);
  }

  Future<void> removeApproved(String actor) async {
    final req = http.Request('DELETE', _uri('/v1/me/approved'))
      ..headers.addAll(_headers(jsonContent: true, includeCsrf: true))
      ..body = jsonEncode({'actor': actor.trim()});
    final resp = await http.Response.fromStream(await _http.send(req));
    _decodeResponse(resp);
  }

  Future<void> setApprovedNote({
    required String actor,
    required String? note,
  }) async {
    final resp = await _http.patch(
      _uri('/v1/me/approved/note'),
      headers: _headers(jsonContent: true, includeCsrf: true),
      body: jsonEncode({
        'actor': actor.trim(),
        'note': note?.trim().isEmpty == true ? null : note?.trim(),
      }),
    );
    _decodeResponse(resp);
  }

  Future<void> importApproved(AmicApprovedDocument document) async {
    final resp = await _http.post(
      _uri('/v1/me/approved/import'),
      headers: _headers(jsonContent: true, includeCsrf: true),
      body: jsonEncode(document.toJson()),
    );
    _decodeResponse(resp);
  }

  // ---------------------------------------------------------------------------
  // History, Bookmarks & Fediverse Sync
  // ---------------------------------------------------------------------------

  Future<List<AmicHistoryItem>> fetchHistory({
    String? kind,
    int limit = 50,
  }) async {
    final resp = await _http.get(
      _uri('/v1/me/history', {
        'limit': '$limit',
        if (kind != null && kind.isNotEmpty) 'kind': kind,
      }),
      headers: _headers(),
    );
    final data = _decodeResponse(resp);
    final items = data is List
        ? data
        : (data is Map ? (data['items'] ?? data['history'] ?? const []) : const []);
    return (items as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .map(AmicHistoryItem.fromJson)
        .toList();
  }

  Future<void> addBookmark(String actor) async {
    final resp = await _http.post(
      _uri('/v1/me/bookmarks'),
      headers: _headers(jsonContent: true, includeCsrf: true),
      body: jsonEncode({'actor': actor.trim()}),
    );
    _decodeResponse(resp);
  }

  Future<void> deleteHistoryItem(int id) async {
    final resp = await _http.delete(
      _uri('/v1/me/history/$id'),
      headers: _headers(includeCsrf: true),
    );
    _decodeResponse(resp);
  }

  Future<void> clearHistory({String? kind}) async {
    final resp = await _http.delete(
      _uri('/v1/me/history', {
        if (kind != null && kind.isNotEmpty) 'kind': kind,
      }),
      headers: _headers(includeCsrf: true),
    );
    _decodeResponse(resp);
  }

  Future<void> triggerSync() async {
    final resp = await _http.post(
      _uri('/v1/me/sync'),
      headers: _headers(includeCsrf: true),
    );
    _decodeResponse(resp);
  }

  Future<void> disableSync() async {
    final resp = await _http.delete(
      _uri('/v1/me/sync'),
      headers: _headers(includeCsrf: true),
    );
    _decodeResponse(resp);
  }

  void close() => _http.close();
}
