import 'status.dart';

// Models for Mastodon server-side tools: Filters v2, Lists, Followed Hashtags,
// Scheduled Statuses, Announcements, Trending items, and Direct Conversations.

/// Direct message conversation (`/api/v1/conversations`).
class DirectConversation {
  const DirectConversation({
    required this.id,
    this.unread = false,
    this.accounts = const [],
    this.lastStatus,
  });

  final String id;
  final bool unread;
  final List<StatusAccount> accounts;
  final Status? lastStatus;

  DirectConversation copyWith({bool? unread}) {
    return DirectConversation(
      id: id,
      unread: unread ?? this.unread,
      accounts: accounts,
      lastStatus: lastStatus,
    );
  }

  factory DirectConversation.fromMastodonJson(Map<String, dynamic> json) {
    final accounts = (json['accounts'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(StatusAccount.fromMastodonJson)
        .toList(growable: false);
    final last = json['last_status'] is Map<String, dynamic>
        ? Status.fromMastodonJson(json['last_status'] as Map<String, dynamic>)
        : null;
    return DirectConversation(
      id: '${json['id'] ?? ''}',
      unread: json['unread'] as bool? ?? false,
      accounts: accounts,
      lastStatus: last,
    );
  }
}

class FilterKeyword {
  const FilterKeyword({
    this.id,
    required this.keyword,
    this.wholeWord = true,
  });

  final String? id;
  final String keyword;
  final bool wholeWord;

  factory FilterKeyword.fromMastodonJson(Map<String, dynamic> json) {
    return FilterKeyword(
      id: json['id']?.toString(),
      keyword: json['keyword'] as String? ?? '',
      wholeWord: json['whole_word'] as bool? ?? true,
    );
  }
}

/// Mastodon Filters v2 entry (`/api/v2/filters`).
class ServerFilter {
  const ServerFilter({
    required this.id,
    required this.title,
    this.context = const ['home'],
    this.expiresAt,
    this.filterAction = 'warn',
    this.keywords = const [],
  });

  final String id;
  final String title;
  final List<String> context;
  final DateTime? expiresAt;
  final String filterAction;
  final List<FilterKeyword> keywords;

  bool get isHide => filterAction == 'hide';

  factory ServerFilter.fromMastodonJson(Map<String, dynamic> json) {
    final rawContext = (json['context'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList(growable: false);
    final rawKeywords = (json['keywords'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(FilterKeyword.fromMastodonJson)
        .toList(growable: false);
    return ServerFilter(
      id: '${json['id'] ?? ''}',
      title: json['title'] as String? ?? '',
      context: rawContext.isEmpty ? const ['home'] : rawContext,
      expiresAt: json['expires_at'] is String
          ? DateTime.tryParse(json['expires_at'] as String)
          : null,
      filterAction: json['filter_action'] as String? ?? 'warn',
      keywords: rawKeywords,
    );
  }
}

/// Mastodon custom List (`/api/v1/lists`).
class UserList {
  const UserList({
    required this.id,
    required this.title,
    this.repliesPolicy = 'list',
    this.exclusive = false,
  });

  final String id;
  final String title;
  final String repliesPolicy;
  final bool exclusive;

  factory UserList.fromMastodonJson(Map<String, dynamic> json) {
    return UserList(
      id: '${json['id'] ?? ''}',
      title: json['title'] as String? ?? '',
      repliesPolicy: json['replies_policy'] as String? ?? 'list',
      exclusive: json['exclusive'] as bool? ?? false,
    );
  }
}

/// Followed hashtag (`/api/v1/followed_tags`).
class FollowedTag {
  const FollowedTag({required this.name, this.url = ''});

  final String name;
  final String url;

  factory FollowedTag.fromMastodonJson(Map<String, dynamic> json) {
    return FollowedTag(
      name: json['name'] as String? ?? '',
      url: json['url'] as String? ?? '',
    );
  }
}

/// Scheduled status (`/api/v1/scheduled_statuses`).
class ScheduledStatus {
  const ScheduledStatus({
    required this.id,
    required this.scheduledAt,
    required this.text,
    this.spoilerText = '',
    this.visibility = 'public',
    this.mediaCount = 0,
  });

  final String id;
  final DateTime scheduledAt;
  final String text;
  final String spoilerText;
  final String visibility;
  final int mediaCount;

  factory ScheduledStatus.fromMastodonJson(Map<String, dynamic> json) {
    final params = json['params'] as Map<String, dynamic>? ?? const {};
    final attachments = json['media_attachments'] as List<dynamic>? ?? const [];
    return ScheduledStatus(
      id: '${json['id'] ?? ''}',
      scheduledAt:
          DateTime.tryParse(json['scheduled_at'] as String? ?? '') ??
          DateTime.now().toUtc(),
      text: params['text'] as String? ?? '',
      spoilerText: params['spoiler_text'] as String? ?? '',
      visibility: params['visibility'] as String? ?? 'public',
      mediaCount: attachments.length,
    );
  }
}

/// Instance announcement (`/api/v1/announcements`).
class ServerAnnouncement {
  const ServerAnnouncement({
    required this.id,
    required this.contentHtml,
    required this.publishedAt,
    this.updatedAt,
    this.read = false,
    this.allDay = false,
  });

  final String id;
  final String contentHtml;
  final DateTime publishedAt;
  final DateTime? updatedAt;
  final bool read;
  final bool allDay;

  ServerAnnouncement copyWith({bool? read}) {
    return ServerAnnouncement(
      id: id,
      contentHtml: contentHtml,
      publishedAt: publishedAt,
      updatedAt: updatedAt,
      read: read ?? this.read,
      allDay: allDay,
    );
  }

  factory ServerAnnouncement.fromMastodonJson(Map<String, dynamic> json) {
    return ServerAnnouncement(
      id: '${json['id'] ?? ''}',
      contentHtml: json['content'] as String? ?? '',
      publishedAt:
          DateTime.tryParse(json['published_at'] as String? ?? '') ??
          DateTime.now().toUtc(),
      updatedAt: json['updated_at'] is String
          ? DateTime.tryParse(json['updated_at'] as String)
          : null,
      read: json['read'] as bool? ?? false,
      allDay: json['all_day'] as bool? ?? false,
    );
  }
}

/// Trending hashtag (`/api/v1/trends/tags`).
class TrendingTag {
  const TrendingTag({
    required this.name,
    this.url = '',
    this.usesCount = 0,
    this.accountsCount = 0,
  });

  final String name;
  final String url;
  final int usesCount;
  final int accountsCount;

  factory TrendingTag.fromMastodonJson(Map<String, dynamic> json) {
    final history = json['history'] as List<dynamic>? ?? const [];
    var uses = 0;
    var accounts = 0;
    if (history.isNotEmpty && history.first is Map<String, dynamic>) {
      final today = history.first as Map<String, dynamic>;
      uses = int.tryParse('${today['uses'] ?? 0}') ?? 0;
      accounts = int.tryParse('${today['accounts'] ?? 0}') ?? 0;
    }
    return TrendingTag(
      name: json['name'] as String? ?? '',
      url: json['url'] as String? ?? '',
      usesCount: uses,
      accountsCount: accounts,
    );
  }
}

/// Trending link (`/api/v1/trends/links`).
class TrendingLink {
  const TrendingLink({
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

  factory TrendingLink.fromMastodonJson(Map<String, dynamic> json) {
    return TrendingLink(
      url: json['url'] as String? ?? '',
      title: json['title'] as String? ?? '',
      description: json['description'] as String? ?? '',
      providerName: json['provider_name'] as String? ?? '',
      imageUrl: json['image'] as String? ?? '',
    );
  }
}
