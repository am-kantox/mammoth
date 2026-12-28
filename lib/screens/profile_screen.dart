import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/html_text_parser.dart';
import '../core/time_formatter.dart';
import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../models/status.dart';
import '../services/mastodon_client.dart';
import '../services/translation_service.dart';
import '../state/app_state.dart';
import '../theme/mammoth_theme.dart';
import '../widgets/image_viewer_dialog.dart';
import '../widgets/post_body.dart';
import '../widgets/thread_post_tile.dart';
import '../widgets/translation_panel.dart';
import 'compose_screen.dart';
import 'thread_screen.dart';

enum _ProfileFeedFilter { posts, postsAndReplies, media }

/// Displays a Fediverse user's profile: banner, avatar, bio, metadata fields,
/// follower/following/post counts, follow/unfollow control, and their posts.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.appState,
    required this.initialAccount,
    this.viewerAccount,
    this.clientFactory,
  });

  final AppState appState;
  final StatusAccount initialAccount;
  final Account? viewerAccount;
  final MastodonClient Function(Account account)? clientFactory;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final ScrollController _scrollController = ScrollController();

  AccountProfile? _profile;
  AccountRelationship? _relationship;
  List<Status> _statuses = const [];
  _ProfileFeedFilter _filter = _ProfileFeedFilter.posts;
  bool _loadingProfile = true;
  bool _loadingStatuses = true;
  bool _loadingMore = false;
  bool _togglingFollow = false;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadAll();
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  Account? get _effectiveViewer {
    if (widget.viewerAccount != null &&
        widget.viewerAccount!.kind == ServerKind.mastodon) {
      return widget.viewerAccount;
    }
    final active = widget.appState.activeAccount;
    if (active != null && active.kind == ServerKind.mastodon) {
      return active;
    }
    final mastodon = widget.appState.accounts
        .where((a) => a.kind == ServerKind.mastodon)
        .toList(growable: false);
    return mastodon.isNotEmpty ? mastodon.first : null;
  }

  MastodonClient _createClient() {
    final viewer = _effectiveViewer;
    if (viewer != null && widget.clientFactory != null) {
      return widget.clientFactory!(viewer);
    }
    if (viewer != null) {
      return widget.appState.createMastodonClientFor(viewer);
    }
    return widget.appState.createMastodonClient();
  }

  StatusAccount get _displayAccount =>
      _profile?.account ?? widget.initialAccount;

  bool get _isOwnProfile {
    final viewer = _effectiveViewer;
    if (viewer == null) return false;
    final targetAcct = _displayAccount.acct.toLowerCase();
    return targetAcct == viewer.acct.toLowerCase() ||
        targetAcct == viewer.username.toLowerCase();
  }

  void _onScroll() {
    if (!_scrollController.hasClients ||
        _loadingStatuses ||
        _loadingMore ||
        !_hasMore) {
      return;
    }
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 320) {
      _loadMoreStatuses();
    }
  }

  Future<void> _loadAll() async {
    setState(() {
      _loadingProfile = true;
      _loadingStatuses = true;
      _error = null;
    });

    final client = _createClient();
    try {
      AccountProfile? fetchedProfile;
      final id = widget.initialAccount.id.trim();
      if (id.isNotEmpty) {
        try {
          fetchedProfile = await client.fetchAccount(id);
        } catch (_) {
          if (widget.initialAccount.acct.trim().isNotEmpty) {
            fetchedProfile = await client.lookupAccount(
              widget.initialAccount.acct,
            );
          } else {
            rethrow;
          }
        }
      } else if (widget.initialAccount.acct.trim().isNotEmpty) {
        fetchedProfile = await client.lookupAccount(widget.initialAccount.acct);
      }

      if (!mounted) return;
      final resolvedId = fetchedProfile?.account.id ?? id;
      setState(() {
        _profile = fetchedProfile;
        _loadingProfile = false;
      });

      final viewer = _effectiveViewer;
      final canQueryRelationship =
          viewer != null &&
          !viewer.isReadOnly &&
          !_isOwnProfile &&
          resolvedId.isNotEmpty;

      await Future.wait([
        if (canQueryRelationship)
          client.fetchRelationship(resolvedId).then((rel) {
            if (mounted) setState(() => _relationship = rel);
          }).catchError((_) {}),
        if (resolvedId.isNotEmpty)
          _fetchStatusesWithClient(client, resolvedId, append: false),
      ]);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loadingProfile = false;
          _loadingStatuses = false;
        });
      }
    } finally {
      client.close();
    }
  }

  Future<void> _fetchStatusesWithClient(
    MastodonClient client,
    String accountId, {
    required bool append,
  }) async {
    final maxId = append && _statuses.isNotEmpty ? _statuses.last.id : null;
    try {
      final fetched = await client.fetchAccountStatuses(
        accountId,
        limit: 20,
        maxId: maxId,
        excludeReplies: _filter == _ProfileFeedFilter.posts,
        onlyMedia: _filter == _ProfileFeedFilter.media,
      );
      if (!mounted) return;
      setState(() {
        if (append) {
          final existing = _statuses.map((s) => s.id).toSet();
          _statuses = [
            ..._statuses,
            ...fetched.where((s) => existing.add(s.id)),
          ];
        } else {
          _statuses = fetched;
        }
        _hasMore = fetched.length >= 20;
        _loadingStatuses = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          if (!append) _error = e.toString();
          _loadingStatuses = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<void> _reloadStatuses() async {
    final accountId = _displayAccount.id.trim();
    if (accountId.isEmpty) return;
    setState(() {
      _loadingStatuses = true;
      _hasMore = true;
    });
    final client = _createClient();
    try {
      await _fetchStatusesWithClient(client, accountId, append: false);
    } finally {
      client.close();
    }
  }

  Future<void> _loadMoreStatuses() async {
    final accountId = _displayAccount.id.trim();
    if (accountId.isEmpty || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    final client = _createClient();
    try {
      await _fetchStatusesWithClient(client, accountId, append: true);
    } finally {
      client.close();
    }
  }

  Future<void> _toggleFollow() async {
    final viewer = _effectiveViewer;
    final accountId = _displayAccount.id.trim();
    if (viewer == null ||
        viewer.isReadOnly ||
        accountId.isEmpty ||
        _togglingFollow) {
      return;
    }
    setState(() => _togglingFollow = true);
    final client = _createClient();
    try {
      final isCurrentlyFollowing =
          (_relationship?.following ?? false) ||
          (_relationship?.requested ?? false);
      final updated = isCurrentlyFollowing
          ? await client.unfollowAccount(accountId)
          : await client.followAccount(accountId);
      if (mounted) {
        setState(() => _relationship = updated);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Action failed: $e')));
      }
    } finally {
      client.close();
      if (mounted) setState(() => _togglingFollow = false);
    }
  }

  void _replaceStatus(Status updated) {
    setState(() {
      _statuses = _statuses
          .map((s) => s.id == updated.id ? updated : s)
          .toList(growable: false);
    });
  }

  Future<void> _toggleFavourite(Status status) async {
    final viewer = _effectiveViewer;
    if (viewer == null || viewer.isReadOnly) return;
    final client = _createClient();
    try {
      final updated = await client.toggleFavourite(status);
      _replaceStatus(updated);
    } finally {
      client.close();
    }
  }

  Future<void> _toggleBoost(Status status) async {
    final viewer = _effectiveViewer;
    if (viewer == null || viewer.isReadOnly) return;
    final client = _createClient();
    try {
      final updated = await client.toggleReblog(status);
      _replaceStatus(updated);
    } finally {
      client.close();
    }
  }

  Future<void> _toggleBookmark(Status status) async {
    final viewer = _effectiveViewer;
    if (viewer == null || viewer.isReadOnly) return;
    final client = _createClient();
    try {
      final updated = await client.toggleBookmark(status);
      _replaceStatus(updated);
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
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Copied clean link: $clean')));
  }

  Future<void> _translateStatus(
    Status status, {
    bool pickLanguage = false,
  }) async {
    final service = widget.appState.translationService;
    final existing = service.stateFor(status.id);
    if (!pickLanguage && existing != null && existing.hasOutput) {
      service.clearTranslation(status.id);
      return;
    }
    var targetLang = widget.appState.settings.translationTargetLanguage;
    if (pickLanguage) {
      final chosen = await showTranslationLanguagePicker(
        context,
        currentCode: existing?.targetLang ?? targetLang,
      );
      if (chosen == null || !mounted) return;
      targetLang = chosen;
    }
    await service.translateStatus(
      status: status,
      targetLang: targetLang,
      settings: widget.appState.settings,
      account: _effectiveViewer,
    );
  }

  void _openThread(Status status) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ThreadScreen(
          appState: widget.appState,
          account: _effectiveViewer,
          focalStatus: status,
        ),
      ),
    );
  }

  void _openOtherProfile(StatusAccount acct) {
    if (acct.id.isNotEmpty && acct.id == _displayAccount.id) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          appState: widget.appState,
          viewerAccount: _effectiveViewer,
          initialAccount: acct,
          clientFactory: widget.clientFactory,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    final acct = _displayAccount;
    final profile = _profile;
    final viewer = _effectiveViewer;
    final canFollow =
        viewer != null && !viewer.isReadOnly && !_isOwnProfile && acct.id.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(acct.effectiveName),
        actions: [
          if (acct.url.isNotEmpty)
            IconButton(
              tooltip: l10n.openInBrowser,
              icon: const Icon(Icons.open_in_new_rounded, size: 20),
              onPressed: () => _openUrl(acct.url),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadAll,
        child: CustomScrollView(
          controller: _scrollController,
          slivers: [
            if (_loadingProfile || _loadingStatuses)
              const SliverToBoxAdapter(
                child: LinearProgressIndicator(minHeight: 2),
              ),
            SliverToBoxAdapter(
              child: _buildHeader(
                context,
                palette: palette,
                acct: acct,
                profile: profile,
                canFollow: canFollow,
              ),
            ),
            if (_error != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _error!,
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
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: SegmentedButton<_ProfileFeedFilter>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: _ProfileFeedFilter.posts,
                      label: Text(l10n.posts),
                    ),
                    ButtonSegment(
                      value: _ProfileFeedFilter.postsAndReplies,
                      label: Text(l10n.replies),
                    ),
                    ButtonSegment(
                      value: _ProfileFeedFilter.media,
                      label: Text(l10n.media),
                    ),
                  ],
                  selected: {_filter},
                  onSelectionChanged: (set) {
                    setState(() => _filter = set.first);
                    _reloadStatuses();
                  },
                ),
              ),
            ),
            if (_statuses.isEmpty && !_loadingStatuses)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  child: Center(
                    child: Text(
                      l10n.noPostsToShow,
                      style: TextStyle(color: palette.textSecondary),
                    ),
                  ),
                ),
              )
            else
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    if (index == _statuses.length) {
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
                                  onPressed: _loadMoreStatuses,
                                  child: Text(l10n.loadOlderPosts),
                                ),
                        ),
                      );
                    }
                    final status = _statuses[index];
                    return Column(
                      children: [
                        _ProfileStatusTile(
                          status: status,
                          sanitizeLinks: widget.appState.settings.sanitizeLinks,
                          onTap: () => _openThread(status),
                          onOpenProfile: _openOtherProfile,
                          onReply: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ComposeScreen(
                                appState: widget.appState,
                                account: viewer,
                                replyTo: status,
                              ),
                            ),
                          ),
                          onBoost: () => _toggleBoost(status),
                          onFavourite: () => _toggleFavourite(status),
                          onBookmark: () => _toggleBookmark(status),
                          onShare: () => _shareStatus(status),
                          onTranslate: () => _translateStatus(status),
                          onTranslatePickLanguage: () =>
                              _translateStatus(status, pickLanguage: true),
                          translationService:
                              widget.appState.translationService,
                          onOpenUrl: _openUrl,
                        ),
                        const Divider(height: 1),
                      ],
                    );
                  },
                  childCount: _statuses.length + (_hasMore ? 1 : 0),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context, {
    required MammothPalette palette,
    required StatusAccount acct,
    required AccountProfile? profile,
    required bool canFollow,
  }) {
    final l10n = AppLocalizations.of(context);
    final headerUrl = profile?.headerUrl ?? '';
    final rel = _relationship;
    final isFollowing = rel?.following ?? false;
    final isRequested = rel?.requested ?? false;

    return Container(
      color: palette.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (headerUrl.isNotEmpty)
            GestureDetector(
              onTap: () => showImageViewer(
                context,
                attachments: [
                  MediaAttachment(
                    id: 'header_${acct.id}',
                    type: 'image',
                    url: headerUrl,
                    previewUrl: headerUrl,
                  ),
                ],
              ),
              child: SizedBox(
                height: 140,
                width: double.infinity,
                child: NetworkImageWithPlaceholder(
                  url: headerUrl,
                  fit: BoxFit.cover,
                  hideOnError: true,
                ),
              ),
            )
          else
            Container(
              height: 64,
              width: double.infinity,
              color: palette.surfaceElevated,
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    GestureDetector(
                      onTap: acct.avatarUrl.isNotEmpty
                          ? () => showImageViewer(
                              context,
                              attachments: [
                                MediaAttachment(
                                  id: 'avatar_${acct.id}',
                                  type: 'image',
                                  url: acct.avatarUrl,
                                  previewUrl: acct.avatarUrl,
                                ),
                              ],
                            )
                          : null,
                      child: AccountAvatar(
                        name: acct.effectiveName,
                        imageUrl: acct.avatarUrl,
                        radius: 30,
                      ),
                    ),
                    const Spacer(),
                    if (canFollow)
                      isFollowing || isRequested
                          ? OutlinedButton(
                              key: const Key('profile_follow_button'),
                              onPressed: _togglingFollow ? null : _toggleFollow,
                              child: Text(
                                isRequested ? l10n.requested : l10n.following,
                              ),
                            )
                          : FilledButton(
                              key: const Key('profile_follow_button'),
                              onPressed: _togglingFollow ? null : _toggleFollow,
                              child: Text(l10n.follow),
                            ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      acct.effectiveName,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: palette.textPrimary,
                      ),
                    ),
                    if (profile?.bot == true)
                      _Badge(label: 'BOT', palette: palette),
                    if (profile?.locked == true)
                      _Badge(label: 'Locked', palette: palette),
                    if (rel?.followedBy == true)
                      _Badge(label: l10n.followsYou, palette: palette),
                  ],
                ),
                const SizedBox(height: 2),
                SelectableText(
                  acct.handle,
                  style: TextStyle(
                    fontSize: 13,
                    color: palette.textSecondary,
                  ),
                ),
                if (profile != null && profile.noteHtml.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _buildHtmlText(
                    profile.noteHtml,
                    palette: palette,
                    fontSize: 14,
                  ),
                ],
                if (profile != null && profile.fields.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    decoration: BoxDecoration(
                      color: palette.surfaceElevated,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: palette.border),
                    ),
                    child: Column(
                      children: [
                        for (var i = 0; i < profile.fields.length; i++) ...[
                          if (i > 0) Divider(height: 1, color: palette.border),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 110,
                                  child: Text(
                                    profile.fields[i].name,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: palette.textSecondary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Row(
                                    children: [
                                      if (profile.fields[i].isVerified) ...[
                                        Icon(
                                          Icons.verified_rounded,
                                          size: 14,
                                          color: palette.accent,
                                        ),
                                        const SizedBox(width: 4),
                                      ],
                                      Expanded(
                                        child: _buildHtmlText(
                                          profile.fields[i].valueHtml,
                                          palette: palette,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                if (profile != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _StatCounter(
                        count: profile.statusesCount,
                        label: l10n.posts,
                        palette: palette,
                      ),
                      const SizedBox(width: 18),
                      _StatCounter(
                        count: profile.followingCount,
                        label: l10n.following,
                        palette: palette,
                      ),
                      const SizedBox(width: 18),
                      _StatCounter(
                        count: profile.followersCount,
                        label: l10n.followers,
                        palette: palette,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
        ],
      ),
    );
  }

  Widget _buildHtmlText(
    String html, {
    required MammothPalette palette,
    required double fontSize,
  }) {
    final baseStyle = TextStyle(
      color: palette.textPrimary,
      fontSize: fontSize,
      height: 1.38,
    );
    final linkStyle = baseStyle.copyWith(
      color: palette.accent,
      decoration: TextDecoration.underline,
      decorationColor: palette.accent.withValues(alpha: 0.5),
    );
    final spans = parseActivityPubHtml(
      html: html,
      baseStyle: baseStyle,
      linkStyle: linkStyle,
      sanitizeLinks: widget.appState.settings.sanitizeLinks,
      onLinkTap: _openUrl,
    );
    return Text.rich(TextSpan(children: spans));
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.palette});

  final String label;
  final MammothPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: palette.surfaceElevated,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: palette.border),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: palette.textSecondary,
        ),
      ),
    );
  }
}

class _StatCounter extends StatelessWidget {
  const _StatCounter({
    required this.count,
    required this.label,
    required this.palette,
  });

  final int count;
  final String label;
  final MammothPalette palette;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$count',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13.5,
            color: palette.textPrimary,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(fontSize: 13, color: palette.textSecondary),
        ),
      ],
    );
  }
}

class _ProfileStatusTile extends StatelessWidget {
  const _ProfileStatusTile({
    required this.status,
    required this.sanitizeLinks,
    required this.onTap,
    required this.onOpenProfile,
    this.onReply,
    this.onBoost,
    this.onFavourite,
    this.onBookmark,
    this.onShare,
    this.onTranslate,
    this.onTranslatePickLanguage,
    this.translationService,
    this.onOpenUrl,
  });

  final Status status;
  final bool sanitizeLinks;
  final VoidCallback onTap;
  final void Function(StatusAccount account) onOpenProfile;
  final VoidCallback? onReply;
  final VoidCallback? onBoost;
  final VoidCallback? onFavourite;
  final VoidCallback? onBookmark;
  final VoidCallback? onShare;
  final VoidCallback? onTranslate;
  final VoidCallback? onTranslatePickLanguage;
  final TranslationService? translationService;
  final void Function(String url)? onOpenUrl;

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (status.rebloggedBy != null) ...[
              Row(
                children: [
                  Icon(Icons.repeat_rounded, size: 14, color: palette.accent),
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: () => onOpenProfile(status.rebloggedBy!),
                    child: Text(
                      '${status.rebloggedBy!.effectiveName} boosted',
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
            ],
            Row(
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onOpenProfile(status.account),
                  child: AccountAvatar(
                    name: status.account.effectiveName,
                    imageUrl: status.account.avatarUrl,
                    radius: 16,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onOpenProfile(status.account),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          status.account.effectiveName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '${status.account.handle} · ${formatRelativeTime(status.createdAt)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            PostBody(
              status: status,
              sanitizeLinks: sanitizeLinks,
              onOpenUrl: onOpenUrl,
              translationService: translationService,
              onPickTranslationLanguage: onTranslatePickLanguage,
            ),
            const SizedBox(height: 6),
            PostActionBar(
              status: status,
              onReply: onReply,
              onBoost: onBoost,
              onFavourite: onFavourite,
              onBookmark: onBookmark,
              onTranslate: onTranslate,
              onTranslatePickLanguage: onTranslatePickLanguage,
              isTranslated:
                  translationService?.stateFor(status.id)?.hasOutput ?? false,
              onShare: onShare,
            ),
          ],
        ),
      ),
    );
  }
}
