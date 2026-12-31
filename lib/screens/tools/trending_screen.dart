import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/time_formatter.dart';
import '../../l10n/app_localizations.dart';
import '../../models/account.dart';
import '../../models/server_tools.dart';
import '../../models/status.dart';
import '../../services/mastodon_client.dart';
import '../../state/app_state.dart';
import '../../state/async_screen_state.dart';
import '../../theme/mammoth_theme.dart';
import '../../widgets/post_body.dart';
import '../profile_screen.dart';
import '../thread_screen.dart';
import 'hashtags_screen.dart';

/// Browse Trending Tags, Posts, and Links on your Mastodon instance(s).
class TrendingScreen extends StatefulWidget {
  const TrendingScreen({super.key, required this.appState, this.clientFactory});

  final AppState appState;
  final MastodonClient Function(Account account)? clientFactory;

  @override
  State<TrendingScreen> createState() => _TrendingScreenState();
}

class _TrendingScreenState extends State<TrendingScreen>
    with SingleTickerProviderStateMixin, AsyncScreenState<TrendingScreen> {
  late final TabController _tabController;
  Account? _selectedAccount;
  List<TrendingTag> _tags = const [];
  List<Status> _statuses = const [];
  List<TrendingLink> _links = const [];

  List<Account> get _mastodonAccounts => widget.appState.accounts
      .where((a) => a.kind == ServerKind.mastodon)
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
    if (active != null && active.kind == ServerKind.mastodon) {
      _selectedAccount = active;
    } else if (accounts.isNotEmpty) {
      _selectedAccount = accounts.first;
    }
    _loadAll();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  MastodonClient _client() {
    final account = _selectedAccount;
    if (account != null) {
      if (widget.clientFactory != null) return widget.clientFactory!(account);
      return widget.appState.createMastodonClientFor(account);
    }
    return widget.appState.createMastodonClient();
  }

  Future<void> _loadAll() async {
    setState(() {
      loading = true;
      error = null;
    });
    final client = _client();
    try {
      final results = await Future.wait([
        client.fetchTrendingTags().catchError((_) => <TrendingTag>[]),
        client.fetchTrendingStatuses().catchError((_) => <Status>[]),
        client.fetchTrendingLinks().catchError((_) => <TrendingLink>[]),
      ]);
      if (mounted) {
        setState(() {
          _tags = results[0] as List<TrendingTag>;
          _statuses = (results[1] as List<Status>)
              .where((s) => !s.isHiddenByFilter)
              .toList(growable: false);
          _links = results[2] as List<TrendingLink>;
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

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(widget.appState.maybeSanitizeUrl(url));
    if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    final accounts = _mastodonAccounts;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.toolTrending),
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(text: l10n.tags),
            Tab(text: l10n.posts),
            const Tab(text: 'Links'),
          ],
        ),
      ),
      body: Column(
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
                          acc.host,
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
                  TextButton(onPressed: _loadAll, child: Text(l10n.retry)),
                ],
              ),
            ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildTagsTab(palette),
                _buildStatusesTab(palette),
                _buildLinksTab(palette),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTagsTab(MammothPalette palette) {
    return RefreshIndicator(
      onRefresh: _loadAll,
      child: _tags.isEmpty && !loading
          ? ListView(
              children: [
                const SizedBox(height: 80),
                Center(
                  child: Text(
                    AppLocalizations.of(context).noTrendingTagsYet,
                    style: TextStyle(color: palette.textSecondary),
                  ),
                ),
              ],
            )
          : ListView.separated(
              itemCount: _tags.length,
              separatorBuilder: (_, _) => const Divider(),
              itemBuilder: (context, index) {
                final tag = _tags[index];
                return ListTile(
                  leading: Icon(
                    Icons.trending_up_rounded,
                    color: palette.accent,
                  ),
                  title: Text(
                    '#${tag.name}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${tag.usesCount} posts · ${tag.accountsCount} people today',
                    style: TextStyle(
                      fontSize: 12,
                      color: palette.textSecondary,
                    ),
                  ),
                  onTap: () {
                    final account = _selectedAccount;
                    if (account != null) {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => TagTimelineScreen(
                            appState: widget.appState,
                            account: account,
                            tag: tag.name,
                            clientFactory: widget.clientFactory,
                          ),
                        ),
                      );
                    }
                  },
                );
              },
            ),
    );
  }

  Widget _buildStatusesTab(MammothPalette palette) {
    return RefreshIndicator(
      onRefresh: _loadAll,
      child: _statuses.isEmpty && !loading
          ? ListView(
              children: [
                const SizedBox(height: 80),
                Center(
                  child: Text(
                    AppLocalizations.of(context).noTrendingPostsYet,
                    style: TextStyle(color: palette.textSecondary),
                  ),
                ),
              ],
            )
          : ListView.separated(
              itemCount: _statuses.length,
              separatorBuilder: (_, _) => const Divider(),
              itemBuilder: (context, index) {
                final status = _statuses[index];
                return InkWell(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ThreadScreen(
                        appState: widget.appState,
                        account: _selectedAccount,
                        focalStatus: status,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GestureDetector(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ProfileScreen(
                                appState: widget.appState,
                                viewerAccount: _selectedAccount,
                                initialAccount: status.account,
                                clientFactory: widget.clientFactory,
                              ),
                            ),
                          ),
                          child: Text(
                            '${status.account.effectiveName} · ${formatRelativeTime(status.createdAt)}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: palette.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        PostBody(
                          status: status,
                          sanitizeLinks: widget.appState.settings.sanitizeLinks,
                          onOpenUrl: _openUrl,
                          fontSize: 13.5,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  Widget _buildLinksTab(MammothPalette palette) {
    return RefreshIndicator(
      onRefresh: _loadAll,
      child: _links.isEmpty && !loading
          ? ListView(
              children: [
                const SizedBox(height: 80),
                Center(
                  child: Text(
                    AppLocalizations.of(context).noTrendingLinksYet,
                    style: TextStyle(color: palette.textSecondary),
                  ),
                ),
              ],
            )
          : ListView.separated(
              itemCount: _links.length,
              separatorBuilder: (_, _) => const Divider(),
              itemBuilder: (context, index) {
                final link = _links[index];
                return ListTile(
                  leading: Icon(Icons.link_rounded, color: palette.accent),
                  title: Text(
                    link.title.isNotEmpty ? link.title : link.url,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    link.providerName.isNotEmpty
                        ? '${link.providerName} · ${link.description}'
                        : link.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => _openUrl(link.url),
                );
              },
            ),
    );
  }
}
