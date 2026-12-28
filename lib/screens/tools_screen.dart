import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/time_formatter.dart';
import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../models/status.dart';
import '../services/mastodon_client.dart';
import '../state/app_state.dart';
import '../theme/mammoth_theme.dart';
import '../widgets/post_body.dart';
import 'profile_screen.dart';
import 'thread_screen.dart';

class _BookmarkEntry {
  const _BookmarkEntry({required this.account, required this.status});

  final Account account;
  final Status status;
}

/// Power-user toolbox tab housing Bookmarks and Fediverse Search
/// (plus quick ActivityPub thread URL opening).
class ToolsScreen extends StatefulWidget {
  const ToolsScreen({
    super.key,
    required this.appState,
    this.onOpenByUrl,
    this.clientFactory,
  });

  final AppState appState;
  final VoidCallback? onOpenByUrl;
  final MastodonClient Function(Account account)? clientFactory;

  @override
  State<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends State<ToolsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();

  List<_BookmarkEntry> _bookmarks = const [];
  bool _loadingBookmarks = false;
  String? _bookmarksError;
  String _accountsSignature = '';

  String _searchScope = 'all';
  MastodonSearchResult? _searchResult;
  bool _searching = false;
  String? _searchError;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    widget.appState.addListener(_onAccountsChanged);
    _refreshBookmarksIfNeeded(force: true);
  }

  @override
  void dispose() {
    widget.appState.removeListener(_onAccountsChanged);
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<Account> get _signedInMastodonAccounts => widget.appState.accounts
      .where((a) => a.kind == ServerKind.mastodon && !a.isReadOnly)
      .toList(growable: false);

  MastodonClient _clientFor(Account account) {
    if (widget.clientFactory != null) return widget.clientFactory!(account);
    return widget.appState.createMastodonClientFor(account);
  }

  Account? get _searchAccount {
    final active = widget.appState.activeAccount;
    if (active != null && active.kind == ServerKind.mastodon) {
      return active;
    }
    final all = widget.appState.accounts
        .where((a) => a.kind == ServerKind.mastodon)
        .toList(growable: false);
    return all.isNotEmpty ? all.first : null;
  }

  void _onAccountsChanged() {
    _refreshBookmarksIfNeeded();
  }

  void _refreshBookmarksIfNeeded({bool force = false}) {
    final sig = _signedInMastodonAccounts.map((a) => a.id).join('|');
    if (!force && sig == _accountsSignature) return;
    _accountsSignature = sig;
    _loadBookmarks();
  }

  Future<void> _loadBookmarks() async {
    final accounts = _signedInMastodonAccounts;
    if (accounts.isEmpty) {
      if (mounted) {
        setState(() {
          _bookmarks = const [];
          _bookmarksError = null;
          _loadingBookmarks = false;
        });
      }
      return;
    }

    setState(() {
      _loadingBookmarks = true;
      _bookmarksError = null;
    });

    final collected = <_BookmarkEntry>[];
    final errors = <String>[];

    await Future.wait(
      accounts.map((account) async {
        final client = _clientFor(account);
        try {
          final statuses = await client.fetchBookmarks(limit: 40);
          for (final s in statuses) {
            collected.add(_BookmarkEntry(account: account, status: s));
          }
        } catch (e) {
          errors.add('${account.host}: $e');
        } finally {
          client.close();
        }
      }),
    );

    collected.sort((a, b) => b.status.createdAt.compareTo(a.status.createdAt));

    if (!mounted) return;
    setState(() {
      _bookmarks = collected;
      _bookmarksError = errors.isNotEmpty ? errors.join('\n') : null;
      _loadingBookmarks = false;
    });
  }

  Future<void> _removeBookmark(_BookmarkEntry entry) async {
    final client = _clientFor(entry.account);
    try {
      await client.toggleBookmark(entry.status.copyWith(bookmarked: true));
      if (!mounted) return;
      setState(() {
        _bookmarks = _bookmarks
            .where(
              (b) =>
                  !(b.account.id == entry.account.id &&
                      b.status.id == entry.status.id),
            )
            .toList(growable: false);
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not remove bookmark: $e')),
        );
      }
    } finally {
      client.close();
    }
  }

  Future<void> _runSearch([String? overrideQuery]) async {
    final query = (overrideQuery ?? _searchController.text).trim();
    if (query.isEmpty) return;
    if (overrideQuery != null) {
      _searchController.text = query;
    }

    setState(() {
      _searching = true;
      _searchError = null;
    });

    final account = _searchAccount;
    final client = account != null
        ? _clientFor(account)
        : widget.appState.createMastodonClient();
    try {
      final result = await client.search(
        query,
        type: _searchScope == 'all' ? null : _searchScope,
      );
      if (mounted) {
        setState(() => _searchResult = result);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _searchError = e.toString());
      }
    } finally {
      client.close();
      if (mounted) {
        setState(() => _searching = false);
      }
    }
  }

  Future<void> _openUrl(String url) async {
    final clean = widget.appState.maybeSanitizeUrl(url);
    final uri = Uri.tryParse(clean);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _openThread(Account? account, Status status) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ThreadScreen(
          appState: widget.appState,
          account: account,
          focalStatus: status,
        ),
      ),
    );
  }

  void _openProfile(Account? viewer, StatusAccount target) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          appState: widget.appState,
          viewerAccount: viewer,
          initialAccount: target,
          clientFactory: widget.clientFactory,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      children: [
        TabBar(
          controller: _tabController,
          tabs: [
            Tab(
              key: const Key('tools_tab_bookmarks'),
              icon: const Icon(Icons.bookmark_outline_rounded, size: 18),
              text: l10n.bookmarks,
            ),
            Tab(
              key: const Key('tools_tab_search'),
              icon: const Icon(Icons.search_rounded, size: 18),
              text: l10n.search,
            ),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [_buildBookmarksTab(), _buildSearchTab()],
          ),
        ),
      ],
    );
  }

  Widget _buildBookmarksTab() {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    final accounts = _signedInMastodonAccounts;
    if (accounts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            l10n.signInForBookmarks,
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.textSecondary),
          ),
        ),
      );
    }

    final mainAccountId = accounts.first.id;
    final showRibbon = accounts.length > 1;

    return Column(
      children: [
        if (_loadingBookmarks) const LinearProgressIndicator(minHeight: 2),
        if (_bookmarksError != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _bookmarksError!,
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                ),
                TextButton(
                  onPressed: _loadBookmarks,
                  child: Text(l10n.retry),
                ),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadBookmarks,
            child: _bookmarks.isEmpty && !_loadingBookmarks
                ? ListView(
                    children: [
                      const SizedBox(height: 80),
                      Center(
                        child: Text(
                          l10n.noBookmarksYet,
                          style: TextStyle(color: palette.textSecondary),
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    itemCount: _bookmarks.length,
                    separatorBuilder: (_, _) => const Divider(),
                    itemBuilder: (context, index) {
                      final entry = _bookmarks[index];
                      final status = entry.status;
                      final hasRibbon =
                          showRibbon && entry.account.id != mainAccountId;
                      final tile = InkWell(
                        onTap: () => _openThread(entry.account, status),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => _openProfile(
                                      entry.account,
                                      status.account,
                                    ),
                                    child: MouseRegion(
                                      cursor: SystemMouseCursors.click,
                                      child: AccountAvatar(
                                        name: status.account.effectiveName,
                                        imageUrl: status.account.avatarUrl,
                                        radius: 15,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => _openProfile(
                                        entry.account,
                                        status.account,
                                      ),
                                      child: MouseRegion(
                                        cursor: SystemMouseCursors.click,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              status.account.effectiveName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 13.5,
                                              ),
                                            ),
                                            Text(
                                              '${status.account.handle} · ${formatRelativeTime(status.createdAt)}',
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
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: l10n.removeBookmark,
                                    visualDensity: VisualDensity.compact,
                                    icon: Icon(
                                      Icons.bookmark_rounded,
                                      size: 19,
                                      color: palette.bookmark,
                                    ),
                                    onPressed: () => _removeBookmark(entry),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              PostBody(
                                status: status,
                                sanitizeLinks:
                                    widget.appState.settings.sanitizeLinks,
                                onOpenUrl: _openUrl,
                                fontSize: 14,
                              ),
                            ],
                          ),
                        ),
                      );

                      if (!hasRibbon) return tile;
                      return Stack(
                        children: [
                          tile,
                          Positioned(
                            top: 0,
                            right: 0,
                            child: Tooltip(
                              message: entry.account.fullHandle,
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CustomPaint(
                                  painter: _ToolsCornerRibbonPainter(
                                    color: Color(entry.account.ribbonColorValue)
                                        .withValues(alpha: 0.78),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildSearchTab() {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    final result = _searchResult;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('tools_search_input'),
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: l10n.searchHint,
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _runSearch(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('tools_search_submit'),
                onPressed: _searching ? null : () => _runSearch(),
                child: Text(l10n.go),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: 'all', label: Text(l10n.all)),
                    ButtonSegment(value: 'statuses', label: Text(l10n.posts)),
                    ButtonSegment(value: 'accounts', label: Text(l10n.users)),
                    ButtonSegment(value: 'hashtags', label: Text(l10n.tags)),
                  ],
                  selected: {_searchScope},
                  onSelectionChanged: (set) {
                    setState(() => _searchScope = set.first);
                    if (_searchController.text.trim().isNotEmpty) {
                      _runSearch();
                    }
                  },
                ),
              ),
              if (widget.onOpenByUrl != null) ...[
                const SizedBox(width: 6),
                IconButton(
                  tooltip: l10n.openThreadByUrl,
                  icon: const Icon(Icons.link_rounded, size: 20),
                  onPressed: widget.onOpenByUrl,
                ),
              ],
            ],
          ),
        ),
        if (_searching) const LinearProgressIndicator(minHeight: 2),
        if (_searchError != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
              _searchError!,
              style: const TextStyle(color: Colors.redAccent, fontSize: 12.5),
            ),
          ),
        Expanded(
          child: result == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      l10n.searchEmptyPrompt,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: palette.textSecondary),
                    ),
                  ),
                )
              : result.isEmpty
              ? Center(
                  child: Text(
                    l10n.noResultsFound,
                    style: TextStyle(color: palette.textSecondary),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    if (result.hashtags.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                        child: Text(
                          l10n.hashtags,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (final tag in result.hashtags)
                              ActionChip(
                                label: Text('#$tag'),
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _runSearch('#$tag'),
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (result.accounts.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                        child: Text(
                          l10n.accounts,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                      for (final acct in result.accounts)
                        ListTile(
                          dense: true,
                          leading: AccountAvatar(
                            name: acct.effectiveName,
                            imageUrl: acct.avatarUrl,
                            radius: 16,
                          ),
                          title: Text(
                            acct.effectiveName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            acct.handle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => _openProfile(_searchAccount, acct),
                        ),
                    ],
                    if (result.statuses.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                        child: Text(
                          l10n.posts,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                      for (final status in result.statuses) ...[
                        InkWell(
                          onTap: () => _openThread(_searchAccount, status),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => _openProfile(
                                        _searchAccount,
                                        status.account,
                                      ),
                                      child: MouseRegion(
                                        cursor: SystemMouseCursors.click,
                                        child: AccountAvatar(
                                          name: status.account.effectiveName,
                                          imageUrl: status.account.avatarUrl,
                                          radius: 14,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => _openProfile(
                                          _searchAccount,
                                          status.account,
                                        ),
                                        child: MouseRegion(
                                          cursor: SystemMouseCursors.click,
                                          child: Text(
                                            '${status.account.effectiveName} · ${formatRelativeTime(status.createdAt)}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              color: palette.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                PostBody(
                                  status: status,
                                  sanitizeLinks:
                                      widget.appState.settings.sanitizeLinks,
                                  onOpenUrl: _openUrl,
                                  fontSize: 13.5,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Divider(height: 1),
                      ],
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

class _ToolsCornerRibbonPainter extends CustomPainter {
  const _ToolsCornerRibbonPainter({required this.color});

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
  bool shouldRepaint(covariant _ToolsCornerRibbonPainter oldDelegate) =>
      oldDelegate.color != color;
}
