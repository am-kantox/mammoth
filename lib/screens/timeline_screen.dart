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

/// Main feed screen:
/// - For Mastodon accounts: Home / Local / Federated timelines with automatic
///   thread resolution, nesting depth rails, top/gap/bottom expanders, and
///   collapsing of consecutive same-thread messages into a single thread card.
/// - For Amic accounts: Profile, published ActivityPub Notes, and Following management.
/// - When no account is connected: quick connect presets + instant preview of the nested thread view.
class TimelineScreen extends StatefulWidget {
  const TimelineScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends State<TimelineScreen> {
  TimelineKind _timelineKind = TimelineKind.home;
  List<Status> _statuses = const [];
  final Map<String, StatusContext> _contextsByStatusId = {};
  AmicMeResponse? _amicMe;
  bool _loading = false;
  bool _resolvingThreads = false;
  String? _error;
  String? _loadedAccountId;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    widget.appState.addListener(_onStateChanged);
    _refreshIfNeeded(force: true);
  }

  @override
  void dispose() {
    widget.appState.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onStateChanged() {
    _refreshIfNeeded();
  }

  void _refreshIfNeeded({bool force = false}) {
    final active = widget.appState.activeAccount;
    if (!force && active?.id == _loadedAccountId) return;
    _loadedAccountId = active?.id;
    _contextsByStatusId.clear();
    if (active == null) {
      setState(() {
        _statuses = const [];
        _amicMe = null;
        _error = null;
      });
      return;
    }
    if (active.kind == ServerKind.mastodon &&
        active.isReadOnly &&
        _timelineKind == TimelineKind.home) {
      _timelineKind = TimelineKind.local;
    }
    _loadFeed();
  }

  Future<void> _loadFeed() async {
    final active = widget.appState.activeAccount;
    if (active == null) return;
    final gen = ++_loadGeneration;

    setState(() {
      _loading = true;
      _error = null;
    });

    if (active.kind == ServerKind.amic) {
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

    final client = widget.appState.createMastodonClient();
    try {
      final items = await client.fetchTimeline(_timelineKind);
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _statuses = items;
        _loading = false;
      });
      // Resolve thread contexts in the background so each feed item appears at
      // its true nesting depth and consecutive same-thread posts collapse together.
      await _resolveFeedContexts(items, gen);
    } catch (e) {
      if (mounted && gen == _loadGeneration) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    } finally {
      client.close();
    }
  }

  /// Fetches `/api/v1/statuses/:id/context` for thread-participating feed items
  /// with bounded concurrency (6 at a time) and deduplicates any status already
  /// covered by a previously fetched context.
  Future<void> _resolveFeedContexts(List<Status> items, int gen) async {
    final candidates = items
        .where((s) => s.inReplyToId != null || s.repliesCount > 0)
        .toList();
    if (candidates.isEmpty) return;

    if (mounted && gen == _loadGeneration) {
      setState(() => _resolvingThreads = true);
    }

    final client = widget.appState.createMastodonClient();
    final coveredIds = <String>{..._contextsByStatusId.keys};

    try {
      const batchSize = 6;
      for (var i = 0; i < candidates.length; i += batchSize) {
        if (!mounted || gen != _loadGeneration) return;
        final batch = candidates
            .skip(i)
            .take(batchSize)
            .where((s) => !coveredIds.contains(s.id))
            .toList();
        if (batch.isEmpty) continue;

        final results = await Future.wait(
          batch.map((status) async {
            try {
              final ctx = await client.fetchStatusContext(status.id);
              return (status, ctx);
            } catch (_) {
              return null;
            }
          }),
        );

        if (!mounted || gen != _loadGeneration) return;
        var changed = false;
        for (final entry in results) {
          if (entry == null) continue;
          final (status, ctx) = entry;
          _contextsByStatusId[status.id] = ctx;
          coveredIds.add(status.id);
          // Share the full thread pool with every other status in the same
          // context so consecutive feed posts collapse immediately without
          // redundant network calls.
          final allInThread = <Status>[
            ...ctx.ancestors,
            status,
            ...ctx.descendants,
          ];
          for (final member in allInThread) {
            if (!coveredIds.contains(member.id)) {
              coveredIds.add(member.id);
              _contextsByStatusId[member.id] = StatusContext(
                ancestors: ctx.ancestors.isNotEmpty
                    ? ctx.ancestors
                    : (member.id == status.id ? const [] : [status]),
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
      client.close();
      if (mounted && gen == _loadGeneration) {
        setState(() => _resolvingThreads = false);
      }
    }
  }

  void _updateStatusEverywhere(Status updated) {
    setState(() {
      _statuses = _statuses
          .map((s) => s.id == updated.id ? updated : s)
          .toList();
      for (final key in _contextsByStatusId.keys.toList()) {
        final ctx = _contextsByStatusId[key]!;
        _contextsByStatusId[key] = StatusContext(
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

  Future<void> _toggleFavourite(Status status) async {
    final active = widget.appState.activeAccount;
    if (active == null ||
        active.isReadOnly ||
        active.kind != ServerKind.mastodon) {
      return;
    }
    final client = widget.appState.createMastodonClient();
    try {
      final updated = await client.toggleFavourite(status);
      _updateStatusEverywhere(updated);
    } finally {
      client.close();
    }
  }

  Future<void> _toggleBoost(Status status) async {
    final active = widget.appState.activeAccount;
    if (active == null ||
        active.isReadOnly ||
        active.kind != ServerKind.mastodon) {
      return;
    }
    final client = widget.appState.createMastodonClient();
    try {
      final updated = await client.toggleReblog(status);
      _updateStatusEverywhere(updated);
    } finally {
      client.close();
    }
  }

  Future<void> _toggleBookmark(Status status) async {
    final active = widget.appState.activeAccount;
    if (active == null ||
        active.isReadOnly ||
        active.kind != ServerKind.mastodon) {
      return;
    }
    final client = widget.appState.createMastodonClient();
    try {
      final updated = await client.toggleBookmark(status);
      _updateStatusEverywhere(updated);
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

  void _openThread(Status status) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ThreadScreen(
          appState: widget.appState,
          focalStatus: status,
          initialContext: _contextsByStatusId[status.id],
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
    final active = widget.appState.activeAccount;
    if (active == null) {
      return _EmptyWelcomeView(appState: widget.appState);
    }

    if (active.kind == ServerKind.amic) {
      return _buildAmicHome(active);
    }

    final groups = buildFeedThreadGroups(
      statuses: _statuses,
      contextsByStatusId: _contextsByStatusId,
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
                enabled: !active.isReadOnly,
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
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.redAccent),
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
                    itemCount: groups.length,
                    separatorBuilder: (_, _) => const Divider(),
                    itemBuilder: (context, index) {
                      final group = groups[index];
                      return FeedThreadCard(
                        key: ValueKey('feed_group_${group.rootId}_$index'),
                        group: group,
                        sanitizeLinks: widget.appState.settings.sanitizeLinks,
                        onOpenThread: _openThread,
                        onReply: (status) => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ComposeScreen(
                              appState: widget.appState,
                              replyTo: status,
                            ),
                          ),
                        ),
                        onBoost: _toggleBoost,
                        onFavourite: _toggleFavourite,
                        onBookmark: _toggleBookmark,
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
