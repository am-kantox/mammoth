import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/time_formatter.dart';
import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../models/notification_item.dart';
import '../models/status.dart';
import '../state/app_state.dart';
import '../state/notification_store.dart';
import '../theme/mammoth_theme.dart';
import '../widgets/handle_name_text.dart';
import '../widgets/mobile_gestures.dart';
import '../widgets/post_body.dart';
import 'profile_screen.dart';
import 'thread_screen.dart';

/// Displays server notifications with an All / Unread switch, mark-all-read,
/// and direct tap-to-open-thread navigation.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({
    super.key,
    required this.appState,
    required this.store,
  });

  final AppState appState;
  final NotificationStore store;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  bool _unreadOnly = false;

  Future<void> _openUrl(String url) async {
    final clean = widget.appState.maybeSanitizeUrl(url);
    final uri = Uri.tryParse(clean);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _openProfile(Account? owner, StatusAccount target) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          appState: widget.appState,
          viewerAccount: owner,
          initialAccount: target,
        ),
      ),
    );
  }

  Future<void> _onTapNotification(ActivityNotification item) async {
    await widget.store.markReadUpTo(item.id, accountId: item.ownerAccount?.id);
    if (!mounted) return;
    if (item.status != null) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ThreadScreen(
            appState: widget.appState,
            account: item.ownerAccount,
            focalStatus: item.status!,
          ),
        ),
      );
    } else {
      _openProfile(item.ownerAccount, item.account);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.appState, widget.store]),
      builder: (context, _) {
        final l10n = AppLocalizations.of(context);
        final palette = MammothPalette.of(context);
        final notifAccounts = widget.store.notificationAccounts;

        if (notifAccounts.isEmpty) {
          final active = widget.appState.activeAccount;
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                active == null
                    ? l10n.signInForNotifications
                    : l10n.notificationsOnlySignedIn,
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.textSecondary),
              ),
            ),
          );
        }

        final mainAccountId = notifAccounts.first.id;
        final showAccountRibbon = notifAccounts.length > 1;
        final unreadCount = widget.store.unreadCount;
        final items = _unreadOnly
            ? widget.store.unreadNotifications
            : widget.store.notifications;

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: SegmentedButton<bool>(
                      key: const Key('notifications_filter_switch'),
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(value: false, label: Text(l10n.all)),
                        ButtonSegment(
                          value: true,
                          label: Text(
                            unreadCount > 0
                                ? '${l10n.unread} ($unreadCount)'
                                : l10n.unread,
                          ),
                        ),
                      ],
                      selected: {_unreadOnly},
                      onSelectionChanged: (set) {
                        MammothHaptics.selection();
                        setState(() => _unreadOnly = set.first);
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    key: const Key('notifications_mark_all_read'),
                    tooltip: l10n.markAllRead,
                    onPressed: unreadCount > 0
                        ? widget.store.markAllRead
                        : null,
                    icon: const Icon(Icons.done_all_rounded, size: 20),
                  ),
                ],
              ),
            ),
            if (widget.store.loading)
              const LinearProgressIndicator(minHeight: 2),
            if (widget.store.error != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.store.error!,
                        style: const TextStyle(color: Colors.redAccent),
                      ),
                    ),
                    TextButton(
                      onPressed: widget.store.refresh,
                      child: Text(l10n.retry),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () {
                  MammothHaptics.selection();
                  return widget.store.refresh();
                },
                child: items.isEmpty && !widget.store.loading
                    ? ListView(
                        children: [
                          const SizedBox(height: 80),
                          Center(
                            child: Text(
                              _unreadOnly
                                  ? l10n.noUnreadNotifications
                                  : l10n.noNotificationsYet,
                              style: TextStyle(color: palette.textSecondary),
                            ),
                          ),
                        ],
                      )
                    : ListView.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const Divider(),
                        itemBuilder: (context, index) {
                          final item = items[index];
                          final unread = widget.store.isUnread(item);
                          final tile = _NotificationTile(
                            item: item,
                            unread: unread,
                            showAccountRibbon:
                                showAccountRibbon &&
                                item.ownerAccount != null &&
                                item.ownerAccount!.id != mainAccountId,
                            sanitizeLinks:
                                widget.appState.settings.sanitizeLinks,
                            onTap: () => _onTapNotification(item),
                            onOpenUrl: _openUrl,
                            onOpenProfile: () =>
                                _openProfile(item.ownerAccount, item.account),
                          );
                          if (!unread) return tile;
                          return SwipeActionTile(
                            itemKey: ValueKey(
                              'notif_swipe_${item.ownerAccount?.id ?? ''}_${item.id}',
                            ),
                            borderRadius: 0,
                            startAction: SwipeActionConfig(
                              icon: Icons.done_rounded,
                              color: palette.accent,
                              label: l10n.markRead,
                            ),
                            onStartAction: () => widget.store.markReadUpTo(
                              item.id,
                              accountId: item.ownerAccount?.id,
                            ),
                            child: tile,
                          );
                        },
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({
    required this.item,
    required this.unread,
    required this.showAccountRibbon,
    required this.sanitizeLinks,
    required this.onTap,
    required this.onOpenUrl,
    required this.onOpenProfile,
  });

  final ActivityNotification item;
  final bool unread;
  final bool showAccountRibbon;
  final bool sanitizeLinks;
  final VoidCallback onTap;
  final void Function(String url) onOpenUrl;
  final VoidCallback onOpenProfile;

  IconData _typeIcon() {
    switch (item.type) {
      case 'mention':
        return Icons.alternate_email_rounded;
      case 'reblog':
        return Icons.repeat_rounded;
      case 'favourite':
        return Icons.favorite_rounded;
      case 'follow':
      case 'follow_request':
        return Icons.person_add_alt_1_rounded;
      case 'poll':
        return Icons.poll_outlined;
      default:
        return Icons.notifications_outlined;
    }
  }

  Color _typeColor(MammothPalette palette) {
    switch (item.type) {
      case 'favourite':
        return palette.star;
      case 'reblog':
      case 'mention':
        return palette.accent;
      case 'follow':
      case 'follow_request':
        return palette.bookmark;
      default:
        return palette.textSecondary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);

    final tile = InkWell(
      onTap: onTap,
      child: Container(
        color: unread
            ? palette.accent.withValues(alpha: 0.06)
            : Colors.transparent,
        padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Icon(_typeIcon(), size: 18, color: _typeColor(palette)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onOpenProfile,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: AccountAvatar(
                            name: item.account.effectiveName,
                            imageUrl: item.account.avatarUrl,
                            radius: 14,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: onOpenProfile,
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  ...buildHandleNameSpans(
                                    context,
                                    name: item.account.effectiveName,
                                    emojis: item.account.emojis,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  TextSpan(
                                    text: ' ${item.actionSummary}',
                                    style: TextStyle(
                                      color: palette.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        formatRelativeTime(item.createdAt),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: palette.textSecondary,
                        ),
                      ),
                      if (unread) ...[
                        const SizedBox(width: 6),
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: palette.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (item.status != null) ...[
                    const SizedBox(height: 8),
                    PostBody(
                      status: item.status!,
                      sanitizeLinks: sanitizeLinks,
                      onOpenUrl: onOpenUrl,
                      fontSize: 13.5,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );

    final owner = item.ownerAccount;
    if (!showAccountRibbon || owner == null) {
      return tile;
    }

    return Stack(
      children: [
        tile,
        Positioned(
          top: 0,
          right: 0,
          child: Tooltip(
            message: owner.fullHandle,
            child: SizedBox(
              key: Key('notif_ribbon_${item.id}_${owner.id}'),
              width: 16,
              height: 16,
              child: CustomPaint(
                painter: _NotificationCornerRibbonPainter(
                  color: Color(owner.ribbonColorValue).withValues(alpha: 0.78),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _NotificationCornerRibbonPainter extends CustomPainter {
  const _NotificationCornerRibbonPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _NotificationCornerRibbonPainter oldDelegate) =>
      oldDelegate.color != color;
}
