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
import '../widgets/handle_name_text.dart';
import '../widgets/mobile_gestures.dart';
import '../widgets/post_body.dart';
import '../widgets/text_prompt_dialog.dart';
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
    showMammothBottomSheet<void>(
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

  void _cycleToNextAccount() {
    final accounts = widget.appState.accounts;
    if (accounts.length < 2) {
      _openAccountSwitcher();
      return;
    }
    MammothHaptics.medium();
    final activeId = widget.appState.activeAccount?.id;
    final idx = accounts.indexWhere((a) => a.id == activeId);
    final next = accounts[(idx + 1) % accounts.length];
    widget.appState.switchAccount(next.id);
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(l10n.switchedToAccount(next.fullHandle)),
        ),
      );
  }

  void _openQuickComposeSheet() {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    final writable = widget.appState.accounts
        .where((a) => !a.isReadOnly)
        .toList(growable: false);
    if (writable.isEmpty) return;
    MammothHaptics.medium();
    showMammothBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  l10n.quickCompose,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              ListTile(
                key: const Key('quick_compose_new_post'),
                leading: const Icon(Icons.edit_rounded),
                title: Text(l10n.newPost),
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ComposeScreen(appState: widget.appState),
                    ),
                  );
                },
              ),
              ListTile(
                key: const Key('quick_compose_dm'),
                leading: const Icon(Icons.lock_outline_rounded),
                title: Text(l10n.directMessage),
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ComposeScreen(
                        appState: widget.appState,
                        initialDirectRecipient: '',
                        initialEncryptDirect: true,
                      ),
                    ),
                  );
                },
              ),
              if (writable.length > 1) ...[
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  child: Text(
                    l10n.chooseAccount,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: palette.textSecondary,
                    ),
                  ),
                ),
                for (final acct in writable)
                  ListTile(
                    key: Key('quick_compose_account_${acct.id}'),
                    leading: AccountAvatar(
                      name: acct.displayName.isNotEmpty
                          ? acct.displayName
                          : acct.username,
                      imageUrl: acct.avatarUrl,
                      radius: 15,
                    ),
                    title: HandleNameText(
                      acct.displayName.isNotEmpty
                          ? acct.displayName
                          : acct.username,
                      emojis: acct.emojis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      acct.fullHandle,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: palette.textSecondary,
                      ),
                    ),
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ComposeScreen(
                            appState: widget.appState,
                            account: acct,
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openThreadByUrl() async {
    final l10n = AppLocalizations.of(context);
    final url = await showTextPromptDialog(
      context,
      title: l10n.openActivityPubThread,
      hintText: 'https://mastodon.social/@user/123456789',
      keyboardType: TextInputType.url,
      confirmLabel: l10n.open,
    );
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
                key: const Key('appbar_account_avatar'),
                borderRadius: BorderRadius.circular(24),
                onTap: _openAccountSwitcher,
                onLongPress: _cycleToNextAccount,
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
                      active != null
                          ? Flexible(
                              child: HandleNameText(
                                active.displayName,
                                emojis: active.emojis,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            )
                          : const Text(
                              'Mammoth',
                              style: TextStyle(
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
              TickerMode(
                enabled: _tabIndex == 0,
                child: TimelineScreen(
                  key: _timelineKey,
                  appState: widget.appState,
                  isTabActive: _tabIndex == 0,
                ),
              ),
              TickerMode(
                enabled: _tabIndex == 1,
                child: NotificationsScreen(
                  appState: widget.appState,
                  store: _notificationStore,
                ),
              ),
              TickerMode(
                enabled: _tabIndex == 2,
                child: ToolsScreen(
                  appState: widget.appState,
                  onOpenByUrl: _openThreadByUrl,
                ),
              ),
              TickerMode(
                enabled: _tabIndex == 3,
                child: AmicHubScreen(appState: widget.appState),
              ),
            ],
          ),
          floatingActionButton: active != null && !active.isReadOnly
              ? Semantics(
                  label: active.kind == ServerKind.amic
                      ? l10n.newAmicNote
                      : l10n.newPost,
                  button: true,
                  child: GestureDetector(
                    key: const Key('compose_fab_gesture'),
                    onLongPress: _openQuickComposeSheet,
                    child: FloatingActionButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              ComposeScreen(appState: widget.appState),
                        ),
                      ),
                      child: const Icon(Icons.edit_rounded),
                    ),
                  ),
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
                icon: GestureDetector(
                  onLongPress: () {
                    MammothHaptics.medium();
                    setState(() => _tabIndex = 0);
                    _timelineKey.currentState?.forceRefreshFromTop();
                  },
                  child: const Icon(Icons.home_outlined),
                ),
                selectedIcon: GestureDetector(
                  onLongPress: () {
                    MammothHaptics.medium();
                    _timelineKey.currentState?.forceRefreshFromTop();
                  },
                  child: const Icon(Icons.home_rounded),
                ),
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
