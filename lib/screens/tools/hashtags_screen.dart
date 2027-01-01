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
import '../../widgets/mobile_gestures.dart';
import '../../widgets/post_body.dart';
import '../profile_screen.dart';
import '../thread_screen.dart';

/// Manage followed hashtags on connected Mastodon servers and open tag timelines.
class HashtagsScreen extends StatefulWidget {
  const HashtagsScreen({super.key, required this.appState, this.clientFactory});

  final AppState appState;
  final MastodonClient Function(Account account)? clientFactory;

  @override
  State<HashtagsScreen> createState() => _HashtagsScreenState();
}

class _HashtagsScreenState extends State<HashtagsScreen>
    with AsyncScreenState<HashtagsScreen> {
  final TextEditingController _tagController = TextEditingController();
  Account? _selectedAccount;
  List<FollowedTag> _tags = const [];

  List<Account> get _mastodonAccounts => widget.appState.accounts
      .where((a) => a.kind == ServerKind.mastodon && !a.isReadOnly)
      .toList(growable: false);

  @override
  List<String> get trackedAccountIds =>
      _mastodonAccounts.map((a) => a.id).toList(growable: false);

  @override
  Future<void> loadData() => _loadTags();

  @override
  void initState() {
    super.initState();
    final accounts = _mastodonAccounts;
    final active = widget.appState.activeAccount;
    if (active != null &&
        active.kind == ServerKind.mastodon &&
        !active.isReadOnly) {
      _selectedAccount = active;
    } else if (accounts.isNotEmpty) {
      _selectedAccount = accounts.first;
    }
    _loadTags();
  }

  @override
  void dispose() {
    _tagController.dispose();
    super.dispose();
  }

  MastodonClient _clientFor(Account account) {
    if (widget.clientFactory != null) return widget.clientFactory!(account);
    return widget.appState.createMastodonClientFor(account);
  }

  Future<void> _loadTags() async {
    final account = _selectedAccount;
    if (account == null) {
      setState(() {
        _tags = const [];
        loading = false;
      });
      return;
    }
    setState(() {
      loading = true;
      error = null;
    });
    final client = _clientFor(account);
    try {
      final fetched = await client.fetchFollowedTags();
      if (mounted) {
        setState(() {
          _tags = fetched;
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

  Future<void> _followTag() async {
    final account = _selectedAccount;
    final clean = _tagController.text.trim().replaceFirst(RegExp(r'^#'), '');
    if (account == null || clean.isEmpty) return;
    final client = _clientFor(account);
    try {
      final tag = await client.followTag(clean);
      if (mounted) {
        _tagController.clear();
        setState(() {
          if (!_tags.any(
            (t) => t.name.toLowerCase() == tag.name.toLowerCase(),
          )) {
            _tags = [tag, ..._tags];
          }
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not follow #$clean: $e')));
      }
    } finally {
      client.close();
    }
  }

  Future<void> _unfollowTag(FollowedTag tag) async {
    final account = _selectedAccount;
    if (account == null) return;
    final client = _clientFor(account);
    try {
      await client.unfollowTag(tag.name);
      if (mounted) {
        setState(() {
          _tags = _tags.where((t) => t.name != tag.name).toList();
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not unfollow #${tag.name}: $e')),
        );
      }
    } finally {
      client.close();
    }
  }

  void _openTagTimeline(String tagName) {
    final account = _selectedAccount;
    if (account == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TagTimelineScreen(
          appState: widget.appState,
          account: account,
          tag: tagName,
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
      appBar: AppBar(title: Text(l10n.toolFollowedTags)),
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
                                _loadTags();
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('hashtags_follow_input'),
                          controller: _tagController,
                          decoration: const InputDecoration(
                            hintText: 'Follow #hashtag…',
                            prefixIcon: Icon(Icons.tag_rounded, size: 18),
                            isDense: true,
                          ),
                          onSubmitted: (_) => _followTag(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        key: const Key('hashtags_follow_submit'),
                        onPressed: _followTag,
                        child: Text(l10n.follow),
                      ),
                    ],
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
                          onPressed: _loadTags,
                          child: Text(l10n.retry),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _loadTags,
                    child: _tags.isEmpty && !loading
                        ? ListView(
                            children: [
                              const SizedBox(height: 80),
                              Center(
                                child: Text(
                                  'No followed hashtags yet.',
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            itemCount: _tags.length,
                            separatorBuilder: (_, _) => const Divider(),
                            itemBuilder: (context, index) {
                              final tag = _tags[index];
                              return SwipeActionTile(
                                itemKey: ValueKey('hashtag_${tag.name}'),
                                borderRadius: 0,
                                endAction: SwipeActionConfig(
                                  icon: Icons.close_rounded,
                                  color: Colors.redAccent,
                                  label: l10n.unfollow,
                                ),
                                onEndAction: () => _unfollowTag(tag),
                                child: ListTile(
                                  leading: Icon(
                                    Icons.tag_rounded,
                                    color: palette.accent,
                                  ),
                                  title: Text(
                                    '#${tag.name}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  onTap: () => _openTagTimeline(tag.name),
                                  trailing: TextButton(
                                    onPressed: () => _unfollowTag(tag),
                                    child: Text(l10n.unfollow),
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

/// Live hashtag timeline screen (`/api/v1/timelines/tag/:tag`).
class TagTimelineScreen extends StatefulWidget {
  const TagTimelineScreen({
    super.key,
    required this.appState,
    required this.account,
    required this.tag,
    this.clientFactory,
  });

  final AppState appState;
  final Account account;
  final String tag;
  final MastodonClient Function(Account account)? clientFactory;

  @override
  State<TagTimelineScreen> createState() => _TagTimelineScreenState();
}

class _TagTimelineScreenState extends State<TagTimelineScreen> {
  List<Status> _statuses = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final client = widget.clientFactory != null
        ? widget.clientFactory!(widget.account)
        : widget.appState.createMastodonClientFor(widget.account);
    try {
      final page = await client.fetchTagTimelinePage(widget.tag);
      if (mounted) {
        setState(() {
          _statuses = page.statuses
              .where((s) => !s.isHiddenByFilter)
              .toList(growable: false);
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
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
    final palette = MammothPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('#${widget.tag}')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading && _statuses.isEmpty
            ? const Center(child: CircularProgressIndicator())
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
                          account: widget.account,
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
                                  viewerAccount: widget.account,
                                  initialAccount: status.account,
                                  clientFactory: widget.clientFactory,
                                ),
                              ),
                            ),
                            child: Text(
                              '${status.account.effectiveName} · ${formatRelativeTime(status.createdAt)}',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                color: palette.textSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          PostBody(
                            status: status,
                            sanitizeLinks:
                                widget.appState.settings.sanitizeLinks,
                            onOpenUrl: _openUrl,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
