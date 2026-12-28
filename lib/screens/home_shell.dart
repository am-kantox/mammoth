import 'package:material_ui/material_ui.dart';

import '../models/account.dart';
import '../state/app_state.dart';
import '../theme/mammoth_theme.dart';
import '../widgets/account_switcher_sheet.dart';
import '../widgets/post_body.dart';
import 'add_account_screen.dart';
import 'amic_hub_screen.dart';
import 'compose_screen.dart';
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
      listenable: widget.appState,
      builder: (context, _) {
        final active = widget.appState.activeAccount;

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
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: MammothColors.textSecondary,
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
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: 'Timeline',
              ),
              NavigationDestination(
                icon: Icon(Icons.account_tree_outlined),
                selectedIcon: Icon(Icons.account_tree_rounded),
                label: 'Threads',
              ),
              NavigationDestination(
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
    final sample = AppState.buildSampleThread();
    return Column(
      children: [
        Container(
          color: MammothColors.surfaceElevated,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              const Icon(
                Icons.account_tree_rounded,
                size: 16,
                color: MammothColors.link,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Tap ^/v or left rails to collapse/expand branches',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: MammothColors.textSecondary,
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
