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

/// Manage muted accounts, blocked accounts, and blocked domains across
/// connected Mastodon servers.
class ModerationScreen extends StatefulWidget {
  const ModerationScreen({
    super.key,
    required this.appState,
    this.clientFactory,
  });

  final AppState appState;
  final MastodonClient Function(Account account)? clientFactory;

  @override
  State<ModerationScreen> createState() => _ModerationScreenState();
}

class _ModerationScreenState extends State<ModerationScreen>
    with SingleTickerProviderStateMixin, AsyncScreenState<ModerationScreen> {
  late final TabController _tabController;
  final TextEditingController _domainController = TextEditingController();
  Account? _selectedAccount;
  List<StatusAccount> _mutes = const [];
  List<StatusAccount> _blocks = const [];
  List<String> _domains = const [];

  List<Account> get _mastodonAccounts => widget.appState.accounts
      .where((a) => a.kind == ServerKind.mastodon && !a.isReadOnly)
      .toList(growable: false);

  @override
  List<String> get trackedAccountIds =>
      _mastodonAccounts.map((a) => a.id).toList(growable: false);

  @override
  Future<void> loadData() => _loadAll();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    final accounts = _mastodonAccounts;
    final active = widget.appState.activeAccount;
    if (active != null &&
        active.kind == ServerKind.mastodon &&
        !active.isReadOnly) {
      _selectedAccount = active;
    } else if (accounts.isNotEmpty) {
      _selectedAccount = accounts.first;
    }
    _loadAll();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _domainController.dispose();
    super.dispose();
  }

  MastodonClient _clientFor(Account account) {
    if (widget.clientFactory != null) return widget.clientFactory!(account);
    return widget.appState.createMastodonClientFor(account);
  }

  Future<void> _loadAll() async {
    final account = _selectedAccount;
    if (account == null) {
      setState(() => loading = false);
      return;
    }
    setState(() {
      loading = true;
      error = null;
    });
    final client = _clientFor(account);
    try {
      final results = await Future.wait([
        client.fetchMutes().catchError((_) => <StatusAccount>[]),
        client.fetchBlocks().catchError((_) => <StatusAccount>[]),
        client.fetchDomainBlocks().catchError((_) => <String>[]),
      ]);
      if (mounted) {
        setState(() {
          _mutes = results[0] as List<StatusAccount>;
          _blocks = results[1] as List<StatusAccount>;
          _domains = results[2] as List<String>;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          loading = false;
        });
      }
    } finally {
      client.close();
    }
  }

  Future<void> _unmute(StatusAccount target) async {
    final account = _selectedAccount;
    if (account == null) return;
    final client = _clientFor(account);
    try {
      await client.unmuteAccount(target.id);
      if (mounted) {
        setState(
          () => _mutes = _mutes.where((a) => a.id != target.id).toList(),
        );
      }
    } finally {
      client.close();
    }
  }

  Future<void> _unblock(StatusAccount target) async {
    final account = _selectedAccount;
    if (account == null) return;
    final client = _clientFor(account);
    try {
      await client.unblockAccount(target.id);
      if (mounted) {
        setState(
          () => _blocks = _blocks.where((a) => a.id != target.id).toList(),
        );
      }
    } finally {
      client.close();
    }
  }

  Future<void> _blockDomain() async {
    final account = _selectedAccount;
    final domain = _domainController.text.trim().toLowerCase();
    if (account == null || domain.isEmpty) return;
    final client = _clientFor(account);
    try {
      await client.blockDomain(domain);
      if (mounted) {
        _domainController.clear();
        setState(() {
          if (!_domains.contains(domain)) _domains = [domain, ..._domains];
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not block domain: $e')));
      }
    } finally {
      client.close();
    }
  }

  Future<void> _unblockDomain(String domain) async {
    final account = _selectedAccount;
    if (account == null) return;
    final client = _clientFor(account);
    try {
      await client.unblockDomain(domain);
      if (mounted) {
        setState(() => _domains = _domains.where((d) => d != domain).toList());
      }
    } finally {
      client.close();
    }
  }

  void _openProfile(StatusAccount target) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          appState: widget.appState,
          viewerAccount: _selectedAccount,
          initialAccount: target,
          clientFactory: widget.clientFactory,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    final accounts = _mastodonAccounts;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.toolModeration),
        bottom: accounts.isEmpty
            ? null
            : TabBar(
                controller: _tabController,
                tabs: [
                  Tab(text: 'Muted (${_mutes.length})'),
                  Tab(text: 'Blocked (${_blocks.length})'),
                  Tab(text: 'Domains (${_domains.length})'),
                ],
              ),
      ),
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
                if (accounts.length > 1)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final acc in accounts)
                            ChoiceChip(
                              selected: acc.id == _selectedAccount?.id,
                              showCheckmark: false,
                              avatar: Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: Color(acc.ribbonColorValue),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              label: Text(
                                acc.fullHandle,
                                style: const TextStyle(fontSize: 12),
                              ),
                              onSelected: (_) {
                                setState(() => _selectedAccount = acc);
                                _loadAll();
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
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
                        TextButton(
                          onPressed: _loadAll,
                          child: Text(l10n.retry),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildAccountsList(
                        _mutes,
                        emptyText: l10n.noMutedAccountsYet,
                        actionLabel: 'Unmute',
                        onAction: _unmute,
                        palette: palette,
                      ),
                      _buildAccountsList(
                        _blocks,
                        emptyText: l10n.noBlockedAccountsYet,
                        actionLabel: 'Unblock',
                        onAction: _unblock,
                        palette: palette,
                      ),
                      _buildDomainsTab(palette),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildAccountsList(
    List<StatusAccount> items, {
    required String emptyText,
    required String actionLabel,
    required ValueChanged<StatusAccount> onAction,
    required MammothPalette palette,
  }) {
    return RefreshIndicator(
      onRefresh: _loadAll,
      child: items.isEmpty && !loading
          ? ListView(
              children: [
                const SizedBox(height: 80),
                Center(
                  child: Text(
                    emptyText,
                    style: TextStyle(color: palette.textSecondary),
                  ),
                ),
              ],
            )
          : ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, _) => const Divider(),
              itemBuilder: (context, index) {
                final acct = items[index];
                return SwipeActionTile(
                  itemKey: ValueKey('mod_${actionLabel}_${acct.id}'),
                  borderRadius: 0,
                  endAction: SwipeActionConfig(
                    icon: Icons.undo_rounded,
                    color: palette.accent,
                    label: actionLabel,
                  ),
                  onEndAction: () async => onAction(acct),
                  child: ListTile(
                    leading: AccountAvatar(
                      name: acct.effectiveName,
                      imageUrl: acct.avatarUrl,
                      radius: 18,
                    ),
                    title: Text(
                      acct.effectiveName,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(acct.handle),
                    onTap: () => _openProfile(acct),
                    trailing: OutlinedButton(
                      onPressed: () => onAction(acct),
                      child: Text(actionLabel),
                    ),
                  ),
                );
              },
            ),
    );
  }

  Widget _buildDomainsTab(MammothPalette palette) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('domain_block_input'),
                  controller: _domainController,
                  decoration: const InputDecoration(
                    hintText: 'example.social',
                    prefixIcon: Icon(Icons.dns_outlined, size: 18),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _blockDomain(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('domain_block_submit'),
                onPressed: _blockDomain,
                child: const Text('Block'),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadAll,
            child: _domains.isEmpty && !loading
                ? ListView(
                    children: [
                      const SizedBox(height: 80),
                      Center(
                        child: Text(
                          AppLocalizations.of(context).noBlockedDomainsYet,
                          style: TextStyle(color: palette.textSecondary),
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    itemCount: _domains.length,
                    separatorBuilder: (_, _) => const Divider(),
                    itemBuilder: (context, index) {
                      final domain = _domains[index];
                      final l10n = AppLocalizations.of(context);
                      return SwipeActionTile(
                        itemKey: ValueKey('mod_domain_$domain'),
                        borderRadius: 0,
                        endAction: SwipeActionConfig(
                          icon: Icons.undo_rounded,
                          color: palette.accent,
                          label: l10n.unblock,
                        ),
                        onEndAction: () => _unblockDomain(domain),
                        child: ListTile(
                          leading: const Icon(Icons.block_rounded, size: 18),
                          title: Text(domain),
                          trailing: TextButton(
                            onPressed: () => _unblockDomain(domain),
                            child: Text(l10n.unblock),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}
