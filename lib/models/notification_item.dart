import '../core/html_text_parser.dart';
import 'account.dart';
import 'status.dart';

/// Represents a Mastodon / ActivityPub notification item.
class ActivityNotification {
  const ActivityNotification({
    required this.id,
    required this.type,
    required this.createdAt,
    required this.account,
    this.status,
    this.ownerAccount,
  });

  final String id;

  /// Mastodon notification type: `mention`, `reblog`, `favourite`, `follow`,
  /// `follow_request`, `poll`, `status`, `update`, etc.
  final String type;
  final DateTime createdAt;
  final StatusAccount account;
  final Status? status;

  /// The local signed-in account that received this notification.
  final Account? ownerAccount;

  /// Unique key scoped by owning account so IDs from different instances never collide.
  String get uniqueKey => '${ownerAccount?.id ?? ''}::$id';

  ActivityNotification copyWith({Account? ownerAccount}) {
    return ActivityNotification(
      id: id,
      type: type,
      createdAt: createdAt,
      account: account,
      status: status,
      ownerAccount: ownerAccount ?? this.ownerAccount,
    );
  }

  String get actionSummary {
    switch (type) {
      case 'mention':
        return 'mentioned you';
      case 'reblog':
        return 'boosted your post';
      case 'favourite':
        return 'favourited your post';
      case 'follow':
        return 'followed you';
      case 'follow_request':
        return 'requested to follow you';
      case 'poll':
        return 'poll has ended';
      case 'status':
        return 'posted a new status';
      case 'update':
        return 'edited a post';
      default:
        return type;
    }
  }

  /// Plain-text title suitable for OS Notification Center.
  String get osNotificationTitle => '${account.effectiveName} $actionSummary';

  /// Plain-text body suitable for OS Notification Center.
  String get osNotificationBody {
    if (status == null) return account.handle;
    final plain = htmlToPlainText(status!.contentHtml);
    if (plain.isEmpty) return account.handle;
    return plain.length > 160 ? '${plain.substring(0, 157)}…' : plain;
  }

  factory ActivityNotification.fromMastodonJson(Map<String, dynamic> json) {
    final statusJson = json['status'] as Map<String, dynamic>?;
    return ActivityNotification(
      id: '${json['id'] ?? ''}',
      type: json['type'] as String? ?? 'mention',
      createdAt:
          DateTime.tryParse(json['created_at'] as String? ?? '') ??
          DateTime.now().toUtc(),
      account: StatusAccount.fromMastodonJson(
        json['account'] as Map<String, dynamic>? ?? const {},
      ),
      status: statusJson != null ? Status.fromMastodonJson(statusJson) : null,
    );
  }
}

/// Compares two Mastodon snowflake/numeric IDs (or falls back to string compare).
/// Returns > 0 if [a] is newer than [b].
int compareActivityIds(String a, String b) {
  final ai = BigInt.tryParse(a);
  final bi = BigInt.tryParse(b);
  if (ai != null && bi != null) {
    return ai.compareTo(bi);
  }
  return a.compareTo(b);
}
