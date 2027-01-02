import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/link_sanitizer.dart';
import '../core/media_type_resolver.dart';
import '../models/account.dart';
import '../models/status.dart';
import 'mastodon_client.dart';

class LemmyApiException implements Exception {
  LemmyApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => 'LemmyApiException($statusCode): $message';
}

/// A Lemmy community (e.g. `!fediverse@lemmy.world`).
class LemmyCommunity {
  const LemmyCommunity({
    required this.id,
    required this.name,
    required this.title,
    required this.actorId,
    this.iconUrl = '',
    this.description = '',
    this.subscribed = false,
  });

  final int id;
  final String name;
  final String title;
  final String actorId;
  final String iconUrl;
  final String description;
  final bool subscribed;

  String get host => Uri.tryParse(actorId)?.host ?? '';

  String get fullHandle => host.isNotEmpty ? '!$name@$host' : '!$name';

  factory LemmyCommunity.fromJson(
    Map<String, dynamic> json, {
    bool subscribed = false,
  }) {
    return LemmyCommunity(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name'] as String? ?? '',
      title: json['title'] as String? ?? json['name'] as String? ?? '',
      actorId: json['actor_id'] as String? ?? '',
      iconUrl: json['icon'] as String? ?? '',
      description: json['description'] as String? ?? '',
      subscribed: subscribed,
    );
  }
}

/// Helpers to identify and extract numeric IDs from Lemmy-mapped [Status] IDs.
const String kLemmyPostIdPrefix = 'lemmy_post_';
const String kLemmyCommentIdPrefix = 'lemmy_comment_';

int? parseLemmyPostId(String statusId) {
  if (!statusId.startsWith(kLemmyPostIdPrefix)) return null;
  return int.tryParse(statusId.substring(kLemmyPostIdPrefix.length));
}

int? parseLemmyCommentId(String statusId) {
  if (!statusId.startsWith(kLemmyCommentIdPrefix)) return null;
  return int.tryParse(statusId.substring(kLemmyCommentIdPrefix.length));
}

/// Lightweight client for the Lemmy v3 HTTP API (`/api/v3/*`), mapping posts
/// and nested comment trees into Mammoth's unified [Status] and [StatusContext]
/// models.
class LemmyClient {
  LemmyClient({
    required String instanceUrl,
    this.jwt,
    http.Client? httpClient,
    this.requestTimeout = defaultRequestTimeout,
  }) : instanceUrl = normalizeInstanceUrl(instanceUrl),
       _http = httpClient ?? http.Client();

  static const Duration defaultRequestTimeout = Duration(seconds: 15);

  final String instanceUrl;
  final String? jwt;
  final http.Client _http;
  final Duration requestTimeout;

  Map<String, String> _headers({bool jsonContent = false}) => {
    'Accept': 'application/json',
    if (jsonContent) 'Content-Type': 'application/json',
    if (jwt != null && jwt!.isNotEmpty) 'Authorization': 'Bearer $jwt',
  };

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = Uri.parse(instanceUrl);
    return base.replace(
      path: '${base.path}$path',
      queryParameters: query?.isEmpty == true ? null : query,
    );
  }

  Map<String, dynamic> _decodeResponse(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) return const <String, dynamic>{};
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) return decoded;
      return <String, dynamic>{'data': decoded};
    }
    var msg = response.reasonPhrase ?? 'HTTP ${response.statusCode}';
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        final err = decoded['error'] ?? decoded['message'];
        if (err != null) msg = err.toString();
      }
    } catch (_) {}
    throw LemmyApiException(response.statusCode, msg);
  }

  /// Signs in to a Lemmy instance (`POST /api/v3/user/login`) and resolves
  /// account metadata via `GET /api/v3/site`.
  Future<Account> login({
    required String usernameOrEmail,
    required String password,
    String? totp2faToken,
  }) async {
    final body = <String, dynamic>{
      'username_or_email': usernameOrEmail.trim(),
      'password': password,
      if (totp2faToken != null && totp2faToken.trim().isNotEmpty)
        'totp_2fa_token': totp2faToken.trim(),
    };
    final resp = await _http.post(
      _uri('/api/v3/user/login'),
      headers: _headers(jsonContent: true),
      body: jsonEncode(body),
    );
    final data = _decodeResponse(resp);
    final token = data['jwt'] as String? ?? '';
    if (token.isEmpty) {
      throw LemmyApiException(
        resp.statusCode,
        'Login succeeded but no JWT token was returned (check email verification or 2FA).',
      );
    }

    final host = Uri.parse(instanceUrl).host;
    var username = usernameOrEmail.trim().split('@').first;
    var displayName = username;
    var avatarUrl = '';
    var actorId = '$instanceUrl/u/$username';

    try {
      final siteResp = await _http.get(
        _uri('/api/v3/site'),
        headers: {
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );
      if (siteResp.statusCode >= 200 && siteResp.statusCode < 300) {
        final site = jsonDecode(siteResp.body) as Map<String, dynamic>;
        final myUser = site['my_user'] as Map<String, dynamic>?;
        final localUserView =
            myUser?['local_user_view'] as Map<String, dynamic>?;
        final person = localUserView?['person'] as Map<String, dynamic>?;
        if (person != null) {
          username = person['name'] as String? ?? username;
          final dn = (person['display_name'] as String? ?? '').trim();
          displayName = dn.isNotEmpty ? dn : username;
          avatarUrl = person['avatar'] as String? ?? '';
          actorId = person['actor_id'] as String? ?? actorId;
        }
      }
    } catch (_) {
      // Best-effort profile lookup; basic account fields are already populated.
    }

    return Account(
      id: 'lemmy:$username@$host',
      kind: ServerKind.lemmy,
      instanceUrl: instanceUrl,
      username: username,
      acct: '$username@$host',
      displayName: displayName,
      avatarUrl: avatarUrl,
      actorId: actorId,
      accessToken: token,
      isReadOnly: false,
      software: 'lemmy',
    );
  }

  /// Fetches a page of Lemmy posts mapped to [TimelinePage] so they integrate
  /// directly into Mammoth's unified timeline and pagination.
  ///
  /// [maxId] is used as the Lemmy `page_cursor` (or numeric page string).
  Future<TimelinePage> fetchPostsPage({
    TimelineKind kind = TimelineKind.home,
    int limit = 30,
    String? maxId,
    int? communityId,
    String sort = 'Active',
  }) async {
    final listingType = communityId != null
        ? 'All'
        : switch (kind) {
            TimelineKind.home =>
              (jwt != null && jwt!.isNotEmpty) ? 'Subscribed' : 'Local',
            TimelineKind.local => 'Local',
            TimelineKind.federated => 'All',
          };

    final query = <String, String>{
      'type_': listingType,
      'sort': sort,
      'limit': '$limit',
      if (communityId != null) 'community_id': '$communityId',
    };
    if (maxId != null && maxId.isNotEmpty) {
      if (maxId.startsWith('page:')) {
        query['page'] = maxId.substring(5);
      } else {
        query['page_cursor'] = maxId;
      }
    }

    final resp = await _http
        .get(_uri('/api/v3/post/list', query), headers: _headers())
        .timeout(requestTimeout);
    final data = _decodeResponse(resp);
    final rawPosts = data['posts'] as List<dynamic>? ?? const [];
    final statuses = rawPosts
        .whereType<Map<String, dynamic>>()
        .map(statusFromLemmyPostView)
        .toList(growable: false);

    // Trust the server's `next_page` cursor. A full page is NOT evidence that
    // more pages exist: fabricating `page:N` here made the timeline request one
    // extra empty page at the end of every community. The caller already sets
    // `hasMore = false` when a page comes back empty.
    final nextCursor = data['next_page'] as String?;

    return TimelinePage(statuses: statuses, nextMaxId: nextCursor);
  }

  /// Fetches the nested comment tree for [postId] as a [StatusContext].
  Future<StatusContext> fetchPostComments(
    int postId, {
    int limit = 100,
    String sort = 'Hot',
  }) async {
    final resp = await _http.get(
      _uri('/api/v3/comment/list', {
        'post_id': '$postId',
        'sort': sort,
        'max_depth': '8',
        'limit': '$limit',
      }),
      headers: _headers(),
    );
    final data = _decodeResponse(resp);
    final rawComments = data['comments'] as List<dynamic>? ?? const [];
    final descendants = rawComments
        .whereType<Map<String, dynamic>>()
        .map((cv) => statusFromLemmyCommentView(cv, postId: postId))
        .toList(growable: false);
    return StatusContext(ancestors: const [], descendants: descendants);
  }

  /// Upvotes (`1`), unvotes (`0`), or downvotes (`-1`) a Lemmy post.
  Future<Status> votePost(int postId, int score) async {
    final resp = await _http.post(
      _uri('/api/v3/post/like'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({'post_id': postId, 'score': score}),
    );
    final data = _decodeResponse(resp);
    final view = data['post_view'] as Map<String, dynamic>? ?? data;
    return statusFromLemmyPostView(view);
  }

  /// Upvotes (`1`), unvotes (`0`), or downvotes (`-1`) a Lemmy comment.
  Future<Status> voteComment(
    int commentId,
    int score, {
    required int postId,
  }) async {
    final resp = await _http.post(
      _uri('/api/v3/comment/like'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({'comment_id': commentId, 'score': score}),
    );
    final data = _decodeResponse(resp);
    final view = data['comment_view'] as Map<String, dynamic>? ?? data;
    return statusFromLemmyCommentView(view, postId: postId);
  }

  /// Saves (bookmarks) or unsaves a Lemmy post.
  Future<Status> savePost(int postId, bool save) async {
    final resp = await _http.put(
      _uri('/api/v3/post/save'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({'post_id': postId, 'save': save}),
    );
    final data = _decodeResponse(resp);
    final view = data['post_view'] as Map<String, dynamic>? ?? data;
    return statusFromLemmyPostView(view);
  }

  /// Publishes a new comment on [postId] (optionally replying to [parentId]).
  Future<Status> createComment({
    required int postId,
    required String content,
    int? parentId,
    bool sanitizeLinks = true,
  }) async {
    final finalText = sanitizeLinks
        ? LinkSanitizer.sanitizeText(content)
        : content;
    final resp = await _http.post(
      _uri('/api/v3/comment'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({
        'post_id': postId,
        'content': finalText,
        'parent_id': ?parentId,
      }),
    );
    final data = _decodeResponse(resp);
    final view = data['comment_view'] as Map<String, dynamic>? ?? data;
    return statusFromLemmyCommentView(view, postId: postId);
  }

  /// Publishes a new Lemmy post in [communityId].
  Future<Status> createPost({
    required int communityId,
    required String name,
    String? body,
    String? url,
    bool nsfw = false,
    bool sanitizeLinks = true,
  }) async {
    final cleanUrl = url != null && url.trim().isNotEmpty
        ? (sanitizeLinks ? LinkSanitizer.sanitizeUrl(url.trim()) : url.trim())
        : null;
    final cleanBody = body != null && body.trim().isNotEmpty
        ? (sanitizeLinks ? LinkSanitizer.sanitizeText(body) : body)
        : null;
    final resp = await _http.post(
      _uri('/api/v3/post'),
      headers: _headers(jsonContent: true),
      body: jsonEncode({
        'community_id': communityId,
        'name': name.trim(),
        'body': ?cleanBody,
        'url': ?cleanUrl,
        'nsfw': nsfw,
      }),
    );
    final data = _decodeResponse(resp);
    final view = data['post_view'] as Map<String, dynamic>? ?? data;
    return statusFromLemmyPostView(view);
  }

  /// Lists Lemmy communities (default `Subscribed` when authenticated, else `Local`).
  Future<List<LemmyCommunity>> fetchCommunities({
    String? type,
    int limit = 50,
  }) async {
    final effectiveType =
        type ?? ((jwt != null && jwt!.isNotEmpty) ? 'Subscribed' : 'Local');
    final resp = await _http.get(
      _uri('/api/v3/community/list', {
        'type_': effectiveType,
        'sort': 'Active',
        'limit': '$limit',
      }),
      headers: _headers(),
    );
    final data = _decodeResponse(resp);
    final raw = data['communities'] as List<dynamic>? ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map((entry) {
          final comm = entry['community'] as Map<String, dynamic>? ?? entry;
          final sub = entry['subscribed'] as String? ?? '';
          return LemmyCommunity.fromJson(
            comm,
            subscribed: sub.toLowerCase() == 'subscribed',
          );
        })
        .where((c) => c.id > 0)
        .toList(growable: false);
  }

  void close() => _http.close();
}

/// Maps a Lemmy `PostView` JSON object into a Mammoth [Status].
Status statusFromLemmyPostView(Map<String, dynamic> view) {
  final post = view['post'] as Map<String, dynamic>? ?? const {};
  final creator = view['creator'] as Map<String, dynamic>? ?? const {};
  final community = view['community'] as Map<String, dynamic>? ?? const {};
  final counts = view['counts'] as Map<String, dynamic>? ?? const {};

  final postId = (post['id'] as num?)?.toInt() ?? 0;
  final title = (post['name'] as String? ?? '').trim();
  final bodyMd = (post['body'] as String? ?? '').trim();
  final postUrl = (post['url'] as String? ?? '').trim();
  final thumbnailUrl = (post['thumbnail_url'] as String? ?? '').trim();
  final apId = (post['ap_id'] as String? ?? '').trim();
  final nsfw = post['nsfw'] as bool? ?? false;

  final commName = community['name'] as String? ?? '';
  final commActorId = community['actor_id'] as String? ?? '';
  final commHost = Uri.tryParse(commActorId)?.host ?? '';
  final commBadge = commName.isNotEmpty
      ? (commHost.isNotEmpty ? '!$commName@$commHost' : '!$commName')
      : '';

  final creatorActorId = creator['actor_id'] as String? ?? '';
  final creatorHost = Uri.tryParse(creatorActorId)?.host ?? '';
  final creatorName = creator['name'] as String? ?? 'unknown';
  final creatorDisplay = (creator['display_name'] as String? ?? '').trim();

  final extractedMedia = <MediaAttachment>[];
  final bodyHtml = lemmyMarkdownToHtml(bodyMd, extractedMedia: extractedMedia);

  final media = <MediaAttachment>[];
  PreviewCard? card;
  if (postUrl.isNotEmpty) {
    final urlKind = MediaTypeResolver.classifyUrl(postUrl);
    if (urlKind == MediaKind.image ||
        urlKind == MediaKind.video ||
        urlKind == MediaKind.audio) {
      final typeName = switch (urlKind) {
        MediaKind.video => 'video',
        MediaKind.audio => 'audio',
        _ => 'image',
      };
      media.add(
        MediaAttachment(
          id: 'lemmy_${typeName}_$postId',
          type: typeName,
          url: postUrl,
          previewUrl: thumbnailUrl.isNotEmpty
              ? thumbnailUrl
              : (urlKind == MediaKind.image ? postUrl : ''),
          description: title,
        ),
      );
    } else {
      card = PreviewCard(
        url: postUrl,
        title: title,
        description: '',
        imageUrl: thumbnailUrl,
        providerName: commBadge.isNotEmpty
            ? commBadge
            : (Uri.tryParse(postUrl)?.host ?? ''),
      );
    }
  }
  media.addAll(extractedMedia);

  final htmlBuffer = StringBuffer();
  if (commBadge.isNotEmpty) {
    htmlBuffer.write('<p><em>${_escapeHtml(commBadge)}</em></p>');
  }
  if (title.isNotEmpty) {
    htmlBuffer.write('<p><strong>${_escapeHtml(title)}</strong></p>');
  }
  if (bodyHtml.isNotEmpty) {
    htmlBuffer.write(bodyHtml);
  }

  final published =
      DateTime.tryParse(post['published'] as String? ?? '')?.toUtc() ??
      DateTime.now().toUtc();
  final myVote = (view['my_vote'] as num?)?.toInt() ?? 0;

  return Status(
    id: '$kLemmyPostIdPrefix$postId',
    uri: apId.isNotEmpty ? apId : '$commActorId/post/$postId',
    url: postUrl.isNotEmpty ? postUrl : apId,
    account: StatusAccount(
      id: '${creator['id'] ?? creatorName}',
      username: creatorName,
      acct: creatorHost.isNotEmpty ? '$creatorName@$creatorHost' : creatorName,
      displayName: creatorDisplay.isNotEmpty ? creatorDisplay : creatorName,
      avatarUrl: creator['avatar'] as String? ?? '',
      url: creatorActorId,
    ),
    contentHtml: htmlBuffer.toString(),
    createdAt: published,
    spoilerText: nsfw ? 'NSFW' : '',
    mediaAttachments: List<MediaAttachment>.unmodifiable(media),
    card: card,
    repliesCount: (counts['comments'] as num?)?.toInt() ?? 0,
    favouritesCount: (counts['score'] as num?)?.toInt() ?? 0,
    favourited: myVote > 0,
    bookmarked: view['saved'] as bool? ?? false,
    visibility: 'public',
  );
}

/// Maps a Lemmy `CommentView` JSON object into a Mammoth [Status], setting
/// [Status.inReplyToId] from `comment.path` so `buildThreadTree` reconstructs
/// the full nested hierarchy.
Status statusFromLemmyCommentView(
  Map<String, dynamic> view, {
  required int postId,
}) {
  final comment = view['comment'] as Map<String, dynamic>? ?? const {};
  final creator = view['creator'] as Map<String, dynamic>? ?? const {};
  final counts = view['counts'] as Map<String, dynamic>? ?? const {};

  final commentId = (comment['id'] as num?)?.toInt() ?? 0;
  final path = (comment['path'] as String? ?? '').trim();
  final contentMd = (comment['content'] as String? ?? '').trim();
  final apId = (comment['ap_id'] as String? ?? '').trim();

  String parentStatusId = '$kLemmyPostIdPrefix$postId';
  if (path.isNotEmpty) {
    final parts = path.split('.');
    // Format: "0.<rootId>" (reply to post) or "0.<rootId>...<parentId>.<id>".
    if (parts.length >= 3) {
      final parentCommentId = parts[parts.length - 2];
      if (parentCommentId != '0') {
        parentStatusId = '$kLemmyCommentIdPrefix$parentCommentId';
      }
    }
  }

  final creatorActorId = creator['actor_id'] as String? ?? '';
  final creatorHost = Uri.tryParse(creatorActorId)?.host ?? '';
  final creatorName = creator['name'] as String? ?? 'unknown';
  final creatorDisplay = (creator['display_name'] as String? ?? '').trim();

  final extractedMedia = <MediaAttachment>[];
  final bodyHtml = lemmyMarkdownToHtml(
    contentMd,
    extractedMedia: extractedMedia,
  );

  final published =
      DateTime.tryParse(comment['published'] as String? ?? '')?.toUtc() ??
      DateTime.now().toUtc();
  final myVote = (view['my_vote'] as num?)?.toInt() ?? 0;

  return Status(
    id: '$kLemmyCommentIdPrefix$commentId',
    uri: apId.isNotEmpty ? apId : 'lemmy:comment:$commentId',
    url: apId,
    account: StatusAccount(
      id: '${creator['id'] ?? creatorName}',
      username: creatorName,
      acct: creatorHost.isNotEmpty ? '$creatorName@$creatorHost' : creatorName,
      displayName: creatorDisplay.isNotEmpty ? creatorDisplay : creatorName,
      avatarUrl: creator['avatar'] as String? ?? '',
      url: creatorActorId,
    ),
    contentHtml: bodyHtml.isNotEmpty ? bodyHtml : '<p></p>',
    createdAt: published,
    inReplyToId: parentStatusId,
    mediaAttachments: List<MediaAttachment>.unmodifiable(extractedMedia),
    repliesCount: (counts['child_count'] as num?)?.toInt() ?? 0,
    favouritesCount: (counts['score'] as num?)?.toInt() ?? 0,
    favourited: myVote > 0,
    bookmarked: view['saved'] as bool? ?? false,
    visibility: 'public',
  );
}

String _escapeHtml(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// Lightweight Markdown-to-HTML converter for Lemmy posts & comments,
/// extracting `![alt](url)` inline images into [extractedMedia] and converting
/// links, emphasis, code, blockquotes, and paragraphs into clean HTML for
/// Mammoth's `parseActivityPubHtml`.
String lemmyMarkdownToHtml(
  String markdown, {
  List<MediaAttachment>? extractedMedia,
}) {
  if (markdown.trim().isEmpty) return '';

  // Extract inline markdown images `![alt](url)` into media attachments.
  final imgRegex = RegExp(r'!\[([^\]]*)\]\((https?://[^)\s]+)\)');
  var imgIdx = 0;
  final withoutImages = markdown.replaceAllMapped(imgRegex, (m) {
    final alt = m.group(1)?.trim() ?? '';
    final url = m.group(2)?.trim() ?? '';
    if (url.isNotEmpty && extractedMedia != null) {
      final urlKind = MediaTypeResolver.classifyUrl(url);
      final typeName = switch (urlKind) {
        MediaKind.video => 'video',
        MediaKind.audio => 'audio',
        _ => 'image',
      };
      extractedMedia.add(
        MediaAttachment(
          id: 'md_img_${imgIdx++}',
          type: typeName,
          url: url,
          previewUrl: urlKind == MediaKind.video || urlKind == MediaKind.audio
              ? ''
              : url,
          description: alt,
        ),
      );
    }
    return '';
  });

  final paragraphs = withoutImages
      .trim()
      .split(RegExp(r'\n{2,}'))
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty);

  final linkRegex = RegExp(r'\[([^\]]+)\]\((https?://[^)\s]+)\)');
  final bareUrlRegex = RegExp(r'(?<!href=")(https?://[^\s<]+)');
  final out = StringBuffer();

  for (final para in paragraphs) {
    var html = _escapeHtml(para);
    // Markdown links `[label](url)`
    html = html.replaceAllMapped(linkRegex, (m) {
      final label = m.group(1)!;
      final url = m.group(2)!;
      return '<a href="$url">$label</a>';
    });
    // Bare URLs not already wrapped in `href="..."`
    html = html.replaceAllMapped(bareUrlRegex, (m) {
      final url = m.group(1)!;
      return '<a href="$url">$url</a>';
    });
    // Bold `**text**`
    html = html.replaceAllMapped(
      RegExp(r'\*\*(.+?)\*\*'),
      (m) => '<strong>${m.group(1)}</strong>',
    );
    // Italic `*text*`
    html = html.replaceAllMapped(
      RegExp(r'(?<!\*)\*([^*]+)\*(?!\*)'),
      (m) => '<em>${m.group(1)}</em>',
    );
    // Inline code `` `code` ``
    html = html.replaceAllMapped(
      RegExp(r'`([^`]+)`'),
      (m) => '<code>${m.group(1)}</code>',
    );
    // Preserve single line breaks inside paragraphs.
    html = html.replaceAll('\n', '<br>');
    out.write('<p>$html</p>');
  }

  return out.toString();
}
