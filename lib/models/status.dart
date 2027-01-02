/// Instance-specific custom emoji metadata returned by Mastodon/ActivityPub APIs.
class CustomEmoji {
  const CustomEmoji({
    required this.shortcode,
    required this.url,
    this.staticUrl = '',
  });

  final String shortcode;
  final String url;
  final String staticUrl;

  /// Prefers [staticUrl] for crisp inline handle rendering, falling back to [url].
  String get effectiveUrl => staticUrl.isNotEmpty ? staticUrl : url;

  factory CustomEmoji.fromMastodonJson(Map<String, dynamic> json) {
    return CustomEmoji(
      shortcode: (json['shortcode'] as String? ?? '').trim(),
      url: (json['url'] as String? ?? '').trim(),
      staticUrl: (json['static_url'] as String? ?? '').trim(),
    );
  }

  Map<String, dynamic> toJson() => {
    'shortcode': shortcode,
    'url': url,
    if (staticUrl.isNotEmpty) 'staticUrl': staticUrl,
  };

  factory CustomEmoji.fromJson(Map<String, dynamic> json) {
    return CustomEmoji(
      shortcode: (json['shortcode'] as String? ?? '').trim(),
      url: (json['url'] as String? ?? '').trim(),
      staticUrl: (json['staticUrl'] as String? ?? '').trim(),
    );
  }
}

/// Parses a Mastodon/ActivityPub JSON `emojis` list into [CustomEmoji] items.
List<CustomEmoji> parseCustomEmojis(dynamic raw) {
  if (raw is! List) return const [];
  return raw
      .whereType<Map<String, dynamic>>()
      .map(CustomEmoji.fromMastodonJson)
      .where((e) => e.shortcode.isNotEmpty && e.effectiveUrl.isNotEmpty)
      .toList(growable: false);
}

/// Author metadata attached to a status.
class StatusAccount {
  const StatusAccount({
    required this.id,
    required this.username,
    required this.acct,
    required this.displayName,
    this.avatarUrl = '',
    this.url = '',
    this.emojis = const [],
  });

  final String id;
  final String username;
  final String acct;
  final String displayName;
  final String avatarUrl;
  final String url;
  final List<CustomEmoji> emojis;

  String get effectiveName =>
      displayName.trim().isNotEmpty ? displayName.trim() : username;

  String get handle => acct.startsWith('@') ? acct : '@$acct';

  factory StatusAccount.fromMastodonJson(Map<String, dynamic> json) {
    return StatusAccount(
      id: '${json['id'] ?? ''}',
      username: json['username'] as String? ?? '',
      acct: json['acct'] as String? ?? json['username'] as String? ?? '',
      displayName: json['display_name'] as String? ?? '',
      avatarUrl:
          json['avatar_static'] as String? ?? json['avatar'] as String? ?? '',
      url: json['url'] as String? ?? '',
      emojis: parseCustomEmojis(json['emojis']),
    );
  }
}

/// A custom profile metadata field (key/value pair) on a Mastodon account.
class ProfileField {
  const ProfileField({
    required this.name,
    required this.valueHtml,
    this.verifiedAt,
  });

  final String name;
  final String valueHtml;
  final DateTime? verifiedAt;

  bool get isVerified => verifiedAt != null;

  factory ProfileField.fromMastodonJson(Map<String, dynamic> json) {
    return ProfileField(
      name: json['name'] as String? ?? '',
      valueHtml: json['value'] as String? ?? '',
      verifiedAt: json['verified_at'] is String
          ? DateTime.tryParse(json['verified_at'] as String)
          : null,
    );
  }
}

/// Full profile details returned by Mastodon `/api/v1/accounts/:id`.
class AccountProfile {
  const AccountProfile({
    required this.account,
    this.headerUrl = '',
    this.noteHtml = '',
    this.followersCount = 0,
    this.followingCount = 0,
    this.statusesCount = 0,
    this.locked = false,
    this.bot = false,
    this.fields = const [],
    this.createdAt,
  });

  final StatusAccount account;
  final String headerUrl;
  final String noteHtml;
  final int followersCount;
  final int followingCount;
  final int statusesCount;
  final bool locked;
  final bool bot;
  final List<ProfileField> fields;
  final DateTime? createdAt;

  factory AccountProfile.fromMastodonJson(Map<String, dynamic> json) {
    final fields = (json['fields'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ProfileField.fromMastodonJson)
        .toList(growable: false);
    final rawHeader =
        json['header_static'] as String? ?? json['header'] as String? ?? '';
    return AccountProfile(
      account: StatusAccount.fromMastodonJson(json),
      headerUrl: rawHeader.endsWith('/missing.png') ? '' : rawHeader,
      noteHtml: json['note'] as String? ?? '',
      followersCount: (json['followers_count'] as num?)?.toInt() ?? 0,
      followingCount: (json['following_count'] as num?)?.toInt() ?? 0,
      statusesCount: (json['statuses_count'] as num?)?.toInt() ?? 0,
      locked: json['locked'] as bool? ?? false,
      bot: json['bot'] as bool? ?? false,
      fields: fields,
      createdAt: json['created_at'] is String
          ? DateTime.tryParse(json['created_at'] as String)
          : null,
    );
  }
}

/// Relationship state between the authenticated user and another account.
class AccountRelationship {
  const AccountRelationship({
    required this.id,
    this.following = false,
    this.followedBy = false,
    this.requested = false,
    this.muting = false,
    this.blocking = false,
    this.note = '',
  });

  final String id;
  final bool following;
  final bool followedBy;
  final bool requested;
  final bool muting;
  final bool blocking;
  final String note;

  factory AccountRelationship.fromMastodonJson(Map<String, dynamic> json) {
    return AccountRelationship(
      id: '${json['id'] ?? ''}',
      following: json['following'] as bool? ?? false,
      followedBy: json['followed_by'] as bool? ?? false,
      requested: json['requested'] as bool? ?? false,
      muting: json['muting'] as bool? ?? false,
      blocking: json['blocking'] as bool? ?? false,
      note: json['note'] as String? ?? '',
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
      previewUrl:
          json['preview_url'] as String? ?? json['url'] as String? ?? '',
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

/// Server-side filter match attached to a status by Mastodon Filters v2.
class FilterMatch {
  const FilterMatch({
    required this.filterId,
    required this.title,
    this.filterAction = 'warn',
  });

  final String filterId;
  final String title;
  final String filterAction;

  bool get isHide => filterAction == 'hide';

  factory FilterMatch.fromMastodonJson(Map<String, dynamic> json) {
    final filter = json['filter'] as Map<String, dynamic>? ?? const {};
    return FilterMatch(
      filterId: '${filter['id'] ?? ''}',
      title: filter['title'] as String? ?? '',
      filterAction: filter['filter_action'] as String? ?? 'warn',
    );
  }
}

/// A mentioned account entry attached to a Mastodon status.
class StatusMention {
  const StatusMention({
    required this.id,
    required this.username,
    required this.acct,
    this.url = '',
  });

  final String id;
  final String username;
  final String acct;
  final String url;

  String get handle => acct.startsWith('@') ? acct : '@$acct';

  factory StatusMention.fromMastodonJson(Map<String, dynamic> json) {
    final username = json['username'] as String? ?? '';
    final acct = json['acct'] as String? ?? username;
    return StatusMention(
      id: '${json['id'] ?? ''}',
      username: username,
      acct: acct,
      url: json['url'] as String? ?? '',
    );
  }
}

/// Unified ActivityPub / Mastodon status model.
class Status {
  const Status({
    required this.id,
    this.timelineId,
    this.timelineCreatedAt,
    required this.uri,
    required this.url,
    required this.account,
    required this.contentHtml,
    required this.createdAt,
    this.editedAt,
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
    this.language,
    this.mediaAttachments = const [],
    this.card,
    this.rebloggedBy,
    this.filtered = const [],
    this.mentions = const [],
    this.quoteApprovalCurrentUser,
    this.quotedStatus,
  });

  final String id;

  /// Outer timeline entry ID when this status is a boost/reblog (used for
  /// `max_id` pagination so boosts of old posts do not corrupt the cursor).
  final String? timelineId;

  /// Outer timeline entry timestamp when this status is a boost/reblog (used
  /// for chronological feed ordering so old boosted posts appear when boosted
  /// rather than sinking to the bottom of the timeline).
  final DateTime? timelineCreatedAt;
  final String uri;
  final String url;
  final StatusAccount account;
  final String contentHtml;
  final DateTime createdAt;
  final DateTime? editedAt;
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
  final String? language;
  final List<MediaAttachment> mediaAttachments;
  final PreviewCard? card;

  /// Non-null when this timeline entry is a boost/reblog of another status.
  final StatusAccount? rebloggedBy;

  /// Server-side filter matches attached by Mastodon Filters v2.
  final List<FilterMatch> filtered;

  /// Accounts mentioned in this status (from Mastodon's `mentions` array).
  final List<StatusMention> mentions;

  /// Mastodon 4.5+ `quote_approval.current_user` policy (`automatic`, `manual`,
  /// `denied`, `unknown`), or `null` on servers that do not expose quote policy.
  final String? quoteApprovalCurrentUser;

  /// Embedded quoted status (Mastodon 4.5+ / FEP-044f `quote.quoted_status`).
  final Status? quotedStatus;

  /// Cursor ID to use for Mastodon `max_id` pagination.
  String get paginationId =>
      (timelineId != null && timelineId!.isNotEmpty) ? timelineId! : id;

  /// Chronological timestamp for feed sorting (uses the boost time for reblogs
  /// so older pages always append strictly below already-loaded items).
  DateTime get sortTimestamp => timelineCreatedAt ?? createdAt;

  bool get canBoost => visibility == 'public' || visibility == 'unlisted';

  /// Whether this status can be quoted by the current user.
  ///
  /// Only `public` and `unlisted` posts can be quoted. When the server reports
  /// Mastodon 4.5+ `quote_approval.current_user`, quoting is allowed only for
  /// `automatic` or `manual` approval.
  bool get canQuote {
    if (!canBoost) return false;
    final policy = quoteApprovalCurrentUser;
    if (policy == null || policy.isEmpty) return true;
    return policy == 'automatic' || policy == 'manual';
  }

  /// True when the server explicitly advertised Mastodon 4.5+ `quote_approval`.
  bool get supportsNativeQuote =>
      quoteApprovalCurrentUser != null && quoteApprovalCurrentUser!.isNotEmpty;

  /// True if any matching server-side filter has action `hide`.
  bool get isHiddenByFilter => filtered.any((f) => f.isHide);

  /// Title of the first matching `warn` filter, or `null` if none.
  String? get filterWarningTitle {
    for (final f in filtered) {
      if (!f.isHide && f.title.trim().isNotEmpty) return f.title.trim();
    }
    return null;
  }

  Status copyWith({
    String? contentHtml,
    DateTime? editedAt,
    bool clearEditedAt = false,
    String? spoilerText,
    List<MediaAttachment>? mediaAttachments,
    int? repliesCount,
    int? reblogsCount,
    int? favouritesCount,
    bool? reblogged,
    bool? favourited,
    bool? bookmarked,
  }) {
    return Status(
      id: id,
      timelineId: timelineId,
      timelineCreatedAt: timelineCreatedAt,
      uri: uri,
      url: url,
      account: account,
      contentHtml: contentHtml ?? this.contentHtml,
      createdAt: createdAt,
      editedAt: clearEditedAt ? null : (editedAt ?? this.editedAt),
      spoilerText: spoilerText ?? this.spoilerText,
      inReplyToId: inReplyToId,
      inReplyToAccountId: inReplyToAccountId,
      repliesCount: repliesCount ?? this.repliesCount,
      reblogsCount: reblogsCount ?? this.reblogsCount,
      favouritesCount: favouritesCount ?? this.favouritesCount,
      reblogged: reblogged ?? this.reblogged,
      favourited: favourited ?? this.favourited,
      bookmarked: bookmarked ?? this.bookmarked,
      visibility: visibility,
      language: language,
      mediaAttachments: mediaAttachments ?? this.mediaAttachments,
      card: card,
      rebloggedBy: rebloggedBy,
      filtered: filtered,
      mentions: mentions,
      quoteApprovalCurrentUser: quoteApprovalCurrentUser,
      quotedStatus: quotedStatus,
    );
  }

  /// Merges a fresh server response for the same underlying status (e.g. after
  /// favourite, boost, bookmark, or edit) while preserving outer timeline
  /// boost metadata (`timelineId`, `timelineCreatedAt`, `rebloggedBy`) and
  /// server-side filter matches that single-status endpoints omit.
  Status mergeUpdated(Status updated) {
    return Status(
      id: updated.id,
      timelineId: updated.timelineId ?? timelineId,
      timelineCreatedAt: updated.timelineCreatedAt ?? timelineCreatedAt,
      uri: updated.uri,
      url: updated.url,
      account: updated.account,
      contentHtml: updated.contentHtml,
      createdAt: updated.createdAt,
      editedAt: updated.editedAt,
      spoilerText: updated.spoilerText,
      inReplyToId: updated.inReplyToId,
      inReplyToAccountId: updated.inReplyToAccountId,
      repliesCount: updated.repliesCount,
      reblogsCount: updated.reblogsCount,
      favouritesCount: updated.favouritesCount,
      reblogged: updated.reblogged,
      favourited: updated.favourited,
      bookmarked: updated.bookmarked,
      visibility: updated.visibility,
      language: updated.language,
      mediaAttachments: updated.mediaAttachments,
      card: updated.card,
      rebloggedBy: updated.rebloggedBy ?? rebloggedBy,
      filtered: updated.filtered.isNotEmpty ? updated.filtered : filtered,
      mentions: updated.mentions.isNotEmpty ? updated.mentions : mentions,
      quoteApprovalCurrentUser:
          updated.quoteApprovalCurrentUser ?? quoteApprovalCurrentUser,
      quotedStatus: updated.quotedStatus ?? quotedStatus,
    );
  }

  factory Status.fromMastodonJson(Map<String, dynamic> json) {
    final outerFiltered = (json['filtered'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(FilterMatch.fromMastodonJson)
        .toList(growable: false);
    final reblogJson = json['reblog'] as Map<String, dynamic>?;
    if (reblogJson != null) {
      final booster = StatusAccount.fromMastodonJson(
        json['account'] as Map<String, dynamic>? ?? const {},
      );
      final inner = Status.fromMastodonJson(reblogJson);
      final outerId = '${json['id'] ?? ''}';
      final outerCreatedAt = DateTime.tryParse(
        json['created_at'] as String? ?? '',
      );
      final mergedFiltered = outerFiltered.isNotEmpty
          ? outerFiltered
          : inner.filtered;
      return Status(
        id: inner.id,
        timelineId: outerId.isNotEmpty ? outerId : inner.paginationId,
        timelineCreatedAt: outerCreatedAt,
        uri: inner.uri,
        url: inner.url,
        account: inner.account,
        contentHtml: inner.contentHtml,
        createdAt: inner.createdAt,
        editedAt: inner.editedAt,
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
        language: inner.language,
        mediaAttachments: inner.mediaAttachments,
        card: inner.card,
        rebloggedBy: booster,
        filtered: mergedFiltered,
        mentions: inner.mentions,
        quoteApprovalCurrentUser: inner.quoteApprovalCurrentUser,
        quotedStatus: inner.quotedStatus,
      );
    }

    final mediaList = (json['media_attachments'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(MediaAttachment.fromMastodonJson)
        .toList();

    final mentionsList = (json['mentions'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(StatusMention.fromMastodonJson)
        .where((m) => m.acct.trim().isNotEmpty)
        .toList(growable: false);

    final quoteApproval = json['quote_approval'] as Map<String, dynamic>?;
    final quoteApprovalCurrentUser = quoteApproval?['current_user'] as String?;

    Status? quotedStatus;
    final quoteJson = json['quote'] as Map<String, dynamic>?;
    if (quoteJson != null) {
      final innerQuote = quoteJson['quoted_status'] as Map<String, dynamic>?;
      if (innerQuote != null && innerQuote['id'] != null) {
        quotedStatus = Status.fromMastodonJson(innerQuote);
      } else if (quoteJson['id'] != null && quoteJson['account'] != null) {
        quotedStatus = Status.fromMastodonJson(quoteJson);
      }
    }

    final cardJson = json['card'] as Map<String, dynamic>?;

    return Status(
      id: '${json['id'] ?? ''}',
      uri: json['uri'] as String? ?? '',
      url: json['url'] as String? ?? json['uri'] as String? ?? '',
      account: StatusAccount.fromMastodonJson(
        json['account'] as Map<String, dynamic>? ?? const {},
      ),
      contentHtml: json['content'] as String? ?? '',
      createdAt:
          DateTime.tryParse(json['created_at'] as String? ?? '') ??
          DateTime.now().toUtc(),
      editedAt: json['edited_at'] is String
          ? DateTime.tryParse(json['edited_at'] as String)
          : null,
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
      language: json['language'] as String?,
      mediaAttachments: mediaList,
      card: cardJson != null && (cardJson['title'] as String? ?? '').isNotEmpty
          ? PreviewCard.fromMastodonJson(cardJson)
          : null,
      filtered: outerFiltered,
      mentions: mentionsList,
      quoteApprovalCurrentUser: quoteApprovalCurrentUser,
      quotedStatus: quotedStatus,
    );
  }
}

/// Raw editable source of a Mastodon status (`GET /api/v1/statuses/:id/source`).
class StatusSource {
  const StatusSource({
    required this.id,
    required this.text,
    this.spoilerText = '',
  });

  final String id;
  final String text;
  final String spoilerText;

  factory StatusSource.fromMastodonJson(Map<String, dynamic> json) {
    return StatusSource(
      id: '${json['id'] ?? ''}',
      text: json['text'] as String? ?? '',
      spoilerText: json['spoiler_text'] as String? ?? '',
    );
  }
}

/// Result of Mastodon `/api/v1/statuses/:id/context`.
class StatusContext {
  const StatusContext({required this.ancestors, required this.descendants});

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
