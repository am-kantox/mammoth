import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../services/desktop_tray_service.dart';
import '../services/local_notification_service.dart';
import '../services/update_service.dart';
import '../state/app_state.dart';
import '../state/notification_store.dart';
import '../theme/mammoth_theme.dart';
import '../widgets/account_switcher_sheet.dart';
import '../widgets/post_body.dart';
import '../widgets/update_dialog.dart';
import 'add_account_screen.dart';
import 'amic_hub_screen.dart';
import 'compose_screen.dart';
import 'notifications_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'thread_screen.dart';
import 'timeline_screen.dart';
import 'tools_screen.dart';

/// Root multi-account application shell with Timeline, Notifications, Tools,
/// and Amic tabs.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.appState});

  final AppState appState;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _tabIndex = 0;
  final GlobalKey<TimelineScreenState> _timelineKey =
      GlobalKey<TimelineScreenState>();
  late final NotificationStore _notificationStore;
  late final UpdateService _updateService;
  bool _checkingForUpdate = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _updateService = UpdateService();
    final localNotifications = LocalNotificationService(
      onNotificationTap: (_) {
        DesktopTrayService.showWindow();
        if (mounted) {
          setState(() => _tabIndex = 1);
        }
      },
    );
    _notificationStore = NotificationStore(
      appState: widget.appState,
      localNotifications: localNotifications,
    )..start();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkForUpdatesIfDue();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notificationStore.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkForUpdatesIfDue();
      if (widget.appState.settings.notificationPollMinutes > 0) {
        _notificationStore.pollForNew();
      }
    }
  }

  Future<void> _checkForUpdatesIfDue() async {
    if (_checkingForUpdate) return;
    _checkingForUpdate = true;
    try {
      final update = await _updateService.checkForUpdate();
      if (update != null && mounted) {
        await showUpdateAvailableDialog(
          context,
          updateService: _updateService,
          update: update,
        );
      }
    } catch (_) {
      // Background update checks fail silently when offline.
    } finally {
      _checkingForUpdate = false;
    }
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
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.openActivityPubThread),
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
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text(l10n.open),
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
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.couldNotResolveUrl)));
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
        final l10n = AppLocalizations.of(context);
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
                          ? '${active.host} (${l10n.browse})'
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
              if (unreadCount > 0 && _tabIndex != 1)
                IconButton(
                  key: const Key('appbar_notification_bell'),
                  tooltip: l10n.newNotificationsCount(unreadCount),
                  icon: Badge(
                    label: Text('$unreadCount'),
                    child: Icon(
                      Icons.notifications_active_rounded,
                      size: 20,
                      color: MammothPalette.of(context).accent,
                    ),
                  ),
                  onPressed: () => setState(() => _tabIndex = 1),
                ),
              IconButton(
                key: const Key('appbar_search_button'),
                tooltip: l10n.search,
                icon: const Icon(Icons.search_rounded),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => SearchScreen(appState: widget.appState),
                  ),
                ),
              ),
              IconButton(
                tooltip: l10n.openThreadByUrl,
                icon: const Icon(Icons.link_rounded),
                onPressed: _openThreadByUrl,
              ),
              IconButton(
                tooltip: l10n.settings,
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
              TimelineScreen(key: _timelineKey, appState: widget.appState),
              NotificationsScreen(
                appState: widget.appState,
                store: _notificationStore,
              ),
              ToolsScreen(
                appState: widget.appState,
                onOpenByUrl: _openThreadByUrl,
              ),
              AmicHubScreen(appState: widget.appState),
            ],
          ),
          floatingActionButton: active != null && !active.isReadOnly
              ? FloatingActionButton(
                  tooltip: active.kind == ServerKind.amic
                      ? l10n.newAmicNote
                      : l10n.newPost,
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ComposeScreen(appState: widget.appState),
                    ),
                  ),
                  child: const Icon(Icons.edit_rounded),
                )
              : null,
          bottomNavigationBar: NavigationBar(
            height: 60,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
            selectedIndex: _tabIndex,
            onDestinationSelected: (i) {
              if (i == 0 && _tabIndex == 0) {
                _timelineKey.currentState?.handleHomeButtonPressed();
              } else {
                setState(() => _tabIndex = i);
              }
            },
            destinations: [
              NavigationDestination(
                key: const Key('nav_home'),
                icon: const Icon(Icons.home_outlined),
                selectedIcon: const Icon(Icons.home_rounded),
                label: l10n.tabTimeline,
                tooltip: l10n.tabTimeline,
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
                label: l10n.tabNotifications,
                tooltip: l10n.tabNotifications,
              ),
              NavigationDestination(
                icon: const Icon(Icons.handyman_outlined),
                selectedIcon: const Icon(Icons.handyman_rounded),
                label: l10n.tabTools,
                tooltip: l10n.tabTools,
              ),
              NavigationDestination(
                icon: const Icon(Icons.hub_outlined),
                selectedIcon: const Icon(Icons.hub_rounded),
                label: l10n.tabAmic,
                tooltip: l10n.tabAmic,
              ),
            ],
          ),
        );
      },
    );
  }
}
