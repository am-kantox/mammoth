import 'package:material_ui/material_ui.dart';

import '../models/account.dart';
import '../models/notification_item.dart';
import '../state/app_state.dart';
import '../state/notification_store.dart';
import '../theme/mammoth_theme.dart';
import '../widgets/account_switcher_sheet.dart';
import '../widgets/post_body.dart';
import 'add_account_screen.dart';
import 'amic_hub_screen.dart';
import 'compose_screen.dart';
import 'notifications_screen.dart';
import 'settings_screen.dart';
import 'thread_screen.dart';
import 'timeline_screen.dart';

/// Root multi-account application shell with Timeline, Threads, and Amic tabs.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.appState});

  final AppState appState;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tabIndex = 0;
  late final NotificationStore _notificationStore;

  @override
  void initState() {
    super.initState();
    _notificationStore = NotificationStore(appState: widget.appState)
      ..onNewNotificationsInApp = _onNewNotificationsArrived
      ..start();
  }

  @override
  void dispose() {
    _notificationStore.dispose();
    super.dispose();
  }

  void _onNewNotificationsArrived(List<ActivityNotification> items) {
    if (!mounted || items.isEmpty) return;
    final label = items.length == 1
        ? items.first.osNotificationTitle
        : '${items.length} new notifications';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(label),
        action: SnackBarAction(
          label: 'View',
          onPressed: () => setState(() => _tabIndex = 1),
        ),
      ),
    );
  }

  void _openAccountSwitcher() {
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => AccountSwitcherSheet(
        appState: widget.appState,
        onAddAccount: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => AddAccountScreen(appState: widget.appState),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openThreadByUrl() async {
    final controller = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Open ActivityPub thread'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            hintText: 'https://mastodon.social/@user/123456789',
          ),
          keyboardType: TextInputType.url,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Open'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (url == null || url.isEmpty) return;

    final client = widget.appState.createMastodonClient();
    try {
      final status = await client.resolveStatusUrl(url);
      if (!mounted) return;
      if (status == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not resolve status URL.')),
        );
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              ThreadScreen(appState: widget.appState, focalStatus: status),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to resolve thread: $e')));
      }
    } finally {
      client.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.appState, _notificationStore]),
      builder: (context, _) {
        final active = widget.appState.activeAccount;
        final unreadCount = _notificationStore.unreadCount;

        return Scaffold(
          appBar: AppBar(
            leadingWidth: 52,
            leading: Padding(
              padding: const EdgeInsets.only(left: 10),
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: _openAccountSwitcher,
                child: Center(
                  child: active != null
                      ? AccountAvatar(
                          name: active.displayName.isNotEmpty
                              ? active.displayName
                              : active.username,
                          imageUrl: active.avatarUrl,
                          radius: 17,
                        )
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(17),
                          child: Image.asset(
                            'stuff/logo.png',
                            width: 34,
                            height: 34,
                            fit: BoxFit.cover,
                          ),
                        ),
                ),
              ),
            ),
            title: InkWell(
              onTap: _openAccountSwitcher,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        active != null ? active.displayName : 'Mammoth',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
                    ],
                  ),
                  if (active != null)
                    Text(
                      active.isReadOnly
                          ? '${active.host} (browse)'
                          : active.fullHandle,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: MammothPalette.of(context).textSecondary,
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'Open thread by URL',
                icon: const Icon(Icons.link_rounded),
                onPressed: _openThreadByUrl,
              ),
              IconButton(
                tooltip: 'Settings',
                icon: const Icon(Icons.tune_rounded),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => SettingsScreen(appState: widget.appState),
                  ),
                ),
              ),
            ],
          ),
          body: IndexedStack(
            index: _tabIndex,
            children: [
              TimelineScreen(appState: widget.appState),
              NotificationsScreen(
                appState: widget.appState,
                store: _notificationStore,
              ),
              _ThreadsShowcaseTab(
                appState: widget.appState,
                onOpenByUrl: _openThreadByUrl,
              ),
              AmicHubScreen(appState: widget.appState),
            ],
          ),
          floatingActionButton: active != null && !active.isReadOnly
              ? FloatingActionButton(
                  tooltip: active.kind == ServerKind.amic
                      ? 'New Amic Note'
                      : 'New Post',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ComposeScreen(appState: widget.appState),
                    ),
                  ),
                  child: const Icon(Icons.edit_rounded),
                )
              : null,
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tabIndex,
            onDestinationSelected: (i) => setState(() => _tabIndex = i),
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: 'Timeline',
              ),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: unreadCount > 0,
                  label: Text('$unreadCount'),
                  child: const Icon(Icons.notifications_outlined),
                ),
                selectedIcon: Badge(
                  isLabelVisible: unreadCount > 0,
                  label: Text('$unreadCount'),
                  child: const Icon(Icons.notifications_rounded),
                ),
                label: 'Notifications',
              ),
              const NavigationDestination(
                icon: Icon(Icons.account_tree_outlined),
                selectedIcon: Icon(Icons.account_tree_rounded),
                label: 'Threads',
              ),
              const NavigationDestination(
                icon: Icon(Icons.hub_outlined),
                selectedIcon: Icon(Icons.hub_rounded),
                label: 'Amic',
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Embedded thread explorer tab showing the interactive collapsible sample
/// thread and quick "Open any thread URL" action.
class _ThreadsShowcaseTab extends StatelessWidget {
  const _ThreadsShowcaseTab({
    required this.appState,
    required this.onOpenByUrl,
  });

  final AppState appState;
  final VoidCallback onOpenByUrl;

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);
    final sample = AppState.buildSampleThread();
    return Column(
      children: [
        Container(
          color: palette.surfaceElevated,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(Icons.account_tree_rounded, size: 16, color: palette.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Tap ^/v or left rails to collapse/expand branches',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: palette.textSecondary,
                  ),
                ),
              ),
              TextButton(onPressed: onOpenByUrl, child: const Text('Open URL')),
            ],
          ),
        ),
        Expanded(
          child: ThreadScreen(
            appState: appState,
            focalStatus: sample.focal,
            initialContext: sample.context,
            isSample: true,
          ),
        ),
      ],
    );
  }
}
