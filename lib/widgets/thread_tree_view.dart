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
    this.onReplyLongPress,
    this.onBoost,
    this.onBoostLongPress,
    this.onQuote,
    this.onFavourite,
    this.onFavouriteLongPress,
    this.onBookmark,
    this.onBookmarkLongPress,
    this.canEdit,
    this.onEdit,
    this.onShare,
    this.onLongPressStatus,
    this.onTranslate,
    this.onTranslatePickLanguage,
    this.translationService,
    this.onOpenUrl,
    this.onOpenProfile,
    this.onSelectStatus,
    this.onRefresh,
  });

  final ThreadTree tree;
  final bool sanitizeLinks;
  final String currentUserName;
  final String currentUserAvatar;
  final void Function(Status status)? onReply;
  final void Function(Status status)? onReplyLongPress;
  final void Function(Status status)? onBoost;
  final void Function(Status status)? onBoostLongPress;
  final void Function(Status status)? onQuote;
  final void Function(Status status)? onFavourite;
  final void Function(Status status)? onFavouriteLongPress;
  final void Function(Status status)? onBookmark;
  final void Function(Status status)? onBookmarkLongPress;
  final bool Function(Status status)? canEdit;
  final void Function(Status status)? onEdit;
  final void Function(Status status)? onShare;
  final void Function(Status status)? onLongPressStatus;
  final void Function(Status status)? onTranslate;
  final void Function(Status status)? onTranslatePickLanguage;
  final TranslationService? translationService;
  final void Function(String url)? onOpenUrl;
  final void Function(StatusAccount account)? onOpenProfile;
  final void Function(Status status)? onSelectStatus;
  final Future<void> Function()? onRefresh;

  @override
  State<ThreadTreeView> createState() => ThreadTreeViewState();
}

class ThreadTreeViewState extends State<ThreadTreeView> {
  final Set<String> _collapsedIds = <String>{};
  final ScrollController _scrollController = ScrollController();
  final Key _focalSliverKey = const ValueKey<String>('thread_focal_sliver');

  @override
  void didUpdateWidget(covariant ThreadTreeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tree.focalStatus.id != widget.tree.focalStatus.id &&
        _scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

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
    final ancestors = widget.tree.ancestors;

    // Using `center: _focalSliverKey` anchors the focal post at scroll offset 0
    // (exact top of the viewport). Ancestors above it grow in the negative
    // scroll direction, so loading ancestors asynchronously never shifts the
    // focal post out of view, and scrolling up reveals ancestors in order.
    final scrollView = CustomScrollView(
      controller: _scrollController,
      center: _focalSliverKey,
      slivers: [
        if (ancestors.isNotEmpty)
          SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              // Slivers before `center` grow upward from scroll offset 0, so
              // index 0 is the direct parent right above the focal post.
              final ancestor = ancestors[ancestors.length - 1 - index];
              return _AncestorTile(
                status: ancestor,
                sanitizeLinks: widget.sanitizeLinks,
                onTap: widget.onSelectStatus == null
                    ? null
                    : () => widget.onSelectStatus!(ancestor),
                onOpenUrl: widget.onOpenUrl,
                onOpenProfile: widget.onOpenProfile,
              );
            }, childCount: ancestors.length),
          ),
        SliverToBoxAdapter(
          key: _focalSliverKey,
          child: _FocalPostCard(
            key: const Key('thread_focal_post'),
            status: focal,
            sanitizeLinks: widget.sanitizeLinks,
            onReply: widget.onReply == null
                ? null
                : () => widget.onReply!(focal),
            onBoost: widget.onBoost == null
                ? null
                : () => widget.onBoost!(focal),
            onQuote: widget.onQuote == null
                ? null
                : () => widget.onQuote!(focal),
            onFavourite: widget.onFavourite == null
                ? null
                : () => widget.onFavourite!(focal),
            onBookmark: widget.onBookmark == null
                ? null
                : () => widget.onBookmark!(focal),
            onEdit:
                widget.onEdit != null && (widget.canEdit?.call(focal) ?? true)
                ? () => widget.onEdit!(focal)
                : null,
            onShare: widget.onShare == null
                ? null
                : () => widget.onShare!(focal),
            onTranslate: widget.onTranslate == null
                ? null
                : () => widget.onTranslate!(focal),
            onTranslatePickLanguage: widget.onTranslatePickLanguage == null
                ? null
                : () => widget.onTranslatePickLanguage!(focal),
            translationService: widget.translationService,
            onOpenUrl: widget.onOpenUrl,
            onOpenProfile: widget.onOpenProfile,
          ),
        ),
        if (visibleNodes.isNotEmpty)
          SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              final node = visibleNodes[index];
              final parentAuthor = node.parent?.status.account ?? focal.account;
              return ThreadPostTile(
                node: node,
                replyTargetAuthor: parentAuthor,
                isCollapsed: _collapsedIds.contains(node.status.id),
                sanitizeLinks: widget.sanitizeLinks,
                onToggleCollapse: () {
                  MammothHaptics.medium();
                  toggleCollapse(node.status.id);
                },
                onTapStatus: widget.onSelectStatus == null
                    ? null
                    : () => widget.onSelectStatus!(node.status),
                onLongPressStatus: node.hasChildren
                    ? () => toggleCollapse(node.status.id)
                    : () {
                        if (widget.onLongPressStatus != null) {
                          widget.onLongPressStatus!(node.status);
                        } else {
                          showPostActionsSheet(
                            context: context,
                            status: node.status,
                            onOpenProfile: widget.onOpenProfile == null
                                ? null
                                : () => widget.onOpenProfile!(
                                    node.status.account,
                                  ),
                            onQuote: widget.onQuote == null
                                ? null
                                : () => widget.onQuote!(node.status),
                            onTranslate: widget.onTranslate == null
                                ? null
                                : () => widget.onTranslate!(node.status),
                            onEdit:
                                widget.onEdit != null &&
                                    (widget.canEdit?.call(node.status) ?? true)
                                ? () => widget.onEdit!(node.status)
                                : null,
                            onOpenUrl: widget.onOpenUrl,
                          );
                        }
                      },
                onReply: widget.onReply == null
                    ? null
                    : () => widget.onReply!(node.status),
                onReplyLongPress: widget.onReplyLongPress == null
                    ? null
                    : () => widget.onReplyLongPress!(node.status),
                onBoost: widget.onBoost == null
                    ? null
                    : () => widget.onBoost!(node.status),
                onBoostLongPress: widget.onBoostLongPress == null
                    ? null
                    : () => widget.onBoostLongPress!(node.status),
                onQuote: widget.onQuote == null
                    ? null
                    : () => widget.onQuote!(node.status),
                onFavourite: widget.onFavourite == null
                    ? null
                    : () => widget.onFavourite!(node.status),
                onFavouriteLongPress: widget.onFavouriteLongPress == null
                    ? null
                    : () => widget.onFavouriteLongPress!(node.status),
                onBookmark: widget.onBookmark == null
                    ? null
                    : () => widget.onBookmark!(node.status),
                onBookmarkLongPress: widget.onBookmarkLongPress == null
                    ? null
                    : () => widget.onBookmarkLongPress!(node.status),
                onEdit:
                    widget.onEdit != null &&
                        (widget.canEdit?.call(node.status) ?? true)
                    ? () => widget.onEdit!(node.status)
                    : null,
                onShare: widget.onShare == null
                    ? null
                    : () => widget.onShare!(node.status),
                onTranslate: widget.onTranslate == null
                    ? null
                    : () => widget.onTranslate!(node.status),
                onTranslatePickLanguage: widget.onTranslatePickLanguage == null
                    ? null
                    : () => widget.onTranslatePickLanguage!(node.status),
                translationService: widget.translationService,
                onOpenUrl: widget.onOpenUrl,
                onOpenProfile: widget.onOpenProfile,
              );
            }, childCount: visibleNodes.length),
          ),
        const SliverPadding(padding: EdgeInsets.only(bottom: 16)),
      ],
    );

    return Column(
      children: [
        Expanded(
          child: widget.onRefresh != null
              ? RefreshIndicator(
                  onRefresh: () {
                    MammothHaptics.selection();
                    return widget.onRefresh!();
                  },
                  child: scrollView,
                )
              : scrollView,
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
    this.onOpenProfile,
  });

  final Status status;
  final bool sanitizeLinks;
  final VoidCallback? onTap;
  final void Function(String url)? onOpenUrl;
  final void Function(StatusAccount account)? onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 44, bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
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
                      child: HandleNameText(
                        status.account.effectiveName,
                        emojis: status.account.emojis,
                        suffix: ' · ${formatRelativeTime(status.createdAt)}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: palette.textSecondary,
                        ),
                      ),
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
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 34,
              child: Column(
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
                  const SizedBox(height: 4),
                  Expanded(
                    child: Container(
                      width: MammothColors.threadRailWidth,
                      color: palette.railColorForDepth(0, isCurrentDepth: true),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FocalPostCard extends StatelessWidget {
  const _FocalPostCard({
    super.key,
    required this.status,
    required this.sanitizeLinks,
    this.onReply,
    this.onBoost,
    this.onQuote,
    this.onFavourite,
    this.onBookmark,
    this.onEdit,
    this.onShare,
    this.onTranslate,
    this.onTranslatePickLanguage,
    this.translationService,
    this.onOpenUrl,
    this.onOpenProfile,
  });

  final Status status;
  final bool sanitizeLinks;
  final VoidCallback? onReply;
  final VoidCallback? onBoost;
  final VoidCallback? onQuote;
  final VoidCallback? onFavourite;
  final VoidCallback? onBookmark;
  final VoidCallback? onEdit;
  final VoidCallback? onShare;
  final VoidCallback? onTranslate;
  final VoidCallback? onTranslatePickLanguage;
  final TranslationService? translationService;
  final void Function(String url)? onOpenUrl;
  final void Function(StatusAccount account)? onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);
    return Container(
      color: palette.surface,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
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
                    radius: 21,
                  ),
                ),
              ),
              const SizedBox(width: 10),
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
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: palette.textPrimary,
                          ),
                        ),
                        Text(
                          '${status.account.handle} · ${formatRelativeTime(status.createdAt)}${status.editedAt != null ? ' · ${AppLocalizations.of(context).editedLabel}' : ''}',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: palette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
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
            translationService: translationService,
            onPickTranslationLanguage: onTranslatePickLanguage,
          ),
          const SizedBox(height: 10),
          const Divider(),
          PostActionBar(
            status: status,
            onReply: onReply,
            onBoost: onBoost,
            onQuote: onQuote,
            onFavourite: onFavourite,
            onBookmark: onBookmark,
            onEdit: onEdit,
            onTranslate: onTranslate,
            onTranslatePickLanguage: onTranslatePickLanguage,
            isTranslated:
                translationService?.stateFor(status.id)?.hasOutput ?? false,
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
    final palette = MammothPalette.of(context);
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          border: Border(top: BorderSide(color: palette.border)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: palette.surfaceElevated,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: palette.border),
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
                    AppLocalizations.of(context).replyToAuthor(authorName),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      color: palette.textSecondary,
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
