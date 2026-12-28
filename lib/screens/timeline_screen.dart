import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/time_formatter.dart';
import '../models/account.dart';
import '../models/amic_models.dart';
import '../models/feed_thread_group.dart';
import '../models/status.dart';
import '../services/mastodon_client.dart';
import '../state/app_state.dart';
import '../theme/mammoth_theme.dart';
import '../widgets/feed_thread_card.dart';
import '../widgets/post_body.dart';
import 'add_account_screen.dart';
import 'compose_screen.dart';
import 'thread_screen.dart';

/// Main unified feed screen:
/// - Fetches timelines from ALL configured Mastodon accounts in parallel,
///   deduplicates shared posts by canonical `status.uri`, sorts by timestamp,
///   marks each item with its owning account's colored right-edge ribbon,
///   resolves thread contexts per owning account, and executes every interaction
///   (reply / like / boost / bookmark / open thread) from that owning account.
/// - When only Amic account(s) are configured: shows the Amic profile, notes,
///   and following management view.
/// - When no account is connected: shows quick connect presets + sample thread.
class TimelineScreen extends StatefulWidget {
  const TimelineScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends State<TimelineScreen> {
  final ScrollController _scrollController = ScrollController();
  TimelineKind _timelineKind = TimelineKind.home;
  final List<AccountStatusRef> _rawRefs = [];
  final Map<String, String> _maxIdByAccountId = {};
  final Map<String, bool> _hasMoreByAccountId = {};
  List<UnifiedFeedItem> _items = const [];
  final Map<String, StatusContext> _contextsByKey = {};
  final List<String> _accountErrors = [];
  AmicMeResponse? _amicMe;
  bool _loading = false;
  bool _loadingMore = false;
  bool _resolvingThreads = false;
  String? _error;
  String _loadedAccountsSignature = '';
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    widget.appState.addListener(_onStateChanged);
    _refreshIfNeeded(force: true);
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    widget.appState.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _loading || _loadingMore) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 320) {
      _loadMore();
    }
  }

  List<Account> get _mastodonAccounts => widget.appState.accounts
      .where((a) => a.kind == ServerKind.mastodon)
      .toList(growable: false);

  /// Mastodon accounts included in the main feed (always includes the sole
  /// account when only one account is configured).
  List<Account> get _feedMastodonAccounts {
    final all = _mastodonAccounts;
    if (widget.appState.accounts.length <= 1) return all;
    return all.where((a) => a.showInMainFeed).toList(growable: false);
  }

  String _computeAccountsSignature() {
    final ids = widget.appState.accounts
        .map((a) => '${a.id}:${a.showInMainFeed}')
        .join('|');
    return '$ids::${widget.appState.activeAccount?.id ?? ""}';
  }

  void _onStateChanged() {
    _refreshIfNeeded();
  }

  void _refreshIfNeeded({bool force = false}) {
    final sig = _computeAccountsSignature();
    if (!force && sig == _loadedAccountsSignature) return;
    _loadedAccountsSignature = sig;
    _contextsByKey.clear();

    final accounts = widget.appState.accounts;
    if (accounts.isEmpty) {
      setState(() {
        _items = const [];
        _amicMe = null;
        _error = null;
        _accountErrors.clear();
      });
      return;
    }

    final mastodon = _mastodonAccounts;
    if (mastodon.isNotEmpty &&
        mastodon.every((a) => a.isReadOnly) &&
        _timelineKind == TimelineKind.home) {
      _timelineKind = TimelineKind.local;
    }
    _loadFeed();
  }

  Future<void> _loadFeed() async {
    final accounts = widget.appState.accounts;
    if (accounts.isEmpty) return;
    final gen = ++_loadGeneration;

    setState(() {
      _loading = true;
      _error = null;
      _accountErrors.clear();
    });

    final mastodonAccounts = _mastodonAccounts;
    if (mastodonAccounts.isEmpty) {
      // Only Amic account(s) configured -> load Amic home.
      final client = widget.appState.createAmicClient();
      try {
        final me = await client.fetchMe();
        if (mounted && gen == _loadGeneration) setState(() => _amicMe = me);
      } catch (e) {
        if (mounted && gen == _loadGeneration) {
          setState(() => _error = e.toString());
        }
      } finally {
        client.close();
        if (mounted && gen == _loadGeneration) setState(() => _loading = false);
      }
      return;
    }

    final feedAccounts = _feedMastodonAccounts;
    if (feedAccounts.isEmpty) {
      setState(() {
        _items = const [];
        _loading = false;
      });
      return;
    }

    // Fan out across all feed-enabled Mastodon accounts in parallel with
    // per-account fault isolation.
    final rawRefs = <AccountStatusRef>[];
    final errors = <String>[];
    final nextMaxIds = <String, String>{};
    final nextHasMore = <String, bool>{};

    await Future.wait(
      feedAccounts.map((account) async {
        final kindForAccount =
            account.isReadOnly && _timelineKind == TimelineKind.home
            ? TimelineKind.local
            : _timelineKind;
        final client = widget.appState.createMastodonClientFor(account);
        try {
          final statuses = await client.fetchTimeline(kindForAccount);
          for (final s in statuses) {
            rawRefs.add(AccountStatusRef(account: account, status: s));
          }
          if (statuses.isNotEmpty) {
            nextMaxIds[account.id] = statuses.last.id;
            nextHasMore[account.id] = true;
          } else {
            nextHasMore[account.id] = false;
          }
        } catch (e) {
          errors.add('${account.host}: $e');
        } finally {
          client.close();
        }
      }),
    );

    if (!mounted || gen != _loadGeneration) return;
    _rawRefs
      ..clear()
      ..addAll(rawRefs);
    _maxIdByAccountId
      ..clear()
      ..addAll(nextMaxIds);
    _hasMoreByAccountId
      ..clear()
      ..addAll(nextHasMore);

    final merged = mergeUnifiedFeedItems(_rawRefs);
    setState(() {
      _items = merged;
      _accountErrors
        ..clear()
        ..addAll(errors);
      _loading = false;
      _loadingMore = false;
    });

    await _resolveFeedContexts(merged, gen);
  }

  /// Loads the next page of older messages across all feed-enabled accounts
  /// that still have older posts available.
  Future<void> _loadMore() async {
    if (_loading || _loadingMore) return;
    final feedAccounts = _feedMastodonAccounts
        .where(
          (a) =>
              (_hasMoreByAccountId[a.id] ?? false) &&
              _maxIdByAccountId[a.id] != null,
        )
        .toList(growable: false);
    if (feedAccounts.isEmpty) return;

    final gen = _loadGeneration;
    setState(() => _loadingMore = true);

    final existingKeys = _rawRefs.map((r) => r.contextKey).toSet();
    final newlyAdded = <AccountStatusRef>[];

    await Future.wait(
      feedAccounts.map((account) async {
        final maxId = _maxIdByAccountId[account.id];
        if (maxId == null) return;
        final kindForAccount =
            account.isReadOnly && _timelineKind == TimelineKind.home
            ? TimelineKind.local
            : _timelineKind;
        final client = widget.appState.createMastodonClientFor(account);
        try {
          final statuses = await client.fetchTimeline(
            kindForAccount,
            maxId: maxId,
          );
          if (statuses.isEmpty) {
            _hasMoreByAccountId[account.id] = false;
            return;
          }
          _maxIdByAccountId[account.id] = statuses.last.id;
          for (final s in statuses) {
            final ref = AccountStatusRef(account: account, status: s);
            if (existingKeys.add(ref.contextKey)) {
              newlyAdded.add(ref);
            }
          }
        } catch (_) {
          // Keep existing feed intact on transient pagination errors.
        } finally {
          client.close();
        }
      }),
    );

    if (!mounted || gen != _loadGeneration) return;
    if (newlyAdded.isNotEmpty) {
      _rawRefs.addAll(newlyAdded);
      final merged = mergeUnifiedFeedItems(_rawRefs);
      setState(() {
        _items = merged;
        _loadingMore = false;
      });
      await _resolveFeedContexts(merged, gen);
    } else {
      setState(() => _loadingMore = false);
    }
  }

  /// Resolves thread contexts per owning account with bounded concurrency.
  Future<void> _resolveFeedContexts(
    List<UnifiedFeedItem> items,
    int gen,
  ) async {
    final candidates = items
        .where((i) => i.status.inReplyToId != null || i.status.repliesCount > 0)
        .toList();
    if (candidates.isEmpty) return;

    if (mounted && gen == _loadGeneration) {
      setState(() => _resolvingThreads = true);
    }

    final coveredKeys = <String>{..._contextsByKey.keys};

    try {
      const batchSize = 6;
      for (var i = 0; i < candidates.length; i += batchSize) {
        if (!mounted || gen != _loadGeneration) return;
        final batch = candidates
            .skip(i)
            .take(batchSize)
            .where((item) => !coveredKeys.contains(item.contextKey))
            .toList();
        if (batch.isEmpty) continue;

        final results = await Future.wait(
          batch.map((item) async {
            final client = widget.appState.createMastodonClientFor(
              item.primaryAccount,
            );
            try {
              final ctx = await client.fetchStatusContext(item.status.id);
              return (item, ctx);
            } catch (_) {
              return null;
            } finally {
              client.close();
            }
          }),
        );

        if (!mounted || gen != _loadGeneration) return;
        var changed = false;
        for (final entry in results) {
          if (entry == null) continue;
          final (item, ctx) = entry;
          final acctId = item.primaryAccount.id;
          _contextsByKey[item.contextKey] = ctx;
          coveredKeys.add(item.contextKey);

          final allInThread = <Status>[
            ...ctx.ancestors,
            item.status,
            ...ctx.descendants,
          ];
          for (final member in allInThread) {
            final memberKey = '$acctId:${member.id}';
            if (!coveredKeys.contains(memberKey)) {
              coveredKeys.add(memberKey);
              _contextsByKey[memberKey] = StatusContext(
                ancestors: ctx.ancestors.isNotEmpty
                    ? ctx.ancestors
                    : (member.id == item.status.id ? const [] : [item.status]),
                descendants: allInThread
                    .where((other) => other.id != member.id)
                    .toList(),
              );
            }
          }
          changed = true;
        }
        if (changed && mounted && gen == _loadGeneration) {
          setState(() {});
        }
      }
    } finally {
      if (mounted && gen == _loadGeneration) {
        setState(() => _resolvingThreads = false);
      }
    }
  }

  void _updateStatusForAccount(Account account, Status updated) {
    setState(() {
      _items = _items.map((item) {
        if (item.primaryAccount.id == account.id &&
            item.status.id == updated.id) {
          return UnifiedFeedItem(
            primaryAccount: item.primaryAccount,
            status: updated,
            sources: item.sources
                .map(
                  (ref) =>
                      ref.account.id == account.id &&
                          ref.status.id == updated.id
                      ? AccountStatusRef(account: ref.account, status: updated)
                      : ref,
                )
                .toList(growable: false),
          );
        }
        return item;
      }).toList();

      final prefix = '${account.id}:';
      for (final key in _contextsByKey.keys.toList()) {
        if (!key.startsWith(prefix)) continue;
        final ctx = _contextsByKey[key]!;
        _contextsByKey[key] = StatusContext(
          ancestors: ctx.ancestors
              .map((s) => s.id == updated.id ? updated : s)
              .toList(),
          descendants: ctx.descendants
              .map((s) => s.id == updated.id ? updated : s)
              .toList(),
        );
      }
    });
  }

  Future<void> _toggleFavourite(Account account, Status status) async {
    if (account.isReadOnly || account.kind != ServerKind.mastodon) return;
    final client = widget.appState.createMastodonClientFor(account);
    try {
      final updated = await client.toggleFavourite(status);
      _updateStatusForAccount(account, updated);
    } finally {
      client.close();
    }
  }

  Future<void> _toggleBoost(Account account, Status status) async {
    if (account.isReadOnly || account.kind != ServerKind.mastodon) return;
    final client = widget.appState.createMastodonClientFor(account);
    try {
      final updated = await client.toggleReblog(status);
      _updateStatusForAccount(account, updated);
    } finally {
      client.close();
    }
  }

  Future<void> _toggleBookmark(Account account, Status status) async {
    if (account.isReadOnly || account.kind != ServerKind.mastodon) return;
    final client = widget.appState.createMastodonClientFor(account);
    try {
      final updated = await client.toggleBookmark(status);
      _updateStatusForAccount(account, updated);
    } finally {
      client.close();
    }
  }

  Future<void> _openUrl(String url) async {
    final clean = widget.appState.maybeSanitizeUrl(url);
    final uri = Uri.tryParse(clean);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _shareStatus(Status status) async {
    final clean = widget.appState.maybeSanitizeUrl(status.url);
    await Clipboard.setData(ClipboardData(text: clean));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Copied clean link: $clean')));
  }

  void _openThread(Account account, Status status) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ThreadScreen(
          appState: widget.appState,
          account: account,
          focalStatus: status,
          initialContext: _contextsByKey['${account.id}:${status.id}'],
        ),
      ),
    );
  }

  Future<void> _followOnAmicDialog() async {
    final controller = TextEditingController();
    final actor = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Follow ActivityPub actor'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            hintText: '@alice@mastodon.social or actor URI',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Follow'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (actor == null || actor.isEmpty) return;
    final client = widget.appState.createAmicClient();
    try {
      await client.followActor(actor);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Follow sent to $actor')));
      }
      await _loadFeed();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Follow failed: $e')));
      }
    } finally {
      client.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = widget.appState.accounts;
    if (accounts.isEmpty) {
      return _EmptyWelcomeView(appState: widget.appState);
    }

    final mastodonAccounts = _mastodonAccounts;
    if (mastodonAccounts.isEmpty) {
      return _buildAmicHome(widget.appState.activeAccount!);
    }

    final hasWritableAccount = mastodonAccounts.any((a) => !a.isReadOnly);
    final mainAccountId = mastodonAccounts.first.id;
    final showRibbons = mastodonAccounts.length > 1;
    final hasMoreAny = _feedMastodonAccounts.any(
      (a) => _hasMoreByAccountId[a.id] ?? false,
    );
    final groups = buildUnifiedFeedThreadGroups(
      items: _items,
      contextsByKey: _contextsByKey,
    );

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: SegmentedButton<TimelineKind>(
            segments: [
              ButtonSegment(
                value: TimelineKind.home,
                label: const Text('Home'),
                enabled: hasWritableAccount,
              ),
              const ButtonSegment(
                value: TimelineKind.local,
                label: Text('Local'),
              ),
              const ButtonSegment(
                value: TimelineKind.federated,
                label: Text('Federated'),
              ),
            ],
            selected: {_timelineKind},
            onSelectionChanged: (set) {
              setState(() => _timelineKind = set.first);
              _loadFeed();
            },
          ),
        ),
        if (_loading || _resolvingThreads)
          const LinearProgressIndicator(minHeight: 2),
        if (_accountErrors.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _accountErrors.join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.redAccent,
                      fontSize: 12,
                    ),
                  ),
                ),
                TextButton(onPressed: _loadFeed, child: const Text('Retry')),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadFeed,
            child: groups.isEmpty && !_loading
                ? ListView(
                    children: const [
                      SizedBox(height: 80),
                      Center(
                        child: Text(
                          'No posts yet. Pull to refresh.',
                          style: TextStyle(color: MammothColors.textSecondary),
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    controller: _scrollController,
                    itemCount:
                        groups.length + (hasMoreAny || _loadingMore ? 1 : 0),
                    separatorBuilder: (_, _) => const Divider(),
                    itemBuilder: (context, index) {
                      if (index == groups.length) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: _loadingMore
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : TextButton(
                                    onPressed: _loadMore,
                                    child: const Text('Load older posts'),
                                  ),
                          ),
                        );
                      }
                      final group = groups[index];
                      final owner =
                          group.primaryAccount ?? mastodonAccounts.first;
                      return FeedThreadCard(
                        key: ValueKey(
                          'feed_group_${owner.id}_${group.rootId}_$index',
                        ),
                        group: group,
                        sanitizeLinks: widget.appState.settings.sanitizeLinks,
                        showAccountRibbon: showRibbons,
                        mainAccountId: mainAccountId,
                        onOpenThread: (status) => _openThread(owner, status),
                        onReply: (status) => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ComposeScreen(
                              appState: widget.appState,
                              account: owner,
                              replyTo: status,
                            ),
                          ),
                        ),
                        onBoost: (status) => _toggleBoost(owner, status),
                        onFavourite: (status) =>
                            _toggleFavourite(owner, status),
                        onBookmark: (status) => _toggleBookmark(owner, status),
                        onShare: _shareStatus,
                        onOpenUrl: _openUrl,
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildAmicHome(Account active) {
    final me = _amicMe;
    return RefreshIndicator(
      onRefresh: _loadFeed,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _error!,
                style: const TextStyle(color: Colors.redAccent),
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AccountAvatar(
                        name: me?.user?.displayName.isNotEmpty == true
                            ? me!.user!.displayName
                            : active.username,
                        radius: 22,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              me?.user?.displayName.isNotEmpty == true
                                  ? me!.user!.displayName
                                  : active.displayName,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              active.fullHandle,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: MammothColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _followOnAmicDialog,
                        icon: const Icon(Icons.person_add_outlined, size: 18),
                        label: const Text('Follow'),
                      ),
                    ],
                  ),
                  if (me?.user?.bio.isNotEmpty == true) ...[
                    const SizedBox(height: 10),
                    Text(me!.user!.bio),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    children: [
                      Text(
                        '${me?.following.length ?? 0} following',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: MammothColors.textSecondary,
                        ),
                      ),
                      Text(
                        '${me?.followers.length ?? 0} followers',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: MammothColors.textSecondary,
                        ),
                      ),
                      Text(
                        '${me?.notes.length ?? 0} notes',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: MammothColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Published ActivityPub Notes',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (me == null || me.notes.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'No notes published yet. Tap the compose button to publish a public ActivityPub Note from your Amic account.',
                  style: TextStyle(color: MammothColors.textSecondary),
                ),
              ),
            )
          else
            for (final note in me.notes)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formatRelativeTime(note.publishedAt),
                        style: const TextStyle(
                          fontSize: 12,
                          color: MammothColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(note.content),
                    ],
                  ),
                ),
              ),
          if (me != null && me.following.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text(
              'Following',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            for (final rel in me.following)
              ListTile(
                dense: true,
                title: Text(rel.actor),
                subtitle: Text(rel.state),
                trailing: IconButton(
                  tooltip: 'Unfollow',
                  icon: const Icon(Icons.person_remove_outlined, size: 19),
                  onPressed: () async {
                    final client = widget.appState.createAmicClient();
                    try {
                      await client.unfollowActor(rel.actor);
                      await _loadFeed();
                    } finally {
                      client.close();
                    }
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _EmptyWelcomeView extends StatelessWidget {
  const _EmptyWelcomeView({required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final sample = AppState.buildSampleThread();
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        const SizedBox(height: 12),
        Center(child: Image.asset('stuff/logo.png', width: 112, height: 112)),
        const SizedBox(height: 14),
        const Text(
          'Welcome to Mammoth',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        const Text(
          'Connect one or more ActivityPub accounts — Mastodon.social, Mastodon.ml, Infosec.exchange, or Amic (amic.oeditus.com) — with spartan privacy defaults and collapsible thread visualization.',
          style: TextStyle(color: MammothColors.textSecondary, height: 1.4),
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => AddAccountScreen(appState: appState),
            ),
          ),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Connect an account'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ThreadScreen(
                appState: appState,
                focalStatus: sample.focal,
                initialContext: sample.context,
                isSample: true,
              ),
            ),
          ),
          icon: const Icon(Icons.account_tree_outlined),
          label: const Text('Open interactive sample thread'),
        ),
        const SizedBox(height: 20),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Supported out of the box',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                for (final preset in kPresetInstances)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      preset.kind == ServerKind.amic
                          ? Icons.hub_rounded
                          : Icons.public_rounded,
                      size: 20,
                      color: preset.kind == ServerKind.amic
                          ? MammothPalette.of(context).star
                          : MammothPalette.of(context).accent,
                    ),
                    title: Text(preset.name),
                    subtitle: Text(
                      preset.subtitle,
                      style: const TextStyle(
                        fontSize: 12,
                        color: MammothColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
