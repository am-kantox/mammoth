import 'status.dart';

/// A node in a reconstructed nested thread tree.
class ThreadNode {
  ThreadNode({
    required this.status,
    required this.depth,
    this.parent,
    List<ThreadNode>? children,
    this.showReplyContext = false,
  }) : children = children ?? <ThreadNode>[];

  final Status status;

  /// Nesting depth under the focal post (0 for direct replies to focal post).
  final int depth;

  /// Parent node (or `null` when replying directly to the focal post).
  final ThreadNode? parent;

  /// Chronologically ordered direct replies to this node.
  final List<ThreadNode> children;

  /// Whether to render the compact `↳ In reply to [avatar] Name` header above
  /// this node (matching the reference layout when starting a branch or
  /// replying to a non-immediately-preceding post).
  bool showReplyContext;

  bool get hasChildren => children.isNotEmpty;

  /// Total number of descendant replies under this node (recursive).
  int get totalDescendants {
    var count = 0;
    for (final child in children) {
      count += 1 + child.totalDescendants;
    }
    return count;
  }
}

/// Complete structured representation of a conversation thread.
class ThreadTree {
  const ThreadTree({
    required this.ancestors,
    required this.focalStatus,
    required this.rootReplies,
  });

  /// Chronological chain leading up to [focalStatus].
  final List<Status> ancestors;

  /// The primary post being inspected.
  final Status focalStatus;

  /// Direct replies to [focalStatus] (plus any orphan descendants whose parent
  /// wasn't returned by the server), each carrying its full nested subtree.
  final List<ThreadNode> rootReplies;

  /// Flattens the visible reply tree in pre-order DFS, respecting [collapsedIds].
  List<ThreadNode> flattenVisible(Set<String> collapsedIds) {
    final result = <ThreadNode>[];
    void visit(ThreadNode node) {
      result.add(node);
      if (!collapsedIds.contains(node.status.id)) {
        for (final child in node.children) {
          visit(child);
        }
      }
    }

    for (final root in rootReplies) {
      visit(root);
    }
    return result;
  }

  /// Collects all status IDs that have children (for "Collapse all").
  Set<String> allCollapsibleIds() {
    final ids = <String>{};
    void visit(ThreadNode node) {
      if (node.hasChildren) {
        ids.add(node.status.id);
        for (final child in node.children) {
          visit(child);
        }
      }
    }

    for (final root in rootReplies) {
      visit(root);
    }
    return ids;
  }
}

/// Reconstructs a proper nested [ThreadTree] from a [focalStatus] and its
/// Mastodon/ActivityPub [context] (`ancestors` + flat `descendants`).
///
/// Handles:
/// - Arbitrary nesting depth
/// - Chronological ordering within each sibling group
/// - Orphan descendants (attached safely at root depth so no reply is lost)
/// - Cycle prevention (malformed server data)
/// - `showReplyContext` markers: shown on top-level replies and whenever a
///   sibling branches off after an earlier sibling already had children (so
///   the reader immediately sees who is being replied to, just like the
///   reference screenshot).
ThreadTree buildThreadTree({
  required Status focalStatus,
  required StatusContext context,
}) {
  // Deduplicate and sort descendants chronologically.
  final byId = <String, Status>{focalStatus.id: focalStatus};
  final uniqueDescendants = <Status>[];
  for (final s in context.descendants) {
    if (s.id == focalStatus.id || byId.containsKey(s.id)) continue;
    byId[s.id] = s;
    uniqueDescendants.add(s);
  }
  uniqueDescendants.sort((a, b) => a.createdAt.compareTo(b.createdAt));

  // Group children by parent ID.
  final childrenByParent = <String, List<Status>>{};
  for (final s in uniqueDescendants) {
    final parentId = s.inReplyToId;
    final resolvedParent = (parentId != null && byId.containsKey(parentId))
        ? parentId
        : focalStatus.id;
    childrenByParent.putIfAbsent(resolvedParent, () => <Status>[]).add(s);
  }

  final visited = <String>{focalStatus.id};

  List<ThreadNode> buildChildren(
    String parentId,
    ThreadNode? parentNode,
    int depth,
  ) {
    final rawChildren = childrenByParent[parentId] ?? const <Status>[];
    final nodes = <ThreadNode>[];
    var previousHadSubtree = false;

    for (var i = 0; i < rawChildren.length; i++) {
      final status = rawChildren[i];
      if (!visited.add(status.id)) continue;

      final node = ThreadNode(
        status: status,
        depth: depth,
        parent: parentNode,
        // Show "In reply to <parent>" on direct replies to focal post OR
        // when branching after a previous sibling (or deeper subtree), matching
        // the visual hierarchy in the reference screenshot.
        showReplyContext:
            depth == 0 || (i > 0 && (previousHadSubtree || depth == 1)),
      );
      node.children.addAll(buildChildren(status.id, node, depth + 1));
      nodes.add(node);
      previousHadSubtree = node.hasChildren || previousHadSubtree;
    }
    return nodes;
  }

  final rootReplies = buildChildren(focalStatus.id, null, 0);

  // Sort ancestors chronologically (oldest first).
  final sortedAncestors = List<Status>.from(context.ancestors)
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  return ThreadTree(
    ancestors: sortedAncestors,
    focalStatus: focalStatus,
    rootReplies: rootReplies,
  );
}
