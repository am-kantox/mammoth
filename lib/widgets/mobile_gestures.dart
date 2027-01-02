import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/html_text_parser.dart';
import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../models/status.dart';
import '../theme/mammoth_theme.dart';
import 'handle_name_text.dart';
import 'post_body.dart';

/// Centralized, lightweight tactile feedback helpers for mobile interactions.
class MammothHaptics {
  const MammothHaptics._();

  /// Subtle impact for favourite, boost, bookmark, and swipe action triggers.
  static void light() {
    HapticFeedback.lightImpact();
  }

  /// Stronger impact for long-press shortcuts, branch collapse, and account cycling.
  static void medium() {
    HapticFeedback.mediumImpact();
  }

  /// Crisp tick for segmented pill switches, filter chips, and refresh snaps.
  static void selection() {
    HapticFeedback.selectionClick();
  }
}

/// Visual definition for a directional swipe action background.
class SwipeActionConfig {
  const SwipeActionConfig({
    required this.icon,
    required this.color,
    required this.label,
  });

  final IconData icon;
  final Color color;
  final String label;
}

/// Mobile swipe-to-act wrapper around [Dismissible].
///
/// When [dismissOnStart] / [dismissOnEnd] is `false` (default), the tile
/// bounces back after triggering its callback (ideal for Reply / Bookmark on
/// feed cards). When `true`, the tile animates out (ideal for Mark Read,
/// Remove Bookmark, Accept / Reject Follow Request, etc.).
class SwipeActionTile extends StatelessWidget {
  const SwipeActionTile({
    super.key,
    required this.itemKey,
    required this.child,
    this.startAction,
    this.endAction,
    this.onStartAction,
    this.onEndAction,
    this.dismissOnStart = false,
    this.dismissOnEnd = false,
    this.borderRadius = 12,
  });

  final Key itemKey;
  final Widget child;
  final SwipeActionConfig? startAction;
  final SwipeActionConfig? endAction;
  final Future<void> Function()? onStartAction;
  final Future<void> Function()? onEndAction;
  final bool dismissOnStart;
  final bool dismissOnEnd;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final hasStart = startAction != null && onStartAction != null;
    final hasEnd = endAction != null && onEndAction != null;
    if (!hasStart && !hasEnd) return child;

    final direction = hasStart && hasEnd
        ? DismissDirection.horizontal
        : (hasStart
              ? DismissDirection.startToEnd
              : DismissDirection.endToStart);

    return Dismissible(
      key: itemKey,
      direction: direction,
      dismissThresholds: const {
        DismissDirection.startToEnd: 0.28,
        DismissDirection.endToStart: 0.28,
      },
      background: hasStart
          ? _buildBackground(startAction!, Alignment.centerLeft)
          : const SizedBox.shrink(),
      secondaryBackground: hasEnd
          ? _buildBackground(endAction!, Alignment.centerRight)
          : const SizedBox.shrink(),
      confirmDismiss: (dir) async {
        MammothHaptics.light();
        if (dir == DismissDirection.startToEnd && onStartAction != null) {
          if (!dismissOnStart) {
            await onStartAction!();
            return false;
          }
          return true;
        }
        if (dir == DismissDirection.endToStart && onEndAction != null) {
          if (!dismissOnEnd) {
            await onEndAction!();
            return false;
          }
          return true;
        }
        return false;
      },
      onDismissed: (dir) {
        if (dir == DismissDirection.startToEnd && dismissOnStart) {
          onStartAction?.call();
        } else if (dir == DismissDirection.endToStart && dismissOnEnd) {
          onEndAction?.call();
        }
      },
      child: child,
    );
  }

  Widget _buildBackground(SwipeActionConfig config, Alignment alignment) {
    final isLeft = alignment == Alignment.centerLeft;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: config.color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      alignment: alignment,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!isLeft) ...[
            Text(
              config.label,
              style: TextStyle(
                color: config.color,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Icon(config.icon, color: config.color, size: 22),
          if (isLeft) ...[
            const SizedBox(width: 8),
            Text(
              config.label,
              style: TextStyle(
                color: config.color,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Thumb-friendly modal bottom sheet with drag handle and safe-area padding.
Future<T?> showMammothBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: isScrollControlled,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: builder,
  );
}

/// Displays a thumb-friendly bottom sheet of post actions (triggered by
/// long-pressing a post card or tapping Share).
Future<void> showPostActionsSheet({
  required BuildContext context,
  required Status status,
  VoidCallback? onOpenThread,
  VoidCallback? onOpenProfile,
  VoidCallback? onQuote,
  VoidCallback? onTranslate,
  VoidCallback? onEdit,
  void Function(String url)? onOpenUrl,
  String Function(String url)? sanitizeUrl,
}) {
  final l10n = AppLocalizations.of(context);
  final palette = MammothPalette.of(context);
  final rawUrl = status.url.isNotEmpty ? status.url : status.uri;
  final effectiveUrl = sanitizeUrl != null ? sanitizeUrl(rawUrl) : rawUrl;
  final plainText = htmlToPlainText(status.contentHtml).trim();

  return showMammothBottomSheet<void>(
    context: context,
    builder: (sheetCtx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    AccountAvatar(
                      name: status.account.effectiveName,
                      imageUrl: status.account.avatarUrl,
                      radius: 15,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          HandleNameText(
                            status.account.effectiveName,
                            emojis: status.account.emojis,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                          Text(
                            status.account.handle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: palette.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              if (plainText.isNotEmpty)
                ListTile(
                  key: const Key('post_sheet_copy_text'),
                  leading: const Icon(Icons.content_copy_rounded),
                  title: Text(l10n.copyText),
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: plainText));
                    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(l10n.copiedToClipboard)),
                      );
                    }
                  },
                ),
              if (effectiveUrl.isNotEmpty)
                ListTile(
                  key: const Key('post_sheet_copy_link'),
                  leading: const Icon(Icons.link_rounded),
                  title: Text(l10n.copyLink),
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: effectiveUrl));
                    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(l10n.copiedToClipboard)),
                      );
                    }
                  },
                ),
              if (effectiveUrl.isNotEmpty && onOpenUrl != null)
                ListTile(
                  key: const Key('post_sheet_open_browser'),
                  leading: const Icon(Icons.open_in_new_rounded),
                  title: Text(l10n.openInBrowser),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    onOpenUrl(effectiveUrl);
                  },
                ),
              if (onQuote != null && status.canQuote)
                ListTile(
                  key: const Key('post_sheet_quote'),
                  leading: const Icon(Icons.format_quote_rounded),
                  title: Text(l10n.quotePost),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    onQuote();
                  },
                ),
              if (onTranslate != null)
                ListTile(
                  key: const Key('post_sheet_translate'),
                  leading: const Icon(Icons.translate_rounded),
                  title: Text(l10n.translation),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    onTranslate();
                  },
                ),
              if (onOpenThread != null)
                ListTile(
                  key: const Key('post_sheet_view_thread'),
                  leading: const Icon(Icons.forum_outlined),
                  title: Text(l10n.viewThread),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    onOpenThread();
                  },
                ),
              if (onOpenProfile != null)
                ListTile(
                  key: const Key('post_sheet_open_profile'),
                  leading: const Icon(Icons.person_outline_rounded),
                  title: Text(status.account.handle),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    onOpenProfile();
                  },
                ),
              if (onEdit != null)
                ListTile(
                  key: const Key('post_sheet_edit'),
                  leading: const Icon(Icons.edit_outlined),
                  title: Text(l10n.editPost),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    onEdit();
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// Shows a compact bottom sheet to pick which connected account should perform
/// an action (Reply / Boost / Favourite / Bookmark), with an optional extra
/// shortcut (such as Quote post when long-pressing Boost).
Future<void> showAccountActionPickerSheet({
  required BuildContext context,
  required String title,
  required List<Account> accounts,
  required ValueChanged<Account> onSelectAccount,
  String? extraActionLabel,
  IconData? extraActionIcon,
  VoidCallback? onExtraAction,
}) {
  final palette = MammothPalette.of(context);
  return showMammothBottomSheet<void>(
    context: context,
    builder: (sheetCtx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (extraActionLabel != null && onExtraAction != null) ...[
                ListTile(
                  key: const Key('account_picker_extra_action'),
                  leading: Icon(
                    extraActionIcon ?? Icons.format_quote_rounded,
                    color: palette.accent,
                  ),
                  title: Text(
                    extraActionLabel,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    onExtraAction();
                  },
                ),
                const Divider(height: 1),
              ],
              for (final account in accounts)
                ListTile(
                  key: Key('account_picker_${account.id}'),
                  leading: AccountAvatar(
                    name: account.displayName.isNotEmpty
                        ? account.displayName
                        : account.username,
                    imageUrl: account.avatarUrl,
                    radius: 16,
                  ),
                  title: HandleNameText(
                    account.displayName.isNotEmpty
                        ? account.displayName
                        : account.username,
                    emojis: account.emojis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    account.fullHandle,
                    style: TextStyle(
                      fontSize: 12,
                      color: palette.textSecondary,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    onSelectAccount(account);
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// Wraps a post card/body with double-tap-to-favourite + animated heart burst.
class DoubleTapHeartOverlay extends StatefulWidget {
  const DoubleTapHeartOverlay({
    super.key,
    required this.child,
    this.onDoubleTap,
    this.onLongPress,
  });

  final Widget child;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onLongPress;

  @override
  State<DoubleTapHeartOverlay> createState() => _DoubleTapHeartOverlayState();
}

class _DoubleTapHeartOverlayState extends State<DoubleTapHeartOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 0.4,
        end: 1.25,
      ).chain(CurveTween(curve: Curves.easeOutBack)),
      weight: 45,
    ),
    TweenSequenceItem(tween: ConstantTween(1.1), weight: 25),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.1,
        end: 0.85,
      ).chain(CurveTween(curve: Curves.easeIn)),
      weight: 30,
    ),
  ]).animate(_controller);
  late final Animation<double> _opacity = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 0.95), weight: 25),
    TweenSequenceItem(tween: ConstantTween(0.95), weight: 40),
    TweenSequenceItem(tween: Tween(begin: 0.95, end: 0.0), weight: 35),
  ]).animate(_controller);

  DateTime? _lastTapAt;
  Offset? _lastTapPos;
  Offset? _pointerDownPos;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _triggerDoubleTap() {
    if (widget.onDoubleTap == null) return;
    MammothHaptics.light();
    widget.onDoubleTap!();
    _controller.forward(from: 0);
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointerDownPos = event.position;
  }

  void _onPointerUp(PointerUpEvent event) {
    if (widget.onDoubleTap == null) return;
    final down = _pointerDownPos;
    _pointerDownPos = null;
    if (down == null || (event.position - down).distance > 18) return;

    final now = DateTime.now();
    final prevAt = _lastTapAt;
    final prevPos = _lastTapPos;
    if (prevAt != null &&
        prevPos != null &&
        now.difference(prevAt).inMilliseconds <= 320 &&
        (event.position - prevPos).distance <= 36) {
      _lastTapAt = null;
      _lastTapPos = null;
      _triggerDoubleTap();
    } else {
      _lastTapAt = now;
      _lastTapPos = event.position;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);
    Widget content = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: widget.onDoubleTap != null ? _onPointerDown : null,
      onPointerUp: widget.onDoubleTap != null ? _onPointerUp : null,
      child: Stack(
        alignment: Alignment.center,
        children: [
          widget.child,
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                if (!_controller.isAnimating) return const SizedBox.shrink();
                return Opacity(
                  opacity: _opacity.value,
                  child: Transform.scale(
                    scale: _scale.value,
                    child: Icon(
                      Icons.favorite_rounded,
                      size: 64,
                      color: palette.star,
                      shadows: const [
                        Shadow(color: Colors.black54, blurRadius: 16),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
    if (widget.onLongPress != null) {
      content = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onLongPress: () {
          MammothHaptics.medium();
          widget.onLongPress!();
        },
        child: content,
      );
    }
    return content;
  }
}
