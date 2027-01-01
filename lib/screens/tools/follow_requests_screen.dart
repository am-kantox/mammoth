import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../models/account.dart';
import '../../models/status.dart';
import '../../services/mastodon_client.dart';
import '../../state/app_state.dart';
import '../../state/async_screen_state.dart';
import '../../theme/mammoth_theme.dart';
import '../../widgets/mobile_gestures.dart';
import '../../widgets/post_body.dart';
import '../profile_screen.dart';

class _FollowRequestEntry {
  const _FollowRequestEntry({required this.account, required this.requester});

  final Account account;
  final StatusAccount requester;
}

/// View and accept/reject incoming follow requests across all connected
/// Mastodon accounts.
class FollowRequestsScreen extends StatefulWidget {
  const FollowRequestsScreen({
    super.key,
    required this.appState,
    this.clientFactory,
  });

  final AppState appState;
  final MastodonClient Function(Account account)? clientFactory;

  @override
  State<FollowRequestsScreen> createState() => _FollowRequestsScreenState();
}

class _FollowRequestsScreenState extends State<FollowRequestsScreen>
    with AsyncScreenState<FollowRequestsScreen> {
  List<_FollowRequestEntry> _requests = const [];

  List<Account> get _mastodonAccounts => widget.appState.accounts
      .where((a) => a.kind == ServerKind.mastodon && !a.isReadOnly)
      .toList(growable: false);

  @override
  List<String> get trackedAccountIds =>
      _mastodonAccounts.map((a) => a.id).toList(growable: false);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Future<void> loadData() => _load();

  MastodonClient _clientFor(Account account) {
    if (widget.clientFactory != null) return widget.clientFactory!(account);
    return widget.appState.createMastodonClientFor(account);
  }

  Future<void> _load() async {
    final accounts = _mastodonAccounts;
    if (accounts.isEmpty) {
      setState(() {
        _requests = const [];
        loading = false;
      });
      return;
    }
    setState(() {
      loading = true;
      error = null;
    });

    final collected = <_FollowRequestEntry>[];
    final errors = <String>[];
    await Future.wait(
      accounts.map((account) async {
        final client = _clientFor(account);
        try {
          final list = await client.fetchFollowRequests();
          for (final req in list) {
            collected.add(
              _FollowRequestEntry(account: account, requester: req),
            );
          }
        } catch (e) {
          errors.add('${account.host}: $e');
        } finally {
          client.close();
        }
      }),
    );

    if (mounted) {
      setState(() {
        _requests = collected;
        error = AsyncScreenState.joinErrors(errors);
        loading = false;
      });
    }
  }

  Future<void> _respond(
    _FollowRequestEntry entry, {
    required bool accept,
  }) async {
    final client = _clientFor(entry.account);
    try {
      if (accept) {
        await client.authorizeFollowRequest(entry.requester.id);
      } else {
        await client.rejectFollowRequest(entry.requester.id);
      }
      if (mounted) {
        setState(() {
          _requests = _requests
              .where(
                (r) =>
                    !(r.account.id == entry.account.id &&
                        r.requester.id == entry.requester.id),
              )
              .toList(growable: false);
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Action failed: $e')));
      }
    } finally {
      client.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    final accounts = _mastodonAccounts;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.toolFollowRequests)),
      body: accounts.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  l10n.signInMastodonTool,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.textSecondary),
                ),
              ),
            )
          : Column(
              children: [
                if (loading) const LinearProgressIndicator(minHeight: 2),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            error!,
                            style: const TextStyle(color: Colors.redAccent),
                          ),
                        ),
                        TextButton(onPressed: _load, child: Text(l10n.retry)),
                      ],
                    ),
                  ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _load,
                    child: _requests.isEmpty && !loading
                        ? ListView(
                            children: [
                              const SizedBox(height: 80),
                              Center(
                                child: Text(
                                  l10n.noFollowRequestsYet,
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            itemCount: _requests.length,
                            separatorBuilder: (_, _) => const Divider(),
                            itemBuilder: (context, index) {
                              final entry = _requests[index];
                              final req = entry.requester;
                              return SwipeActionTile(
                                itemKey: ValueKey(
                                  'follow_req_${entry.account.id}_${req.id}',
                                ),
                                borderRadius: 0,
                                startAction: SwipeActionConfig(
                                  icon: Icons.check_rounded,
                                  color: palette.accent,
                                  label: l10n.accept,
                                ),
                                onStartAction: () =>
                                    _respond(entry, accept: true),
                                endAction: SwipeActionConfig(
                                  icon: Icons.close_rounded,
                                  color: Colors.redAccent,
                                  label: l10n.reject,
                                ),
                                onEndAction: () =>
                                    _respond(entry, accept: false),
                                child: ListTile(
                                  leading: AccountAvatar(
                                    name: req.effectiveName,
                                    imageUrl: req.avatarUrl,
                                    radius: 18,
                                  ),
                                  title: Text(
                                    req.effectiveName,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    accounts.length > 1
                                        ? '${req.handle} → ${entry.account.host}'
                                        : req.handle,
                                  ),
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => ProfileScreen(
                                        appState: widget.appState,
                                        viewerAccount: entry.account,
                                        initialAccount: req,
                                        clientFactory: widget.clientFactory,
                                      ),
                                    ),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: l10n.reject,
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          color: Colors.redAccent,
                                        ),
                                        onPressed: () =>
                                            _respond(entry, accept: false),
                                      ),
                                      IconButton(
                                        tooltip: l10n.accept,
                                        icon: Icon(
                                          Icons.check_rounded,
                                          color: palette.accent,
                                        ),
                                        onPressed: () =>
                                            _respond(entry, accept: true),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ),
              ],
            ),
    );
  }
}
