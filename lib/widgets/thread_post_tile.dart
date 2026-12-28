import 'package:material_ui/material_ui.dart';

import '../core/time_formatter.dart';
import '../models/status.dart';
import '../models/thread_node.dart';
import '../theme/mammoth_theme.dart';
import 'post_body.dart';

/// Renders a single reply node inside a nested thread, matching the reference
/// layout:
/// - Depth-colored vertical indentation rails on the left (tappable to collapse)
/// - Optional `↳ In reply to [avatar] Parent` context line
/// - Author header with collapse/expand chevron (`^` / `v`) when node has children
/// - Body + media + preview card
/// - Action bar (Reply, Boost, Favourite, Bookmark, Share)
/// - Collapsed summary pill (`+N hidden replies`) when collapsed
class ThreadPostTile extends StatelessWidget {
  const ThreadPostTile({
    super.key,
    required this.node,
    required this.replyTargetAuthor,
    required this.isCollapsed,
    required this.sanitizeLinks,
    required this.onToggleCollapse,
    this.onTapStatus,
    this.onReply,
    this.onBoost,
    this.onFavourite,
    this.onBookmark,
    this.onShare,
    this.onOpenUrl,
  });

  final ThreadNode node;
  final StatusAccount replyTargetAuthor;
  final bool isCollapsed;
  final bool sanitizeLinks;
  final VoidCallback onToggleCollapse;
  final VoidCallback? onTapStatus;
  final VoidCallback? onReply;
  final VoidCallback? onBoost;
  final VoidCallback? onFavourite;
  final VoidCallback? onBookmark;
  final VoidCallback? onShare;
  final void Function(String url)? onOpenUrl;

  /// Caps visible horizontal rails so very deep threads remain readable.
  static const int maxVisualDepth = 6;

  @override
  Widget build(BuildContext context) {
    final visualDepth = node.depth.clamp(0, maxVisualDepth);
    final status = node.status;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Depth-colored vertical rails on the left.
          for (var level = 0; level <= visualDepth; level++)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: node.hasChildren ? onToggleCollapse : null,
              child: Container(
                width: 12,
                alignment: Alignment.center,
                child: Container(
                  width: 2,
                  color: MammothColors.railColorForDepth(level)
                      .withValues(alpha: level == visualDepth ? 0.9 : 0.45),
                ),
              ),
            ),
          Expanded(
            child: InkWell(
              onTap: onTapStatus,
              child: Container(
                padding: const EdgeInsets.fromLTRB(8, 10, 12, 6),
                decoration: const BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: MammothColors.border,
                      width: 0.6,
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (node.showReplyContext) ...[
                      _ReplyContextRow(target: replyTargetAuthor),
                      const SizedBox(height: 6),
                    ],
                    _AuthorHeader(
                      status: status,
                      hasChildren: node.hasChildren,
                      isCollapsed: isCollapsed,
                      onToggleCollapse: onToggleCollapse,
                      onShare: onShare,
                    ),
                    const SizedBox(height: 6),
                    PostBody(
                      status: status,
                      sanitizeLinks: sanitizeLinks,
                      onOpenUrl: onOpenUrl,
                    ),
                    const SizedBox(height: 6),
                    PostActionBar(
                      status: status,
                      onReply: onReply,
                      onBoost: onBoost,
                      onFavourite: onFavourite,
                      onBookmark: onBookmark,
                      onShare: onShare,
                    ),
                    if (isCollapsed && node.hasChildren) ...[
                      const SizedBox(height: 4),
                      _CollapsedRepliesBanner(
                        hiddenCount: node.totalDescendants,
                        railColor: MammothColors.railColorForDepth(visualDepth),
                        onExpand: onToggleCollapse,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReplyContextRow extends StatelessWidget {
  const _ReplyContextRow({required this.target});

  final StatusAccount target;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(
          Icons.subdirectory_arrow_right_rounded,
          size: 14,
          color: MammothColors.textSecondary,
        ),
        const SizedBox(width: 4),
        const Text(
          'In reply to',
          style: TextStyle(
            fontSize: 12,
            color: MammothColors.textSecondary,
          ),
        ),
        const SizedBox(width: 6),
        AccountAvatar(
          name: target.effectiveName,
          imageUrl: target.avatarUrl,
          radius: 8,
        ),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            target.effectiveName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: MammothColors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

class _AuthorHeader extends StatelessWidget {
  const _AuthorHeader({
    required this.status,
    required this.hasChildren,
    required this.isCollapsed,
    required this.onToggleCollapse,
    this.onShare,
  });

  final Status status;
  final bool hasChildren;
  final bool isCollapsed;
  final VoidCallback onToggleCollapse;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        AccountAvatar(
          name: status.account.effectiveName,
          imageUrl: status.account.avatarUrl,
          radius: 17,
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                status.account.effectiveName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: MammothColors.textPrimary,
                ),
              ),
              Text(
                '${status.account.handle} · ${formatRelativeTime(status.createdAt)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  color: MammothColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        if (hasChildren)
          IconButton(
            key: Key('collapse_toggle_${status.id}'),
            tooltip: isCollapsed ? 'Expand replies' : 'Collapse replies',
            onPressed: onToggleCollapse,
            icon: Icon(
              isCollapsed
                  ? Icons.keyboard_arrow_down_rounded
                  : Icons.keyboard_arrow_up_rounded,
              size: 22,
              color: MammothColors.textSecondary,
            ),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          ),
        PopupMenuButton<String>(
          icon: const Icon(
            Icons.more_vert_rounded,
            size: 18,
            color: MammothColors.textSecondary,
          ),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 32),
          onSelected: (value) {
            if (value == 'share' && onShare != null) onShare!();
            if (value == 'collapse' && hasChildren) onToggleCollapse();
          },
          itemBuilder: (context) => [
            if (hasChildren)
              PopupMenuItem(
                value: 'collapse',
                child: Text(isCollapsed ? 'Expand branch' : 'Collapse branch'),
              ),
            const PopupMenuItem(
              value: 'share',
              child: Text('Copy clean link'),
            ),
          ],
        ),
      ],
    );
  }
}

class _CollapsedRepliesBanner extends StatelessWidget {
  const _CollapsedRepliesBanner({
    required this.hiddenCount,
    required this.railColor,
    required this.onExpand,
  });

  final int hiddenCount;
  final Color railColor;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final label = hiddenCount == 1
        ? '1 hidden reply — tap to expand'
        : '$hiddenCount hidden replies — tap to expand';
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onExpand,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: railColor.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: railColor.withValues(alpha: 0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.unfold_more_rounded, size: 16, color: railColor),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: railColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared 5-action bar (Reply, Boost, Favourite, Bookmark, Share).
class PostActionBar extends StatelessWidget {
  const PostActionBar({
    super.key,
    required this.status,
    this.onReply,
    this.onBoost,
    this.onFavourite,
    this.onBookmark,
    this.onShare,
  });

  final Status status;
  final VoidCallback? onReply;
  final VoidCallback? onBoost;
  final VoidCallback? onFavourite;
  final VoidCallback? onBookmark;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _ActionIconButton(
          icon: Icons.chat_bubble_outline_rounded,
          count: status.repliesCount,
          color: MammothColors.textSecondary,
          onTap: onReply,
        ),
        _ActionIconButton(
          icon: status.canBoost
              ? Icons.repeat_rounded
              : Icons.repeat_one_outlined,
          count: status.reblogsCount,
          color: !status.canBoost
              ? MammothColors.textSecondary.withValues(alpha: 0.35)
              : (status.reblogged
                  ? MammothColors.boost
                  : MammothColors.textSecondary),
          onTap: status.canBoost ? onBoost : null,
        ),
        _ActionIconButton(
          icon: status.favourited
              ? Icons.star_rounded
              : Icons.star_outline_rounded,
          count: status.favouritesCount,
          color: status.favourited
              ? MammothColors.star
              : MammothColors.textSecondary,
          onTap: onFavourite,
        ),
        _ActionIconButton(
          icon: status.bookmarked
              ? Icons.bookmark_rounded
              : Icons.bookmark_outline_rounded,
          color: status.bookmarked
              ? MammothColors.bookmark
              : MammothColors.textSecondary,
          onTap: onBookmark,
        ),
        _ActionIconButton(
          icon: Icons.ios_share_rounded,
          color: MammothColors.textSecondary,
          onTap: onShare,
        ),
      ],
    );
  }
}

class _ActionIconButton extends StatelessWidget {
  const _ActionIconButton({
    required this.icon,
    required this.color,
    this.count = 0,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final int count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 19, color: color),
            if (count > 0) ...[
              const SizedBox(width: 4),
              Text(
                '$count',
                style: TextStyle(fontSize: 12, color: color),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
