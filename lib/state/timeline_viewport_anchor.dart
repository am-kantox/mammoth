import 'package:flutter/widgets.dart';

import '../services/storage_service.dart';
import 'feed_read_tracker.dart';

/// A viewport anchor: which feed entry the user is looking at, plus the set of
/// status IDs that entry represents and its pixel offset from the viewport top.
typedef ViewportAnchor = ({
  String entryKey,
  Set<String> statusIds,
  double offsetFromTop,
});

/// A persisted anchor, together with the storage slot it was read from and the
/// set of status IDs that were visible when it was saved.
typedef PendingRestoredAnchor = ({
  String anchorStorageKey,
  String entryKey,
  Set<String> statusIds,
  Set<String> visibleStatusIds,
  double offsetFromTop,
});

/// Owns the timeline's viewport-anchoring state and the pixel arithmetic that
/// keeps the currently viewed toot pinned across lock/unlock, metric changes,
/// cold restarts, new toots arriving, thread grouping, and status updates.
///
/// Extracted from `TimelineScreenState` so the anchoring logic can be reasoned
/// about (and unit-tested) without pumping a widget tree. The owner provides:
///  - [scrollController] and [listViewportKey] (the measured viewport box),
///  - [mountedEntries] (entry key -> mounted context + status IDs),
///  - [entryKeyOf] / [entryStatusIdsOf] to map between display entries and
///    their stable keys,
///  - [rebuildEntries] to obtain the current display-entry list.
class TimelineViewportAnchor {
  TimelineViewportAnchor({
    required this.scrollController,
    required this.listViewportKey,
    required this.mountedEntries,
    required this.entryKeyOf,
    required this.entryStatusIdsOf,
    required this.rebuildEntries,
    required this.isMounted,
    StorageService? storage,
  }) : _storage = storage ?? StorageService();

  final ScrollController scrollController;
  final GlobalKey listViewportKey;

  /// Entry key -> (entryKey, statusIds, context) for every mounted feed entry.
  /// Maintained by the owner through `EntryViewportReporter`.
  final Map<
    String,
    ({String entryKey, Set<String> statusIds, BuildContext context})
  >
  mountedEntries;

  final String Function(FeedDisplayEntry entry) entryKeyOf;
  final Set<String> Function(FeedDisplayEntry entry) entryStatusIdsOf;
  final List<FeedDisplayEntry> Function() rebuildEntries;

  /// Whether the owning State is still mounted.
  final bool Function() isMounted;

  final StorageService _storage;

  /// Bumped to force `CustomScrollView` to rebuild its center sliver when a
  /// stale child `layoutOffset` would otherwise be reused.
  int centerSliverEpoch = 0;

  Key get centerSliverKey =>
      ValueKey<String>('timeline_center_sliver_$centerSliverEpoch');

  String? anchorEntryKey;
  String? anchorStatusId;

  ViewportAnchor? lastKnownAnchor;
  ViewportAnchor? lockedLifecycleAnchor;
  PendingRestoredAnchor? pendingRestoredAnchor;
  Set<String> pinnedUncollapsedStatusIds = const {};

  bool isUserDragging = false;
  int userScrollGeneration = 0;
  ScrollHoldController? _activeAnchorHold;
  bool _activeAnchorHoldCanceled = false;

  /// Cancels any active scroll hold and clears stale drag state (e.g. when
  /// switching tabs or backgrounding the app mid-scroll).
  void cancelActiveHold() {
    isUserDragging = false;
    final hold = _activeAnchorHold;
    _activeAnchorHold = null;
    if (hold != null && !_activeAnchorHoldCanceled) {
      _activeAnchorHoldCanceled = true;
      hold.cancel();
    }
  }

  /// Clears the anchor and the "new posts above" counter state when the user
  /// jumps to the top of the feed.
  void resetForTopOfFeed() {
    cancelActiveHold();
    lockedLifecycleAnchor = null;
    lastKnownAnchor = null;
    pendingRestoredAnchor = null;
    pinnedUncollapsedStatusIds = const {};
    userScrollGeneration++;
    anchorEntryKey = null;
    anchorStatusId = null;
  }

  // ---------------------------------------------------------------------------
  // Persistence
  // ---------------------------------------------------------------------------

  Future<void> loadSavedAnchorFor(String storageKey) async {
    final raw = await _storage.loadTimelineViewportAnchor(storageKey);
    if (raw == null) {
      pendingRestoredAnchor = null;
      return;
    }
    final entryKey = raw['entryKey'] as String?;
    final rawIds = raw['statusIds'] as List<dynamic>?;
    final offset = (raw['offsetFromTop'] as num?)?.toDouble();
    if (entryKey == null || entryKey.isEmpty || offset == null) {
      pendingRestoredAnchor = null;
      return;
    }
    final statusIds =
        rawIds?.whereType<String>().where((s) => s.isNotEmpty).toSet() ??
        const <String>{};
    final rawVisibleIds = raw['visibleStatusIds'] as List<dynamic>?;
    final visibleStatusIds =
        rawVisibleIds?.whereType<String>().where((s) => s.isNotEmpty).toSet() ??
        statusIds;
    pendingRestoredAnchor = (
      anchorStorageKey: storageKey,
      entryKey: entryKey,
      statusIds: statusIds,
      visibleStatusIds: visibleStatusIds,
      offsetFromTop: offset,
    );
  }

  Set<String> captureVisibleStatusIds() {
    final viewportBox =
        listViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.attached || !viewportBox.hasSize) {
      return const <String>{};
    }
    final viewportTop = viewportBox.localToGlobal(Offset.zero).dy;
    final viewportBottom = viewportTop + viewportBox.size.height;

    final ids = <String>{};
    for (final mounted in mountedEntries.values.toList(growable: false)) {
      if (!mounted.context.mounted) continue;
      final box = mounted.context.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final top = box.localToGlobal(Offset.zero).dy;
      final bottom = top + box.size.height;
      if (bottom <= viewportTop + 2 || top >= viewportBottom) continue;
      ids.addAll(mounted.statusIds);
    }
    return ids;
  }

  Future<void> persistAnchor(String storageKey, ViewportAnchor anchor) async {
    final visibleIds = captureVisibleStatusIds();
    final combinedVisible = visibleIds.isNotEmpty
        ? visibleIds
        : anchor.statusIds;
    await _storage.saveTimelineViewportAnchor(storageKey, {
      'entryKey': anchor.entryKey,
      'statusIds': anchor.statusIds.toList(growable: false),
      'visibleStatusIds': combinedVisible.toList(growable: false),
      'offsetFromTop': anchor.offsetFromTop,
      'savedAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> clearSavedAnchor(String storageKey) async {
    await _storage.saveTimelineViewportAnchor(storageKey, null);
  }

  // ---------------------------------------------------------------------------
  // Capture / resolve
  // ---------------------------------------------------------------------------

  ViewportAnchor? capture() {
    final viewportBox =
        listViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.attached || !viewportBox.hasSize) {
      return null;
    }
    final viewportTop = viewportBox.localToGlobal(Offset.zero).dy;
    final viewportBottom = viewportTop + viewportBox.size.height;

    // Prefer the topmost entry whose top edge is inside (or barely above)
    // the viewport so that `-offsetFromTop <= 80` (well below RenderViewport's
    // 250px cacheExtent), avoiding RenderSliverList's stale-layoutOffset
    // scrollOffsetCorrection on tall posts. Fall back to the topmost
    // intersecting entry if a single giant post fills the entire viewport.
    ViewportAnchor? preferred;
    double? preferredTop;
    ViewportAnchor? fallback;
    double? fallbackTop;

    for (final mounted in mountedEntries.values.toList(growable: false)) {
      if (!mounted.context.mounted) continue;
      final box = mounted.context.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final top = box.localToGlobal(Offset.zero).dy;
      final bottom = top + box.size.height;
      // Only consider entries that intersect the visible viewport.
      if (bottom <= viewportTop + 2 || top >= viewportBottom) continue;

      final candidate = (
        entryKey: mounted.entryKey,
        statusIds: Set<String>.unmodifiable(mounted.statusIds),
        offsetFromTop: top - viewportTop,
      );

      if (fallbackTop == null || top < fallbackTop) {
        fallbackTop = top;
        fallback = candidate;
      }
      if (top >= viewportTop - 80 &&
          (preferredTop == null || top < preferredTop)) {
        preferredTop = top;
        preferred = candidate;
      }
    }
    final best = preferred ?? fallback;
    if (best != null) {
      lastKnownAnchor = best;
    }
    return best;
  }

  /// Resolves [captured] against [entries] (or the current entries) so we
  /// never shift the `center` sliver to a stale or missing key.
  ({String entryKey, String? statusId, int index, String? collapsedBlockKey})?
  resolveInEntries(
    ViewportAnchor captured, {
    List<FeedDisplayEntry>? entriesOverride,
  }) {
    final entries = entriesOverride ?? rebuildEntries();
    if (entries.isEmpty) return null;

    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      final k = entryKeyOf(e);
      if (k == captured.entryKey) {
        return (
          entryKey: k,
          statusId: captured.statusIds.isNotEmpty
              ? captured.statusIds.first
              : null,
          index: i,
          collapsedBlockKey: e is CollapsedReadBlockEntry ? e.blockKey : null,
        );
      }
    }
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      final ids = entryStatusIdsOf(e);
      for (final id in captured.statusIds) {
        if (ids.contains(id)) {
          return (
            entryKey: entryKeyOf(e),
            statusId: id,
            index: i,
            collapsedBlockKey: e is CollapsedReadBlockEntry ? e.blockKey : null,
          );
        }
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Pixel correction
  // ---------------------------------------------------------------------------

  double desiredScrollPixelsForAnchor(int anchorIndex, double offsetFromTop) {
    final raw = -offsetFromTop;
    if (anchorIndex == 0 && raw < 0.0) {
      return 0.0;
    }
    return raw;
  }

  void correctPixelsForAnchor(int anchorIndex, double offsetFromTop) {
    if (!scrollController.hasClients) return;
    final pos = scrollController.position;
    final desired = desiredScrollPixelsForAnchor(anchorIndex, offsetFromTop);

    // If a ballistic (or driven) scroll simulation is running in the old
    // center-sliver coordinate space, cancel it before shifting `pixels` so
    // its next tick cannot teleport the viewport back to the old coordinate.
    ScrollHoldController? hold;
    if (pos.isScrollingNotifier.value && !isUserDragging) {
      _activeAnchorHold = null;
      _activeAnchorHoldCanceled = false;
      hold = pos.hold(() => _activeAnchorHoldCanceled = true);
      _activeAnchorHold = hold;
    }

    pos.correctPixels(desired);

    if (hold != null) {
      final activeHold = hold;
      WidgetsBinding.instance.ensureVisualUpdate();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_activeAnchorHold == activeHold &&
            !_activeAnchorHoldCanceled &&
            isMounted() &&
            scrollController.hasClients) {
          _activeAnchorHold = null;
          activeHold.cancel();
        }
      });
    }
  }

  /// Post-frame revalidation pass that verifies the anchored entry sits at its
  /// exact pre-mutation pixel offset and corrects any drift > 0.5px.
  void scheduleRevalidation(
    ViewportAnchor captured, {
    int remainingPasses = 2,
    int? expectedUserScrollGeneration,
  }) {
    final scrollGen = expectedUserScrollGeneration ?? userScrollGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!isMounted() || !scrollController.hasClients) return;
      if (isUserDragging || userScrollGeneration != scrollGen) return;
      final viewportBox =
          listViewportKey.currentContext?.findRenderObject() as RenderBox?;
      if (viewportBox == null ||
          !viewportBox.attached ||
          !viewportBox.hasSize) {
        return;
      }
      final viewportTop = viewportBox.localToGlobal(Offset.zero).dy;

      var target = mountedEntries[captured.entryKey];
      if (target == null || !target.context.mounted) {
        for (final entry in mountedEntries.values) {
          if (!entry.context.mounted) continue;
          if (entry.statusIds.any(captured.statusIds.contains)) {
            target = entry;
            break;
          }
        }
      }
      if (target == null || !target.context.mounted) return;
      final box = target.context.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) return;

      final currentOffsetFromTop =
          box.localToGlobal(Offset.zero).dy - viewportTop;
      final delta = currentOffsetFromTop - captured.offsetFromTop;
      if (delta.abs() > 0.5) {
        final pos = scrollController.position;
        final nextPixels = (pos.pixels + delta).clamp(
          pos.minScrollExtent,
          pos.maxScrollExtent,
        );
        if ((nextPixels - pos.pixels).abs() > 0.5) {
          scrollController.jumpTo(nextPixels);
          if (remainingPasses > 1) {
            scheduleRevalidation(
              captured,
              remainingPasses: remainingPasses - 1,
              expectedUserScrollGeneration: scrollGen,
            );
          }
        }
      }
    });
  }

  /// Resolves the current viewport anchor index so items inserted or resized
  /// above the anchor grow upward in the negative sliver without shifting the
  /// toot the user is currently looking at.
  int anchorIndexIn(List<FeedDisplayEntry> displayEntries) {
    if (anchorEntryKey != null && displayEntries.isNotEmpty) {
      final exact = displayEntries.indexWhere(
        (e) => entryKeyOf(e) == anchorEntryKey,
      );
      if (exact >= 0) return exact;
      if (anchorStatusId != null) {
        final byStatus = displayEntries.indexWhere(
          (e) => entryStatusIdsOf(e).contains(anchorStatusId),
        );
        if (byStatus >= 0) return byStatus;
      }
    }
    return 0;
  }

  /// Applies a resolved anchor inside a caller-managed `setState`, bumping
  /// [centerSliverEpoch] when the anchor entry changed and the desired scroll
  /// offset exceeds the render viewport's cache extent.
  ///
  /// Returns `true` when the anchor entry actually changed.
  bool applyResolvedAnchor({
    required String entryKey,
    required String? statusId,
    required int index,
    required double offsetFromTop,
  }) {
    final anchorChanged = anchorEntryKey != entryKey;
    anchorEntryKey = entryKey;
    anchorStatusId = statusId;
    if (anchorChanged &&
        desiredScrollPixelsForAnchor(index, offsetFromTop) > 200.0) {
      // Avoid RenderSliverList reusing a child with stale layoutOffset
      // when the desired scroll offset exceeds cacheExtent.
      centerSliverEpoch++;
    }
    return anchorChanged;
  }
}
