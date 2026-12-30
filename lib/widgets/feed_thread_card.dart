import 'package:material_ui/material_ui.dart';

import '../core/time_formatter.dart';
import '../l10n/app_localizations.dart';
import '../models/feed_thread_group.dart';
import '../models/status.dart';
import '../models/thread_node.dart';
import '../services/translation_service.dart';
import '../theme/mammoth_theme.dart';
import 'post_body.dart';
import 'thread_post_tile.dart';

/// Renders a [FeedThreadGroup] inside the main timeline feed:
/// - Standalone posts render cleanly at depth 0.
/// - Threaded posts (including consecutive feed posts merged from the same
///   thread) render at their true nesting depth with depth-colored vertical
///   rails plus interactive expanders on top, in gaps, and at the bottom.
class FeedThreadCard extends StatefulWidget {
  const FeedThreadCard({
    super.key,
    required this.group,
    required this.sanitizeLinks,
    required this.onOpenThread,
    this.showAccountRibbon = false,
    this.mainAccountId,
    this.onReply,
    this.onBoost,
    this.onQuote,
    this.onFavourite,
    this.onBookmark,
    this.canEdit,
    this.onEdit,
    this.onShare,
    this.onTranslate,
    this.onTranslatePickLanguage,
    this.translationService,
    this.onOpenUrl,
    this.onOpenProfile,
  });

  final FeedThreadGroup group;
  final bool sanitizeLinks;
  final bool showAccountRibbon;

  /// ID of the first/main account, which is rendered ribbonless.
  final String? mainAccountId;
  final void Function(Status status) onOpenThread;
  final void Function(Status status)? onReply;
  final void Function(Status status)? onBoost;
  final void Function(Status status)? onQuote;
  final void Function(Status status)? onFavourite;
  final void Function(Status status)? onBookmark;
  final bool Function(Status status)? canEdit;
  final void Function(Status status)? onEdit;
  final void Function(Status status)? onShare;
  final void Function(Status status)? onTranslate;
  final void Function(Status status)? onTranslatePickLanguage;
  final TranslationService? translationService;
  final void Function(String url)? onOpenUrl;
  final void Function(StatusAccount account)? onOpenProfile;

  @override
  State<FeedThreadCard> createState() => _FeedThreadCardState();
}

class _FeedThreadCardState extends State<FeedThreadCard> {
  final Set<String> _expandedIds = <String>{};

  void _expandSlot(FeedExpanderSlot slot) {
    setState(() {
      for (final node in slot.hiddenNodes) {
        _expandedIds.add(node.status.id);
      }
    });
  }

  void _collapseAllExtra() {
    setState(() => _expandedIds.clear());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    final slots = widget.group.buildSlots(_expandedIds);
    final isThreaded = widget.group.isThreaded;
    final ribbonAccounts = widget.showAccountRibbon
        ? widget.group.sourceAccounts
              .where((a) => a.id != widget.mainAccountId)
              .toList(growable: false)
        : const [];

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_expandedIds.isNotEmpty)
          Container(
            color: palette.surface,
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Row(
              children: [
                Icon(
                  Icons.account_tree_rounded,
                  size: 14,
                  color: palette.accent,
                ),
                const SizedBox(width: 6),
                Text(
                  l10n.expandedThread,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: palette.textSecondary,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  key: Key('collapse_feed_thread_${widget.group.rootId}'),
                  onPressed: _collapseAllExtra,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(Icons.unfold_less_rounded, size: 16),
                  label: Text(
                    l10n.collapse,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        for (var i = 0; i < slots.length; i++)
          switch (slots[i]) {
            FeedExpanderSlot expander => _ExpanderRow(
              slot: expander,
              onTap: () => _expandSlot(expander),
            ),
            FeedVisibleNodeSlot visible => _FeedNodeRow(
              node: visible.node,
              showDepthRails: isThreaded,
              previousVisibleNode: i > 0 && slots[i - 1] is FeedVisibleNodeSlot
                  ? (slots[i - 1] as FeedVisibleNodeSlot).node
                  : null,
              isFromFeed: widget.group.initialVisibleIds.contains(
                visible.node.status.id,
              ),
              sanitizeLinks: widget.sanitizeLinks,
              onTap: () => widget.onOpenThread(visible.node.status),
              onReply: widget.onReply == null
                  ? null
                  : () => widget.onReply!(visible.node.status),
              onBoost: widget.onBoost == null
                  ? null
                  : () => widget.onBoost!(visible.node.status),
              onQuote: widget.onQuote == null
                  ? null
                  : () => widget.onQuote!(visible.node.status),
              onFavourite: widget.onFavourite == null
                  ? null
                  : () => widget.onFavourite!(visible.node.status),
              onBookmark: widget.onBookmark == null
                  ? null
                  : () => widget.onBookmark!(visible.node.status),
              onEdit:
                  widget.onEdit != null &&
                      (widget.canEdit?.call(visible.node.status) ?? true)
                  ? () => widget.onEdit!(visible.node.status)
                  : null,
              onShare: widget.onShare == null
                  ? null
                  : () => widget.onShare!(visible.node.status),
              onTranslate: widget.onTranslate == null
                  ? null
                  : () => widget.onTranslate!(visible.node.status),
              onTranslatePickLanguage: widget.onTranslatePickLanguage == null
                  ? null
                  : () => widget.onTranslatePickLanguage!(visible.node.status),
              translationService: widget.translationService,
              onOpenUrl: widget.onOpenUrl,
              onOpenProfile: widget.onOpenProfile,
            ),
          },
      ],
    );

    if (ribbonAccounts.isEmpty) {
      return column;
    }

    final tooltipText = ribbonAccounts.map((a) => a.fullHandle).join(', ');
    return Stack(
      children: [
        column,
        Positioned(
          top: 0,
          right: 0,
          child: Tooltip(
            message: tooltipText,
            child: SizedBox(
              key: Key(
                'account_ribbon_${widget.group.rootId}_${ribbonAccounts.first.id}',
              ),
              width: 16,
              height: 16,
              child: CustomPaint(
                painter: _CornerRibbonPainter(
                  colors: [
                    for (final a in ribbonAccounts)
                      Color(a.ribbonColorValue).withValues(alpha: 0.78),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CornerRibbonPainter extends CustomPainter {
  const _CornerRibbonPainter({required this.colors});

  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (colors.isEmpty) return;
    final clipPath = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..close();

    canvas.save();
    canvas.clipPath(clipPath);
    final bandHeight = size.height / colors.length;
    for (var i = 0; i < colors.length; i++) {
      final paint = Paint()..color = colors[i];
      canvas.drawRect(
        Rect.fromLTWH(0, i * bandHeight, size.width, bandHeight + 0.5),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CornerRibbonPainter oldDelegate) =>
      oldDelegate.colors != colors;
}

class _ExpanderRow extends StatelessWidget {
  const _ExpanderRow({required this.slot, required this.onTap});

  final FeedExpanderSlot slot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final count = slot.hiddenCount;
    final IconData icon;
    final String label;

    switch (slot.position) {
      case ExpanderPosition.top:
        icon = Icons.keyboard_arrow_up_rounded;
        label = l10n.showEarlierMessages(count);
      case ExpanderPosition.middle:
        icon = Icons.unfold_more_rounded;
        label = l10n.showHiddenMessages(count);
      case ExpanderPosition.bottom:
        icon = Icons.keyboard_arrow_down_rounded;
        label = l10n.showMoreReplies(count);
    }

    final palette = MammothPalette.of(context);
    final minDepth = slot.hiddenNodes
        .map((n) => n.depth)
        .reduce((a, b) => a < b ? a : b)
        .clamp(0, ThreadPostTile.maxVisualDepth);

    return InkWell(
      key: Key('feed_expander_${slot.id}'),
      onTap: onTap,
      child: Container(
        color: palette.surface.withValues(alpha: 0.6),
        padding: const EdgeInsets.fromLTRB(
          MammothColors.threadRailLeftInset,
          7,
          12,
          7,
        ),
        child: Row(
          children: [
            for (var level = 0; level <= minDepth; level++)
              Container(
                width: MammothColors.threadRailWidth,
                height: 18,
                margin: const EdgeInsets.only(
                  right: MammothColors.threadRailGap,
                ),
                color: palette.railColorForDepth(level),
              ),
            const SizedBox(width: 5),
            Icon(icon, size: 17, color: palette.accent),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: palette.accent,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeedNodeRow extends StatelessWidget {
  const _FeedNodeRow({
    required this.node,
    required this.showDepthRails,
    required this.previousVisibleNode,
    required this.isFromFeed,
    required this.sanitizeLinks,
    required this.onTap,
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

  final ThreadNode node;
  final bool showDepthRails;
  final ThreadNode? previousVisibleNode;
  final bool isFromFeed;
  final bool sanitizeLinks;
  final VoidCallback onTap;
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
    final status = node.status;
    final visualDepth = node.depth.clamp(0, ThreadPostTile.maxVisualDepth);
    final showReplyContext =
        node.parent != null &&
        (previousVisibleNode == null ||
            previousVisibleNode!.status.id != node.parent!.status.id);

    final content = InkWell(
      onTap: onTap,
      child: Container(
        color: isFromFeed
            ? Colors.transparent
            : palette.surface.withValues(alpha: 0.45),
        padding: EdgeInsets.fromLTRB(showDepthRails ? 8 : 14, 10, 14, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (status.rebloggedBy != null) ...[
              Row(
                children: [
                  Icon(Icons.repeat_rounded, size: 14, color: palette.accent),
                  const SizedBox(width: 6),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onOpenProfile == null
                        ? null
                        : () => onOpenProfile!(status.rebloggedBy!),
                    child: MouseRegion(
                      cursor: onOpenProfile != null
                          ? SystemMouseCursors.click
                          : MouseCursor.defer,
                      child: Text(
                        AppLocalizations.of(context)
                            .boostedBy(status.rebloggedBy!.effectiveName),
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
            ],
            if (showReplyContext) ...[
              Row(
                children: [
                  Icon(
                    Icons.subdirectory_arrow_right_rounded,
                    size: 14,
                    color: palette.textSecondary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    AppLocalizations.of(context).inReplyTo,
                    style: TextStyle(
                      fontSize: 12,
                      color: palette.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onOpenProfile == null
                          ? null
                          : () => onOpenProfile!(node.parent!.status.account),
                      child: MouseRegion(
                        cursor: onOpenProfile != null
                            ? SystemMouseCursors.click
                            : MouseCursor.defer,
                        child: Row(
                          children: [
                            AccountAvatar(
                              name: node.parent!.status.account.effectiveName,
                              imageUrl: node.parent!.status.account.avatarUrl,
                              radius: 8,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                node.parent!.status.account.effectiveName,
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
              ),
              const SizedBox(height: 6),
            ],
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
                      radius: 17,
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
                          Text(
                            status.account.effectiveName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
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
              ],
            ),
            const SizedBox(height: 8),
            PostBody(
              status: status,
              sanitizeLinks: sanitizeLinks,
              onOpenUrl: onOpenUrl,
              translationService: translationService,
              onPickTranslationLanguage: onTranslatePickLanguage,
            ),
            const SizedBox(height: 6),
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
          ],
        ),
      ),
    );

    if (!showDepthRails) {
      return content;
    }

    final railsWidth = (visualDepth + 1) * MammothColors.threadRailStep;
    final railAreaWidth = MammothColors.threadRailLeftInset + railsWidth;

    return Stack(
      children: [
        Padding(
          padding: EdgeInsets.only(left: railAreaWidth),
          child: content,
        ),
        Positioned(
          left: MammothColors.threadRailLeftInset,
          top: 0,
          bottom: 0,
          width: railsWidth,
          child: IgnorePointer(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
  }
}
