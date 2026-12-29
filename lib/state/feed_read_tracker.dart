import 'package:flutter/foundation.dart';

import '../models/feed_thread_group.dart';
import '../models/status.dart';
import '../services/storage_service.dart';

/// Canonical device-local key for a [Status] across accounts/instances.
String canonicalReadKeyForStatus(Status status) {
  if (status.uri.isNotEmpty) return status.uri;
  return '${status.account.acct}:${status.id}';
}

/// Canonical read keys representing all feed-level posts in a [FeedThreadGroup].
List<String> canonicalReadKeysForGroup(FeedThreadGroup group) {
  final keys = <String>[];
  for (final node in group.allNodes) {
    if (group.initialVisibleIds.contains(node.status.id)) {
      keys.add(canonicalReadKeyForStatus(node.status));
    }
  }
  if (keys.isEmpty) {
    keys.add(canonicalReadKeyForStatus(group.rootStatus));
  }
  return keys;
}

/// Formats a human-friendly "Read X ago" label for a collapsed read block.
String formatReadAgoLabel(DateTime readAt, {DateTime? now}) {
  final current = (now ?? DateTime.now().toUtc()).toUtc();
  final diff = current.difference(readAt.toUtc());
  if (diff.inSeconds < 60) return 'Read just now';
  if (diff.inMinutes < 60) {
    final m = diff.inMinutes;
    return m == 1 ? 'Read 1 minute ago' : 'Read $m minutes ago';
  }
  if (diff.inHours < 24) {
    final h = diff.inHours;
    return h == 1 ? 'Read 1 hour ago' : 'Read $h hours ago';
  }
  if (diff.inDays == 1) return 'Read yesterday';
  if (diff.inDays < 7) return 'Read ${diff.inDays} days ago';
  final weeks = diff.inDays ~/ 7;
  return weeks == 1 ? 'Read 1 week ago' : 'Read $weeks weeks ago';
}

/// Sealed feed display entry: either an individual active [FeedThreadGroup]
/// or a contiguous block of previously read groups collapsed under one banner.
sealed class FeedDisplayEntry {
  const FeedDisplayEntry();
}

class ActiveFeedGroupEntry extends FeedDisplayEntry {
  const ActiveFeedGroupEntry(this.group);

  final FeedThreadGroup group;
}

class CollapsedReadBlockEntry extends FeedDisplayEntry {
  const CollapsedReadBlockEntry({
    required this.blockKey,
    required this.groups,
    required this.readAt,
  });

  final String blockKey;
  final List<FeedThreadGroup> groups;
  final DateTime readAt;

  int get postCount =>
      groups.fold<int>(0, (sum, g) => sum + g.initialVisibleIds.length);
}

/// Tracks which posts have been read on this device, persists the state
/// locally, and collapses read items ONLY when the app transitions to
/// idle/background — guarded by [lastActiveAt] vs [lastCollapsedAt] so repeated
/// background/resume cycles with no new activity perform zero work.
class FeedReadTracker extends ChangeNotifier {
  FeedReadTracker({
    StorageService? storage,
    DateTime Function()? clock,
    this.maxStoredEntries = 1500,
  }) : _storage = storage ?? StorageService(),
       _clock = clock ?? (() => DateTime.now().toUtc());

  final StorageService _storage;
  final DateTime Function() _clock;
  final int maxStoredEntries;

  final Map<String, DateTime> _readAtByKey = {};
  DateTime? _lastActiveAt;
  DateTime? _lastCollapsedAt;
  bool _initialized = false;
  bool _dirty = false;

  bool get initialized => _initialized;
  DateTime? get lastActiveAt => _lastActiveAt;
  DateTime? get lastCollapsedAt => _lastCollapsedAt;
  int get trackedReadCount => _readAtByKey.length;

  /// Loads persisted read timestamps and collapse watermark from local storage.
  Future<void> init() async {
    if (_initialized) return;
    final raw = await _storage.loadFeedReadState();
    if (raw != null) {
      final lastActiveRaw = raw['lastActiveAt'] as String?;
      final lastCollapsedRaw = raw['lastCollapsedAt'] as String?;
      _lastActiveAt = lastActiveRaw != null
          ? DateTime.tryParse(lastActiveRaw)?.toUtc()
          : null;
      _lastCollapsedAt = lastCollapsedRaw != null
          ? DateTime.tryParse(lastCollapsedRaw)?.toUtc()
          : null;

      final entries = raw['readAt'] as Map<String, dynamic>?;
      if (entries != null) {
        for (final entry in entries.entries) {
          final ts = DateTime.tryParse('${entry.value}')?.toUtc();
          if (ts != null) {
            _readAtByKey[entry.key] = ts;
          }
        }
      }
      // On cold launch, if there was uncollapsed read activity from a previous
      // session, advance the collapse watermark so those read posts start
      // collapsed without extra disk writes unless needed.
      if (_lastActiveAt != null &&
          (_lastCollapsedAt == null ||
              _lastActiveAt!.isAfter(_lastCollapsedAt!))) {
        _lastCollapsedAt = _lastActiveAt;
        _dirty = true;
      }
    }
    _initialized = true;
    if (_dirty) {
      await _persistIfDirty();
    }
    notifyListeners();
  }

  /// Records that the given canonical status keys were read on this device.
  /// Does NOT trigger immediate collapsing (so posts never vanish while reading).
  bool markKeysRead(Iterable<String> keys) {
    final now = _clock().toUtc();
    var added = false;
    for (final key in keys) {
      if (key.isEmpty) continue;
      if (!_readAtByKey.containsKey(key)) {
        _readAtByKey[key] = now;
        added = true;
      }
    }
    if (added) {
      _lastActiveAt = now;
      _dirty = true;
      _pruneIfNeeded();
    }
    return added;
  }

  /// Marks all feed-level statuses in [group] as read on this device.
  bool markGroupRead(FeedThreadGroup group) =>
      markKeysRead(canonicalReadKeysForGroup(group));

  /// Returns when [group] was read (latest timestamp among its keys), or `null`
  /// if any feed-level status in [group] is still unread.
  DateTime? readAtForGroup(FeedThreadGroup group) {
    DateTime? latest;
    for (final key in canonicalReadKeysForGroup(group)) {
      final ts = _readAtByKey[key];
      if (ts == null) return null;
      if (latest == null || ts.isAfter(latest)) {
        latest = ts;
      }
    }
    return latest;
  }

  /// True iff [group] was read at or before [lastCollapsedAt], meaning it
  /// should be collapsed into a "Read ... ago" block.
  bool isGroupCollapsed(FeedThreadGroup group) {
    final cutoff = _lastCollapsedAt;
    if (cutoff == null) return false;
    final readAt = readAtForGroup(group);
    if (readAt == null) return false;
    return !readAt.isAfter(cutoff);
  }

  /// Persists any pending read timestamps to local storage without collapsing
  /// currently visible posts (used when the phone locks / app pauses so the
  /// viewport stays completely untouched on unlock).
  Future<void> persistReadState() async {
    await _persistIfDirty();
  }

  /// Called when the app goes to background/inactive or when the user
  /// explicitly resets to the top of the feed.
  /// Runs AT MOST ONCE per active reading session: if no new read activity
  /// occurred since [lastCollapsedAt], returns `false` immediately with zero
  /// work and zero disk I/O.
  Future<bool> collapseIfIdle() async {
    final activeAt = _lastActiveAt;
    if (activeAt == null) return false;
    if (_lastCollapsedAt != null && !activeAt.isAfter(_lastCollapsedAt!)) {
      await _persistIfDirty();
      return false;
    }

    _lastCollapsedAt = _clock().toUtc();
    _dirty = true;
    await _persistIfDirty();
    notifyListeners();
    return true;
  }

  /// Builds the display list by folding contiguous runs of collapsed read
  /// [FeedThreadGroup]s into [CollapsedReadBlockEntry] items while keeping
  /// unread, newly-read (current session), or [pinnedStatusIds] (currently
  /// viewed / restored viewport) groups expanded.
  List<FeedDisplayEntry> buildDisplayEntries(
    List<FeedThreadGroup> groups, {
    Set<String> pinnedStatusIds = const {},
  }) {
    if (groups.isEmpty) return const [];

    final entries = <FeedDisplayEntry>[];
    final currentRun = <FeedThreadGroup>[];
    DateTime? runLatestReadAt;

    void flushRun() {
      if (currentRun.isEmpty) return;
      final first = currentRun.first;
      final last = currentRun.last;
      entries.add(
        CollapsedReadBlockEntry(
          blockKey: 'read_block_${first.rootId}_${last.rootId}',
          groups: List.unmodifiable(currentRun),
          readAt: runLatestReadAt ?? _lastCollapsedAt ?? _clock().toUtc(),
        ),
      );
      currentRun.clear();
      runLatestReadAt = null;
    }

    for (final group in groups) {
      final isPinned =
          pinnedStatusIds.isNotEmpty &&
          group.allNodes.any((n) => pinnedStatusIds.contains(n.status.id));
      if (!isPinned && isGroupCollapsed(group)) {
        final ts = readAtForGroup(group)!;
        currentRun.add(group);
        if (runLatestReadAt == null || ts.isAfter(runLatestReadAt!)) {
          runLatestReadAt = ts;
        }
      } else {
        flushRun();
        entries.add(ActiveFeedGroupEntry(group));
      }
    }
    flushRun();

    return entries;
  }

  void _pruneIfNeeded() {
    if (_readAtByKey.length <= maxStoredEntries) return;
    final sorted = _readAtByKey.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    _readAtByKey
      ..clear()
      ..addEntries(sorted.take(maxStoredEntries));
  }

  Future<void> _persistIfDirty() async {
    if (!_dirty) return;
    _dirty = false;
    await _storage.saveFeedReadState({
      'lastActiveAt': _lastActiveAt?.toIso8601String(),
      'lastCollapsedAt': _lastCollapsedAt?.toIso8601String(),
      'readAt': {
        for (final entry in _readAtByKey.entries)
          entry.key: entry.value.toIso8601String(),
      },
    });
  }
}
