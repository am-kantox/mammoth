/// Formats compact relative timestamps for posts and replies.
String formatRelativeTime(DateTime dateTime, {DateTime? now}) {
  final reference = (now ?? DateTime.now()).toUtc();
  final diff = reference.difference(dateTime.toUtc());

  if (diff.isNegative || diff.inSeconds < 45) {
    return 'just now';
  }
  if (diff.inMinutes < 60) {
    return '${diff.inMinutes}m ago';
  }
  if (diff.inHours < 24) {
    return '${diff.inHours}h ago';
  }
  if (diff.inDays < 7) {
    return '${diff.inDays}d ago';
  }
  final weeks = diff.inDays ~/ 7;
  if (weeks < 5) {
    return '${weeks}w ago';
  }
  final months = diff.inDays ~/ 30;
  if (months < 12) {
    return '${months}mo ago';
  }
  final years = diff.inDays ~/ 365;
  return '${years}y ago';
}
