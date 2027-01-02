import 'package:material_ui/material_ui.dart';

import '../core/time_formatter.dart';
import '../l10n/app_localizations.dart';
import '../models/status.dart';
import '../models/thread_node.dart';
import '../services/translation_service.dart';
import '../theme/mammoth_theme.dart';
import 'handle_name_text.dart';
import 'mobile_gestures.dart';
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
    this.onLongPressStatus,
    this.onReply,
    this.onReplyLongPress,
    this.onBoost,
    this.onBoostLongPress,
    this.onQuote,
    this.onFavourite,
    this.onFavouriteLongPress,
    this.onBookmark,
    this.onBookmarkLongPress,
    this.onEdit,
    this.onShare,
    this.onTranslate,
    this.onTranslatePickLanguage,
    this.translationService,
    this.onOpenUrl,
    this.onOpenProfile,
  });

  final ThreadNode node;
  final StatusAccount replyTargetAuthor;
  final bool isCollapsed;
  final bool sanitizeLinks;
  final VoidCallback onToggleCollapse;
  final VoidCallback? onTapStatus;
  final VoidCallback? onLongPressStatus;
  final VoidCallback? onReply;
  final VoidCallback? onReplyLongPress;
  final VoidCallback? onBoost;
  final VoidCallback? onBoostLongPress;
  final VoidCallback? onQuote;
  final VoidCallback? onFavourite;
  final VoidCallback? onFavouriteLongPress;
  final VoidCallback? onBookmark;
  final VoidCallback? onBookmarkLongPress;
  final VoidCallback? onEdit;
  final VoidCallback? onShare;
  final VoidCallback? onTranslate;
  final VoidCallback? onTranslatePickLanguage;
  final TranslationService? translationService;
  final void Function(String url)? onOpenUrl;
  final void Function(StatusAccount account)? onOpenProfile;

  /// Caps visible horizontal rails so very deep threads remain readable.
  static const int maxVisualDepth = 6;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    final visualDepth = node.depth.clamp(0, maxVisualDepth);
    final status = node.status;

    final railsWidth = (visualDepth + 1) * MammothColors.threadRailStep;
    final railAreaWidth = MammothColors.threadRailLeftInset + railsWidth;

    final effectiveLongPress =
        onLongPressStatus ?? (node.hasChildren ? onToggleCollapse : null);

    final tile = Stack(
      children: [
        Padding(
          padding: EdgeInsets.only(left: railAreaWidth),
          child: InkWell(
            onTap: onTapStatus,
            onLongPress: effectiveLongPress == null
                ? null
                : () {
                    MammothHaptics.medium();
                    effectiveLongPress();
                  },
            child: Container(
              padding: const EdgeInsets.fromLTRB(8, 10, 12, 6),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: palette.border, width: 0.6),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (node.showReplyContext) ...[
                    _ReplyContextRow(
                      target: replyTargetAuthor,
                      onOpenProfile: onOpenProfile,
                    ),
                    const SizedBox(height: 6),
                  ],
                  _AuthorHeader(
                    status: status,
                    hasChildren: node.hasChildren,
                    isCollapsed: isCollapsed,
                    onToggleCollapse: onToggleCollapse,
                    onEdit: onEdit,
                    onShare: onShare,
                    onOpenProfile: onOpenProfile,
                  ),
                  const SizedBox(height: 6),
                  DoubleTapHeartOverlay(
                    onDoubleTap: onFavourite,
                    child: PostBody(
                      status: status,
                      sanitizeLinks: sanitizeLinks,
                      onOpenUrl: onOpenUrl,
                      translationService: translationService,
                      onPickTranslationLanguage: onTranslatePickLanguage,
                    ),
                  ),
                  const SizedBox(height: 6),
                  PostActionBar(
                    status: status,
                    onReply: onReply,
                    onReplyLongPress: onReplyLongPress,
                    onBoost: onBoost,
                    onBoostLongPress: onBoostLongPress,
                    onQuote: onQuote,
                    onFavourite: onFavourite,
                    onFavouriteLongPress: onFavouriteLongPress,
                    onBookmark: onBookmark,
                    onBookmarkLongPress: onBookmarkLongPress,
                    onEdit: onEdit,
                    onTranslate: onTranslate,
                    onTranslatePickLanguage: onTranslatePickLanguage,
                    isTranslated:
                        translationService?.stateFor(status.id)?.hasOutput ??
                        false,
                    onShare: onShare,
                  ),
                  if (isCollapsed && node.hasChildren) ...[
                    const SizedBox(height: 4),
                    _CollapsedRepliesBanner(
                      hiddenCount: node.totalDescendants,
                      railColor: palette.collapsedBannerColor(visualDepth),
                      onExpand: onToggleCollapse,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: MammothColors.threadRailLeftInset,
          top: 0,
          bottom: 0,
          width: railsWidth,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: node.hasChildren ? onToggleCollapse : null,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Depth-colored vertical rails on the left.
                for (var level = 0; level <= visualDepth; level++)
                  Container(
                    width: MammothColors.threadRailWidth,
                    margin: const EdgeInsets.only(
                      right: MammothColors.threadRailGap,
                    ),
                    color: palette.railColorForDepth(
                      level,
                      isCurrentDepth: level == visualDepth,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );

    return SwipeActionTile(
      itemKey: ValueKey('thread_tile_${status.id}'),
      borderRadius: 0,
      startAction: onReply == null
          ? null
          : SwipeActionConfig(
              icon: Icons.reply_rounded,
              color: palette.accent,
              label: l10n.reply,
            ),
      onStartAction: onReply == null ? null : () async => onReply!(),
      endAction: onBookmark == null
          ? null
          : SwipeActionConfig(
              icon: status.bookmarked
                  ? Icons.bookmark_remove_outlined
                  : Icons.bookmark_add_outlined,
              color: palette.bookmark,
              label: l10n.bookmark,
            ),
      onEndAction: onBookmark == null ? null : () async => onBookmark!(),
      child: tile,
    );
  }
}

class _ReplyContextRow extends StatelessWidget {
  const _ReplyContextRow({required this.target, this.onOpenProfile});

  final StatusAccount target;
  final void Function(StatusAccount account)? onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);
    return Row(
      children: [
        Icon(
          Icons.subdirectory_arrow_right_rounded,
          size: 14,
          color: palette.textSecondary,
        ),
        const SizedBox(width: 4),
        Text(
          AppLocalizations.of(context).inReplyTo,
          style: TextStyle(fontSize: 12, color: palette.textSecondary),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onOpenProfile == null ? null : () => onOpenProfile!(target),
            child: MouseRegion(
              cursor: onOpenProfile != null
                  ? SystemMouseCursors.click
                  : MouseCursor.defer,
              child: Row(
                children: [
                  AccountAvatar(
                    name: target.effectiveName,
                    imageUrl: target.avatarUrl,
                    radius: 8,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: HandleNameText(
                      target.effectiveName,
                      emojis: target.emojis,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: palette.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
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
    this.onEdit,
    this.onShare,
    this.onOpenProfile,
  });

  final Status status;
  final bool hasChildren;
  final bool isCollapsed;
  final VoidCallback onToggleCollapse;
  final VoidCallback? onEdit;
  final VoidCallback? onShare;
  final void Function(StatusAccount account)? onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onOpenProfile == null
              ? null
              : () => onOpenProfile!(status.account),
          child: MouseRegion(
            cursor: onOpenProfile != null
                ? SystemMouseCursors.click
                : MouseCursor.defer,
            child: AccountAvatar(
              name: status.account.effectiveName,
              imageUrl: status.account.avatarUrl,
              radius: 17,
            ),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onOpenProfile == null
                ? null
                : () => onOpenProfile!(status.account),
            child: MouseRegion(
              cursor: onOpenProfile != null
                  ? SystemMouseCursors.click
                  : MouseCursor.defer,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HandleNameText(
                    status.account.effectiveName,
                    emojis: status.account.emojis,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: palette.textPrimary,
                    ),
                  ),
                  Text(
                    '${status.account.handle} · ${formatRelativeTime(status.createdAt)}${status.editedAt != null ? ' · ${AppLocalizations.of(context).editedLabel}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (hasChildren)
          IconButton(
            key: Key('collapse_toggle_${status.id}'),
            tooltip: isCollapsed
                ? AppLocalizations.of(context).expandReplies
                : AppLocalizations.of(context).collapseReplies,
            onPressed: onToggleCollapse,
            icon: Icon(
              isCollapsed
                  ? Icons.keyboard_arrow_down_rounded
                  : Icons.keyboard_arrow_up_rounded,
              size: 22,
              color: palette.textSecondary,
            ),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          ),
        PopupMenuButton<String>(
          icon: Icon(
            Icons.more_vert_rounded,
            size: 18,
            color: palette.textSecondary,
          ),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 32),
          onSelected: (value) {
            if (value == 'edit' && onEdit != null) onEdit!();
            if (value == 'share' && onShare != null) onShare!();
            if (value == 'collapse' && hasChildren) onToggleCollapse();
          },
          itemBuilder: (context) {
            final l10n = AppLocalizations.of(context);
            return [
              if (onEdit != null)
                PopupMenuItem(value: 'edit', child: Text(l10n.editPost)),
              if (hasChildren)
                PopupMenuItem(
                  value: 'collapse',
                  child: Text(
                    isCollapsed ? l10n.expandBranch : l10n.collapseBranch,
                  ),
                ),
              PopupMenuItem(value: 'share', child: Text(l10n.copyCleanLink)),
            ];
          },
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
    final label = AppLocalizations.of(context).hiddenRepliesBanner(hiddenCount);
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

/// Shared action bar (Reply, Boost, Quote, Favourite, Bookmark, Translate, Share).
class PostActionBar extends StatelessWidget {
  const PostActionBar({
    super.key,
    required this.status,
    this.onReply,
    this.onReplyLongPress,
    this.onBoost,
    this.onBoostLongPress,
    this.onQuote,
    this.onFavourite,
    this.onFavouriteLongPress,
    this.onBookmark,
    this.onBookmarkLongPress,
    this.onEdit,
    this.onTranslate,
    this.onTranslatePickLanguage,
    this.isTranslated = false,
    this.onShare,
  });

  final Status status;
  final VoidCallback? onReply;
  final VoidCallback? onReplyLongPress;
  final VoidCallback? onBoost;
  final VoidCallback? onBoostLongPress;
  final VoidCallback? onQuote;
  final VoidCallback? onFavourite;
  final VoidCallback? onFavouriteLongPress;
  final VoidCallback? onBookmark;
  final VoidCallback? onBookmarkLongPress;
  final VoidCallback? onEdit;
  final VoidCallback? onTranslate;
  final VoidCallback? onTranslatePickLanguage;
  final bool isTranslated;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);
    final effectiveBoostLongPress =
        onBoostLongPress ?? (status.canQuote ? onQuote : null);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _ActionIconButton(
          icon: Icons.chat_bubble_outline_rounded,
          count: status.repliesCount,
          color: palette.textSecondary,
          onTap: onReply,
          onLongPress: onReplyLongPress != null
              ? () {
                  MammothHaptics.medium();
                  onReplyLongPress!();
                }
              : null,
        ),
        _ActionIconButton(
          icon: status.canBoost
              ? Icons.repeat_rounded
              : Icons.repeat_one_outlined,
          count: status.reblogsCount,
          color: !status.canBoost
              ? palette.textSecondary.withValues(alpha: 0.35)
              : (status.reblogged ? palette.accent : palette.textSecondary),
          onTap: status.canBoost && onBoost != null
              ? () {
                  MammothHaptics.light();
                  onBoost!();
                }
              : null,
          onLongPress: effectiveBoostLongPress != null
              ? () {
                  MammothHaptics.medium();
                  effectiveBoostLongPress();
                }
              : null,
        ),
        if (onQuote != null && status.canQuote)
          Tooltip(
            message: AppLocalizations.of(context).quotePost,
            child: _ActionIconButton(
              key: Key('quote_button_${status.id}'),
              icon: Icons.format_quote_rounded,
              color: palette.textSecondary,
              onTap: onQuote,
            ),
          ),
        _ActionIconButton(
          icon: status.favourited
              ? Icons.favorite_rounded
              : Icons.favorite_outline_rounded,
          count: status.favouritesCount,
          color: status.favourited ? palette.star : palette.textSecondary,
          onTap: onFavourite != null
              ? () {
                  MammothHaptics.light();
                  onFavourite!();
                }
              : null,
          onLongPress: onFavouriteLongPress != null
              ? () {
                  MammothHaptics.medium();
                  onFavouriteLongPress!();
                }
              : null,
        ),
        _ActionIconButton(
          icon: status.bookmarked
              ? Icons.bookmark_rounded
              : Icons.bookmark_outline_rounded,
          color: status.bookmarked ? palette.bookmark : palette.textSecondary,
          onTap: onBookmark != null
              ? () {
                  MammothHaptics.light();
                  onBookmark!();
                }
              : null,
          onLongPress: onBookmarkLongPress != null
              ? () {
                  MammothHaptics.medium();
                  onBookmarkLongPress!();
                }
              : null,
        ),
        if (onEdit != null)
          Tooltip(
            message: AppLocalizations.of(context).editPost,
            child: _ActionIconButton(
              key: Key('edit_button_${status.id}'),
              icon: Icons.edit_outlined,
              color: palette.textSecondary,
              onTap: onEdit,
            ),
          ),
        if (onTranslate != null || onTranslatePickLanguage != null)
          Tooltip(
            message: AppLocalizations.of(context).translateTooltip,
            child: _ActionIconButton(
              key: Key('translate_button_${status.id}'),
              icon: Icons.translate_rounded,
              color: isTranslated ? palette.accent : palette.textSecondary,
              onTap: onTranslate ?? onTranslatePickLanguage,
              onLongPress: onTranslatePickLanguage != null
                  ? () {
                      MammothHaptics.medium();
                      onTranslatePickLanguage!();
                    }
                  : null,
            ),
          ),
        _ActionIconButton(
          icon: Icons.ios_share_rounded,
          color: palette.textSecondary,
          onTap: onShare,
        ),
      ],
    );
  }
}

class _ActionIconButton extends StatelessWidget {
  const _ActionIconButton({
    super.key,
    required this.icon,
    required this.color,
    this.count = 0,
    this.onTap,
    this.onLongPress,
  });

  final IconData icon;
  final Color color;
  final int count;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 19, color: color),
            if (count > 0) ...[
              const SizedBox(width: 4),
              Text('$count', style: TextStyle(fontSize: 12, color: color)),
            ] else
              // Reserve the scaled text line height when count == 0 so
              // transitioning 0 -> 1 never changes the action bar height.
              const Text('', style: TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
