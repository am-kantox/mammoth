/// Author metadata attached to a status.
class StatusAccount {
  const StatusAccount({
    required this.id,
    required this.username,
    required this.acct,
    required this.displayName,
    this.avatarUrl = '',
    this.url = '',
  });

  final String id;
  final String username;
  final String acct;
  final String displayName;
  final String avatarUrl;
  final String url;

  String get effectiveName =>
      displayName.trim().isNotEmpty ? displayName.trim() : username;

  String get handle => acct.startsWith('@') ? acct : '@$acct';

  factory StatusAccount.fromMastodonJson(Map<String, dynamic> json) {
    return StatusAccount(
      id: '${json['id'] ?? ''}',
      username: json['username'] as String? ?? '',
      acct: json['acct'] as String? ?? json['username'] as String? ?? '',
      displayName: json['display_name'] as String? ?? '',
      avatarUrl: json['avatar_static'] as String? ??
          json['avatar'] as String? ??
          '',
      url: json['url'] as String? ?? '',
    );
  }
}

class MediaAttachment {
  const MediaAttachment({
    required this.id,
    required this.type,
    required this.url,
    this.previewUrl = '',
    this.description,
  });

  final String id;
  final String type;
  final String url;
  final String previewUrl;
  final String? description;

  factory MediaAttachment.fromMastodonJson(Map<String, dynamic> json) {
    return MediaAttachment(
      id: '${json['id'] ?? ''}',
      type: json['type'] as String? ?? 'image',
      url: json['url'] as String? ?? '',
      previewUrl: json['preview_url'] as String? ?? json['url'] as String? ?? '',
      description: json['description'] as String?,
    );
  }
}

class PreviewCard {
  const PreviewCard({
    required this.url,
    required this.title,
    this.description = '',
    this.providerName = '',
    this.imageUrl = '',
  });

  final String url;
  final String title;
  final String description;
  final String providerName;
  final String imageUrl;

  String get displayHost {
    final uri = Uri.tryParse(url);
    return uri?.host.replaceFirst(RegExp(r'^www\.'), '') ?? providerName;
  }

  factory PreviewCard.fromMastodonJson(Map<String, dynamic> json) {
    return PreviewCard(
      url: json['url'] as String? ?? '',
      title: json['title'] as String? ?? '',
      description: json['description'] as String? ?? '',
      providerName: json['provider_name'] as String? ?? '',
      imageUrl: json['image'] as String? ?? '',
    );
  }
}

/// Unified ActivityPub / Mastodon status model.
class Status {
  const Status({
    required this.id,
    required this.uri,
    required this.url,
    required this.account,
    required this.contentHtml,
    required this.createdAt,
    this.spoilerText = '',
    this.inReplyToId,
    this.inReplyToAccountId,
    this.repliesCount = 0,
    this.reblogsCount = 0,
    this.favouritesCount = 0,
    this.reblogged = false,
    this.favourited = false,
    this.bookmarked = false,
    this.visibility = 'public',
    this.mediaAttachments = const [],
    this.card,
    this.rebloggedBy,
  });

  final String id;
  final String uri;
  final String url;
  final StatusAccount account;
  final String contentHtml;
  final DateTime createdAt;
  final String spoilerText;
  final String? inReplyToId;
  final String? inReplyToAccountId;
  final int repliesCount;
  final int reblogsCount;
  final int favouritesCount;
  final bool reblogged;
  final bool favourited;
  final bool bookmarked;
  final String visibility;
  final List<MediaAttachment> mediaAttachments;
  final PreviewCard? card;

  /// Non-null when this timeline entry is a boost/reblog of another status.
  final StatusAccount? rebloggedBy;

  bool get canBoost => visibility == 'public' || visibility == 'unlisted';

  Status copyWith({
    int? repliesCount,
    int? reblogsCount,
    int? favouritesCount,
    bool? reblogged,
    bool? favourited,
    bool? bookmarked,
  }) {
    return Status(
      id: id,
      uri: uri,
      url: url,
      account: account,
      contentHtml: contentHtml,
      createdAt: createdAt,
      spoilerText: spoilerText,
      inReplyToId: inReplyToId,
      inReplyToAccountId: inReplyToAccountId,
      repliesCount: repliesCount ?? this.repliesCount,
      reblogsCount: reblogsCount ?? this.reblogsCount,
      favouritesCount: favouritesCount ?? this.favouritesCount,
      reblogged: reblogged ?? this.reblogged,
      favourited: favourited ?? this.favourited,
      bookmarked: bookmarked ?? this.bookmarked,
      visibility: visibility,
      mediaAttachments: mediaAttachments,
      card: card,
      rebloggedBy: rebloggedBy,
    );
  }

  factory Status.fromMastodonJson(Map<String, dynamic> json) {
    final reblogJson = json['reblog'] as Map<String, dynamic>?;
    if (reblogJson != null) {
      final booster = StatusAccount.fromMastodonJson(
        json['account'] as Map<String, dynamic>? ?? const {},
      );
      final inner = Status.fromMastodonJson(reblogJson);
      return Status(
        id: inner.id,
        uri: inner.uri,
        url: inner.url,
        account: inner.account,
        contentHtml: inner.contentHtml,
        createdAt: inner.createdAt,
        spoilerText: inner.spoilerText,
        inReplyToId: inner.inReplyToId,
        inReplyToAccountId: inner.inReplyToAccountId,
        repliesCount: inner.repliesCount,
        reblogsCount: inner.reblogsCount,
        favouritesCount: inner.favouritesCount,
        reblogged: inner.reblogged,
        favourited: inner.favourited,
        bookmarked: inner.bookmarked,
        visibility: inner.visibility,
        mediaAttachments: inner.mediaAttachments,
        card: inner.card,
        rebloggedBy: booster,
      );
    }

    final mediaList = (json['media_attachments'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(MediaAttachment.fromMastodonJson)
        .toList();

    final cardJson = json['card'] as Map<String, dynamic>?;

    return Status(
      id: '${json['id'] ?? ''}',
      uri: json['uri'] as String? ?? '',
      url: json['url'] as String? ?? json['uri'] as String? ?? '',
      account: StatusAccount.fromMastodonJson(
        json['account'] as Map<String, dynamic>? ?? const {},
      ),
      contentHtml: json['content'] as String? ?? '',
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? '') ??
          DateTime.now().toUtc(),
      spoilerText: json['spoiler_text'] as String? ?? '',
      inReplyToId: json['in_reply_to_id']?.toString(),
      inReplyToAccountId: json['in_reply_to_account_id']?.toString(),
      repliesCount: (json['replies_count'] as num?)?.toInt() ?? 0,
      reblogsCount: (json['reblogs_count'] as num?)?.toInt() ?? 0,
      favouritesCount: (json['favourites_count'] as num?)?.toInt() ?? 0,
      reblogged: json['reblogged'] as bool? ?? false,
      favourited: json['favourited'] as bool? ?? false,
      bookmarked: json['bookmarked'] as bool? ?? false,
      visibility: json['visibility'] as String? ?? 'public',
      mediaAttachments: mediaList,
      card: cardJson != null && (cardJson['title'] as String? ?? '').isNotEmpty
          ? PreviewCard.fromMastodonJson(cardJson)
          : null,
    );
  }
}

/// Result of Mastodon `/api/v1/statuses/:id/context`.
class StatusContext {
  const StatusContext({
    required this.ancestors,
    required this.descendants,
  });

  final List<Status> ancestors;
  final List<Status> descendants;

  factory StatusContext.fromMastodonJson(Map<String, dynamic> json) {
    final ancestors = (json['ancestors'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(Status.fromMastodonJson)
        .toList();
    final descendants = (json['descendants'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(Status.fromMastodonJson)
        .toList();
    return StatusContext(ancestors: ancestors, descendants: descendants);
  }
}
