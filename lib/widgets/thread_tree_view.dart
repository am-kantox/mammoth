import 'package:material_ui/material_ui.dart';

import '../core/time_formatter.dart';
import '../models/status.dart';
import '../models/thread_node.dart';
import '../theme/mammoth_theme.dart';
import 'post_body.dart';
import 'thread_post_tile.dart';

/// Complete interactive thread tree widget displaying:
/// 1. Ancestor chain leading to the focal post (with vertical connector line)
/// 2. Focal post with full action bar
/// 3. Nested, depth-colored, collapsible/expandable reply tree
/// 4. Sticky quick-reply bar at the bottom
class ThreadTreeView extends StatefulWidget {
  const ThreadTreeView({
    super.key,
    required this.tree,
    required this.sanitizeLinks,
    this.currentUserName = '',
    this.currentUserAvatar = '',
    this.onReply,
    this.onBoost,
    this.onFavourite,
    this.onBookmark,
    this.onShare,
    this.onOpenUrl,
    this.onSelectStatus,
    this.onRefresh,
  });

  final ThreadTree tree;
  final bool sanitizeLinks;
  final String currentUserName;
  final String currentUserAvatar;
  final void Function(Status status)? onReply;
  final void Function(Status status)? onBoost;
  final void Function(Status status)? onFavourite;
  final void Function(Status status)? onBookmark;
  final void Function(Status status)? onShare;
  final void Function(String url)? onOpenUrl;
  final void Function(Status status)? onSelectStatus;
  final Future<void> Function()? onRefresh;

  @override
  State<ThreadTreeView> createState() => ThreadTreeViewState();
}

class ThreadTreeViewState extends State<ThreadTreeView> {
  final Set<String> _collapsedIds = <String>{};

  void toggleCollapse(String statusId) {
    setState(() {
      if (!_collapsedIds.remove(statusId)) {
        _collapsedIds.add(statusId);
      }
    });
  }

  void collapseAll() {
    setState(() {
      _collapsedIds
        ..clear()
        ..addAll(widget.tree.allCollapsibleIds());
    });
  }

  void expandAll() {
    setState(() => _collapsedIds.clear());
  }

  bool get hasAnyCollapsed => _collapsedIds.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final visibleNodes = widget.tree.flattenVisible(_collapsedIds);
    final focal = widget.tree.focalStatus;

    final listView = ListView.builder(
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: widget.tree.ancestors.length + 1 + visibleNodes.length,
      itemBuilder: (context, index) {
        if (index < widget.tree.ancestors.length) {
          final ancestor = widget.tree.ancestors[index];
          return _AncestorTile(
            status: ancestor,
            sanitizeLinks: widget.sanitizeLinks,
            onTap: widget.onSelectStatus == null
                ? null
                : () => widget.onSelectStatus!(ancestor),
            onOpenUrl: widget.onOpenUrl,
          );
        }

        if (index == widget.tree.ancestors.length) {
          return _FocalPostCard(
            status: focal,
            sanitizeLinks: widget.sanitizeLinks,
            onReply:
                widget.onReply == null ? null : () => widget.onReply!(focal),
            onBoost:
                widget.onBoost == null ? null : () => widget.onBoost!(focal),
            onFavourite: widget.onFavourite == null
                ? null
                : () => widget.onFavourite!(focal),
            onBookmark: widget.onBookmark == null
                ? null
                : () => widget.onBookmark!(focal),
            onShare:
                widget.onShare == null ? null : () => widget.onShare!(focal),
            onOpenUrl: widget.onOpenUrl,
          );
        }

        final node = visibleNodes[index - widget.tree.ancestors.length - 1];
        final parentAuthor = node.parent?.status.account ?? focal.account;
        return ThreadPostTile(
          node: node,
          replyTargetAuthor: parentAuthor,
          isCollapsed: _collapsedIds.contains(node.status.id),
          sanitizeLinks: widget.sanitizeLinks,
          onToggleCollapse: () => toggleCollapse(node.status.id),
          onTapStatus: widget.onSelectStatus == null
              ? null
              : () => widget.onSelectStatus!(node.status),
          onReply: widget.onReply == null
              ? null
              : () => widget.onReply!(node.status),
          onBoost: widget.onBoost == null
              ? null
              : () => widget.onBoost!(node.status),
          onFavourite: widget.onFavourite == null
              ? null
              : () => widget.onFavourite!(node.status),
          onBookmark: widget.onBookmark == null
              ? null
              : () => widget.onBookmark!(node.status),
          onShare: widget.onShare == null
              ? null
              : () => widget.onShare!(node.status),
          onOpenUrl: widget.onOpenUrl,
        );
      },
    );

    return Column(
      children: [
        Expanded(
          child: widget.onRefresh != null
              ? RefreshIndicator(
                  onRefresh: widget.onRefresh!,
                  child: listView,
                )
              : listView,
        ),
        _StickyReplyBar(
          authorName: focal.account.effectiveName,
          currentUserName: widget.currentUserName,
          currentUserAvatar: widget.currentUserAvatar,
          onTap: widget.onReply == null ? null : () => widget.onReply!(focal),
        ),
      ],
    );
  }
}

class _AncestorTile extends StatelessWidget {
  const _AncestorTile({
    required this.status,
    required this.sanitizeLinks,
    this.onTap,
    this.onOpenUrl,
  });

  final Status status;
  final bool sanitizeLinks;
  final VoidCallback? onTap;
  final void Function(String url)? onOpenUrl;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Column(
                children: [
                  AccountAvatar(
                    name: status.account.effectiveName,
                    imageUrl: status.account.avatarUrl,
                    radius: 17,
                  ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: Container(
                      width: 2,
                      color: MammothColors.border,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${status.account.effectiveName} · ${formatRelativeTime(status.createdAt)}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: MammothColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      PostBody(
                        status: status,
                        sanitizeLinks: sanitizeLinks,
                        onOpenUrl: onOpenUrl,
                        fontSize: 14,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FocalPostCard extends StatelessWidget {
  const _FocalPostCard({
    required this.status,
    required this.sanitizeLinks,
    this.onReply,
    this.onBoost,
    this.onFavourite,
    this.onBookmark,
    this.onShare,
    this.onOpenUrl,
  });

  final Status status;
  final bool sanitizeLinks;
  final VoidCallback? onReply;
  final VoidCallback? onBoost;
  final VoidCallback? onFavourite;
  final VoidCallback? onBookmark;
  final VoidCallback? onShare;
  final void Function(String url)? onOpenUrl;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: MammothColors.surface,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AccountAvatar(
                name: status.account.effectiveName,
                imageUrl: status.account.avatarUrl,
                radius: 21,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      status.account.effectiveName,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: MammothColors.textPrimary,
                      ),
                    ),
                    Text(
                      '${status.account.handle} · ${formatRelativeTime(status.createdAt)}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: MammothColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          PostBody(
            status: status,
            sanitizeLinks: sanitizeLinks,
            onOpenUrl: onOpenUrl,
            fontSize: 15.5,
          ),
          const SizedBox(height: 10),
          const Divider(),
          PostActionBar(
            status: status,
            onReply: onReply,
            onBoost: onBoost,
            onFavourite: onFavourite,
            onBookmark: onBookmark,
            onShare: onShare,
          ),
          const Divider(),
        ],
      ),
    );
  }
}

class _StickyReplyBar extends StatelessWidget {
  const _StickyReplyBar({
    required this.authorName,
    required this.currentUserName,
    required this.currentUserAvatar,
    this.onTap,
  });

  final String authorName;
  final String currentUserName;
  final String currentUserAvatar;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        decoration: const BoxDecoration(
          color: MammothColors.surface,
          border: Border(top: BorderSide(color: MammothColors.border)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: MammothColors.surfaceElevated,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: MammothColors.border),
            ),
            child: Row(
              children: [
                AccountAvatar(
                  name: currentUserName.isNotEmpty ? currentUserName : 'Me',
                  imageUrl: currentUserAvatar,
                  radius: 13,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Reply to $authorName',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      color: MammothColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
