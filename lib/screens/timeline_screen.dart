import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/time_formatter.dart';
import '../models/account.dart';
import '../models/amic_models.dart';
import '../models/status.dart';
import '../services/mastodon_client.dart';
import '../state/app_state.dart';
import '../theme/mammoth_theme.dart';
import '../widgets/post_body.dart';
import '../widgets/thread_post_tile.dart';
import 'add_account_screen.dart';
import 'compose_screen.dart';
import 'thread_screen.dart';

/// Main feed screen:
/// - For Mastodon accounts: Home / Local / Federated timelines (tap any post to open its nested ThreadScreen).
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
  AmicMeResponse? _amicMe;
  bool _loading = false;
  String? _error;
  String? _loadedAccountId;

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

    setState(() {
      _loading = true;
      _error = null;
    });

    if (active.kind == ServerKind.amic) {
      final client = widget.appState.createAmicClient();
      try {
        final me = await client.fetchMe();
        if (mounted) setState(() => _amicMe = me);
      } catch (e) {
        if (mounted) setState(() => _error = e.toString());
      } finally {
        client.close();
        if (mounted) setState(() => _loading = false);
      }
      return;
    }

    final client = widget.appState.createMastodonClient();
    try {
      final items = await client.fetchTimeline(_timelineKind);
      if (mounted) setState(() => _statuses = items);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      client.close();
      if (mounted) setState(() => _loading = false);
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
        builder: (_) =>
            ThreadScreen(appState: widget.appState, focalStatus: status),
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
        if (_loading) const LinearProgressIndicator(minHeight: 2),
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
            child: _statuses.isEmpty && !_loading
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
                    itemCount: _statuses.length,
                    separatorBuilder: (_, _) => const Divider(),
                    itemBuilder: (context, index) {
                      final status = _statuses[index];
                      return InkWell(
                        onTap: () => _openThread(status),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (status.rebloggedBy != null) ...[
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.repeat_rounded,
                                      size: 14,
                                      color: MammothColors.boost,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '${status.rebloggedBy!.effectiveName} boosted',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: MammothColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                              ],
                              Row(
                                children: [
                                  AccountAvatar(
                                    name: status.account.effectiveName,
                                    imageUrl: status.account.avatarUrl,
                                    radius: 18,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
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
                                          ),
                                        ),
                                        Text(
                                          '${status.account.handle} · ${formatRelativeTime(status.createdAt)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: MammothColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              PostBody(
                                status: status,
                                sanitizeLinks:
                                    widget.appState.settings.sanitizeLinks,
                                onOpenUrl: _openUrl,
                              ),
                              const SizedBox(height: 6),
                              PostActionBar(
                                status: status,
                                onReply: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => ComposeScreen(
                                      appState: widget.appState,
                                      replyTo: status,
                                    ),
                                  ),
                                ),
                                onShare: () => _shareStatus(status),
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
                          ? MammothColors.star
                          : MammothColors.link,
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
