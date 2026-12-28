import 'status.dart';
import 'thread_node.dart';

/// A visual slot inside a feed thread group: either a visible [ThreadNode] or
/// a collapsible/expandable range of hidden [ThreadNode]s (top, middle gap, or
/// bottom).
sealed class FeedThreadSlot {
  const FeedThreadSlot();
}

class FeedVisibleNodeSlot extends FeedThreadSlot {
  const FeedVisibleNodeSlot(this.node);

  final ThreadNode node;
}

enum ExpanderPosition { top, middle, bottom }

class FeedExpanderSlot extends FeedThreadSlot {
  const FeedExpanderSlot({
    required this.id,
    required this.position,
    required this.hiddenNodes,
  });

  final String id;
  final ExpanderPosition position;
  final List<ThreadNode> hiddenNodes;

  int get hiddenCount => hiddenNodes.length;
}

/// Represents either a standalone post or a thread slice in the main feed.
///
/// When two or more consecutive messages in the feed belong to the same thread
/// (same root status), they are merged into a single [FeedThreadGroup] with
/// those feed messages visible at their true nesting depth and expanders on
/// top, in gaps, and/or at the bottom for the rest of the thread.
class FeedThreadGroup {
  const FeedThreadGroup({
    required this.rootId,
    required this.rootStatus,
    required this.allNodes,
    required this.initialVisibleIds,
    this.unfetchedRepliesHint = false,
  });

  /// ActivityPub/Mastodon status ID of the thread's root post.
  final String rootId;

  /// Root status of this thread.
  final Status rootStatus;

  /// All known nodes in this thread in pre-order DFS tree order, where the
  /// root post has `depth == 0`, direct replies have `depth == 1`, etc.
  final List<ThreadNode> allNodes;

  /// IDs of the statuses that appeared in the main feed (initially visible).
  final Set<String> initialVisibleIds;

  /// True when a reply post's context hasn't finished loading yet.
  final bool unfetchedRepliesHint;

  bool get isThreaded => allNodes.length > 1 || rootStatus.inReplyToId != null;

  /// Builds the ordered list of visible nodes and top/middle/bottom expanders
  /// given the set of [expandedIds] (status IDs that the user has expanded
  /// inline in addition to [initialVisibleIds]).
  List<FeedThreadSlot> buildSlots(Set<String> expandedIds) {
    final visibleSet = <String>{...initialVisibleIds, ...expandedIds};
    final slots = <FeedThreadSlot>[];
    final pendingHidden = <ThreadNode>[];
    var seenAnyVisible = false;
    var gapIndex = 0;

    void flushHidden({required ExpanderPosition position}) {
      if (pendingHidden.isEmpty) return;
      slots.add(
        FeedExpanderSlot(
          id: '${rootId}_${position.name}_${gapIndex++}',
          position: position,
          hiddenNodes: List<ThreadNode>.unmodifiable(pendingHidden),
        ),
      );
      pendingHidden.clear();
    }

    for (final node in allNodes) {
      if (visibleSet.contains(node.status.id)) {
        flushHidden(
          position: seenAnyVisible
              ? ExpanderPosition.middle
              : ExpanderPosition.top,
        );
        slots.add(FeedVisibleNodeSlot(node));
        seenAnyVisible = true;
      } else {
        pendingHidden.add(node);
      }
    }

    // Any remaining hidden nodes after the last visible node form the bottom expander.
    flushHidden(position: ExpanderPosition.bottom);

    return slots;
  }
}

/// Builds a full DFS-ordered list of [ThreadNode]s rooted at [rootStatus]
/// (where `rootStatus` itself is at `depth == 0`, direct replies at `depth == 1`,
/// etc.).
List<ThreadNode> buildRootedThreadNodes({
  required Status rootStatus,
  required Iterable<Status> allStatuses,
}) {
  final descendants = <Status>[];
  for (final s in allStatuses) {
    if (s.id != rootStatus.id) {
      descendants.add(s);
    }
  }

  final tree = buildThreadTree(
    focalStatus: rootStatus,
    context: StatusContext(ancestors: const [], descendants: descendants),
  );

  final rootNode = ThreadNode(
    status: rootStatus,
    depth: 0,
    parent: null,
    showReplyContext: false,
  );

  ThreadNode shiftDepth(ThreadNode node, ThreadNode newParent) {
    final shifted = ThreadNode(
      status: node.status,
      depth: node.depth + 1,
      parent: newParent,
      showReplyContext: node.showReplyContext,
    );
    for (final child in node.children) {
      shifted.children.add(shiftDepth(child, shifted));
    }
    return shifted;
  }

  for (final child in tree.rootReplies) {
    rootNode.children.add(shiftDepth(child, rootNode));
  }

  final flat = <ThreadNode>[];
  void visit(ThreadNode node) {
    flat.add(node);
    for (final child in node.children) {
      visit(child);
    }
  }

  visit(rootNode);
  return flat;
}

/// Groups a feed [statuses] list using resolved [contextsByStatusId] into
/// [FeedThreadGroup]s:
/// - Each feed item is placed in its resolved thread at its true nesting depth.
/// - Consecutive feed items belonging to the same thread (same root status ID)
///   are collapsed into a single [FeedThreadGroup] with all those consecutive
///   feed items visible and expanders for hidden ancestors/gaps/descendants.
List<FeedThreadGroup> buildFeedThreadGroups({
  required List<Status> statuses,
  required Map<String, StatusContext> contextsByStatusId,
}) {
  final groups = <FeedThreadGroup>[];

  // Mutable accumulator for merging consecutive same-root feed entries.
  String? currentRootId;
  Status? currentRootStatus;
  Map<String, Status>? currentPool;
  Set<String>? currentVisibleIds;
  bool currentUnfetched = false;

  void flushCurrent() {
    if (currentRootId == null ||
        currentRootStatus == null ||
        currentPool == null ||
        currentVisibleIds == null) {
      return;
    }
    final allNodes = buildRootedThreadNodes(
      rootStatus: currentRootStatus!,
      allStatuses: currentPool!.values,
    );
    groups.add(
      FeedThreadGroup(
        rootId: currentRootId!,
        rootStatus: currentRootStatus!,
        allNodes: allNodes,
        initialVisibleIds: Set<String>.unmodifiable(currentVisibleIds!),
        unfetchedRepliesHint: currentUnfetched,
      ),
    );
    currentRootId = null;
    currentRootStatus = null;
    currentPool = null;
    currentVisibleIds = null;
    currentUnfetched = false;
  }

  for (final status in statuses) {
    final ctx = contextsByStatusId[status.id];
    final pool = <String, Status>{status.id: status};
    Status rootStatus = status;

    if (ctx != null) {
      for (final a in ctx.ancestors) {
        pool[a.id] = a;
      }
      for (final d in ctx.descendants) {
        pool[d.id] = d;
      }
      if (ctx.ancestors.isNotEmpty) {
        final sortedAncestors = List<Status>.from(ctx.ancestors)
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
        rootStatus = sortedAncestors.first;
      }
    }

    // Even before context arrives, if this status directly replies to the
    // previous group's root or any status already in currentPool (or vice
    // versa), merge them immediately!
    final belongsToCurrent =
        currentRootId != null &&
        (rootStatus.id == currentRootId ||
            (currentPool != null &&
                (currentPool!.containsKey(status.id) ||
                    (status.inReplyToId != null &&
                        currentPool!.containsKey(status.inReplyToId)) ||
                    currentPool!.values.any(
                      (s) => s.inReplyToId == status.id,
                    ))));

    if (belongsToCurrent) {
      currentPool!.addAll(pool);
      currentVisibleIds!.add(status.id);
      // If the newly merged status has an even older ancestor, update root.
      if (rootStatus.createdAt.isBefore(currentRootStatus!.createdAt) &&
          rootStatus.inReplyToId == null) {
        currentRootStatus = rootStatus;
        currentRootId = rootStatus.id;
      }
      currentUnfetched =
          currentUnfetched ||
          (ctx == null &&
              (status.inReplyToId != null || status.repliesCount > 0));
    } else {
      flushCurrent();
      currentRootId = rootStatus.id;
      currentRootStatus = rootStatus;
      currentPool = pool;
      currentVisibleIds = {status.id};
      currentUnfetched =
          ctx == null &&
          (status.inReplyToId != null || status.repliesCount > 0);
    }
  }

  flushCurrent();
  return groups;
}
