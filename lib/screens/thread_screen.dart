import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../models/status.dart';
import '../models/thread_node.dart';
import '../services/lemmy_client.dart';
import '../state/app_state.dart';
import '../widgets/thread_tree_view.dart';
import '../widgets/translation_panel.dart';
import 'compose_screen.dart';
import 'profile_screen.dart';

/// Dedicated Thread Screen ("Post by author") featuring full nested tree
/// visualization, branch collapse/expand, and sticky quick-reply bar.
class ThreadScreen extends StatefulWidget {
  const ThreadScreen({
    super.key,
    required this.appState,
    required this.focalStatus,
    this.account,
    this.initialContext,
    this.isSample = false,
    this.lemmyClientFactory,
  });

  final AppState appState;
  final Status focalStatus;

  /// Specific account that owns this thread view (defaults to `appState.activeAccount`).
  final Account? account;
  final StatusContext? initialContext;
  final bool isSample;
  final LemmyClient Function(Account account)? lemmyClientFactory;

  @override
  State<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends State<ThreadScreen> {
  final GlobalKey<ThreadTreeViewState> _treeKey = GlobalKey();
  late Status _focalStatus;
  StatusContext _context = const StatusContext(ancestors: [], descendants: []);
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _focalStatus = widget.focalStatus;
    if (widget.initialContext != null) {
      _context = widget.initialContext!;
    }
    if (!widget.isSample) {
      _loadContext();
    }
  }

  Account? get _effectiveAccount =>
      widget.account ?? widget.appState.activeAccount;

  LemmyClient _createLemmyClient(Account account) {
    if (widget.lemmyClientFactory != null) {
      return widget.lemmyClientFactory!(account);
    }
    return widget.appState.createLemmyClientFor(account);
  }

  Future<void> _loadContext() async {
    final active = _effectiveAccount;
    if (active == null) return;
    if (active.kind == ServerKind.lemmy) {
      final postId = parseLemmyPostId(_focalStatus.id);
      if (postId == null) return;
      setState(() {
        _loading = true;
        _error = null;
      });
      final client = _createLemmyClient(active);
      try {
        final ctx = await client.fetchPostComments(postId);
        if (mounted) {
          setState(() => _context = ctx);
        }
      } catch (e) {
        if (mounted) setState(() => _error = e.toString());
      } finally {
        client.close();
        if (mounted) setState(() => _loading = false);
      }
      return;
    }
    if (active.kind != ServerKind.mastodon) return;

    setState(() {
      _loading = true;
      _error = null;
    });
    final client = widget.appState.createMastodonClientFor(active);
    try {
      final ctx = await client.fetchStatusContext(_focalStatus.id);
      if (mounted) {
        setState(() => _context = ctx);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      client.close();
      if (mounted) setState(() => _loading = false);
    }
  }

  void _replaceStatusInMemory(Status updated) {
    setState(() {
      if (_focalStatus.id == updated.id) {
        _focalStatus = _focalStatus.mergeUpdated(updated);
      }
      _context = StatusContext(
        ancestors: _context.ancestors
            .map((s) => s.id == updated.id ? s.mergeUpdated(updated) : s)
            .toList(),
        descendants: _context.descendants
            .map((s) => s.id == updated.id ? s.mergeUpdated(updated) : s)
            .toList(),
      );
    });
  }

  Future<void> _toggleFavourite(Status status) async {
    if (widget.isSample) {
      _replaceStatusInMemory(
        status.copyWith(
          favourited: !status.favourited,
          favouritesCount:
              status.favouritesCount + (status.favourited ? -1 : 1),
        ),
      );
      return;
    }
    final active = _effectiveAccount;
    if (active == null || active.isReadOnly) return;
    if (active.kind == ServerKind.lemmy) {
      final client = _createLemmyClient(active);
      try {
        final postId = parseLemmyPostId(status.id);
        final commentId = parseLemmyCommentId(status.id);
        final nextScore = status.favourited ? 0 : 1;
        if (postId != null) {
          final updated = await client.votePost(postId, nextScore);
          _replaceStatusInMemory(updated);
        } else if (commentId != null) {
          final rootPostId = parseLemmyPostId(_focalStatus.id) ?? 0;
          final updated = await client.voteComment(
            commentId,
            nextScore,
            postId: rootPostId,
          );
          _replaceStatusInMemory(updated);
        }
      } finally {
        client.close();
      }
      return;
    }
    if (active.kind != ServerKind.mastodon) {
      return;
    }
    final client = widget.appState.createMastodonClientFor(active);
    try {
      final updated = await client.toggleFavourite(status);
      _replaceStatusInMemory(updated);
    } finally {
      client.close();
    }
  }

  Future<void> _toggleBoost(Status status) async {
    if (widget.isSample) {
      _replaceStatusInMemory(
        status.copyWith(
          reblogged: !status.reblogged,
          reblogsCount: status.reblogsCount + (status.reblogged ? -1 : 1),
        ),
      );
      return;
    }
    final active = _effectiveAccount;
    if (active == null ||
        active.isReadOnly ||
        active.kind != ServerKind.mastodon) {
      return;
    }
    final client = widget.appState.createMastodonClientFor(active);
    try {
      final updated = await client.toggleReblog(status);
      _replaceStatusInMemory(updated);
    } finally {
      client.close();
    }
  }

  Future<void> _toggleBookmark(Status status) async {
    if (widget.isSample) {
      _replaceStatusInMemory(status.copyWith(bookmarked: !status.bookmarked));
      return;
    }
    final active = _effectiveAccount;
    if (active == null || active.isReadOnly) return;
    if (active.kind == ServerKind.lemmy) {
      final postId = parseLemmyPostId(status.id);
      if (postId == null) return;
      final client = _createLemmyClient(active);
      try {
        final updated = await client.savePost(postId, !status.bookmarked);
        _replaceStatusInMemory(updated);
      } finally {
        client.close();
      }
      return;
    }
    if (active.kind != ServerKind.mastodon) {
      return;
    }
    final client = widget.appState.createMastodonClientFor(active);
    try {
      final updated = await client.toggleBookmark(status);
      _replaceStatusInMemory(updated);
    } finally {
      client.close();
    }
  }

  Future<void> _shareStatus(Status status) async {
    final cleanUrl = widget.appState.maybeSanitizeUrl(status.url);
    await Clipboard.setData(ClipboardData(text: cleanUrl));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Copied link: $cleanUrl')));
  }

  Future<void> _openUrl(String url) async {
    final cleanUrl = widget.appState.maybeSanitizeUrl(url);
    final uri = Uri.tryParse(cleanUrl);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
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
      account: _effectiveAccount,
      fallbackAccounts: widget.appState.accounts,
    );
  }

  void _openProfile(StatusAccount target) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          appState: widget.appState,
          viewerAccount: _effectiveAccount,
          initialAccount: target,
        ),
      ),
    );
  }

  Future<void> _openEdit(Status target) async {
    final account = _effectiveAccount;
    if (widget.isSample || account == null || !account.ownsStatus(target)) {
      return;
    }
    final updated = await Navigator.of(context).push<Status>(
      MaterialPageRoute(
        builder: (_) => ComposeScreen(
          appState: widget.appState,
          account: account,
          editStatus: target,
        ),
      ),
    );
    if (updated != null && mounted) {
      _replaceStatusInMemory(updated);
    }
  }

  Future<void> _openReply(Status target) async {
    final posted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ComposeScreen(
          appState: widget.appState,
          account: _effectiveAccount,
          replyTo: target,
          conversationStatuses: [_focalStatus, ..._context.ancestors],
          lemmyClientFactory: widget.lemmyClientFactory,
        ),
      ),
    );
    if (posted == true && !widget.isSample) {
      await _loadContext();
    }
  }

  Future<void> _openQuote(Status target) async {
    final account = _effectiveAccount;
    if (widget.isSample ||
        account == null ||
        account.isReadOnly ||
        account.kind != ServerKind.mastodon) {
      return;
    }
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ComposeScreen(
          appState: widget.appState,
          account: account,
          quoteStatus: target,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tree = buildThreadTree(focalStatus: _focalStatus, context: _context);
    final active = _effectiveAccount;

    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final l10n = AppLocalizations.of(context);
        return Scaffold(
          appBar: AppBar(
            title: Text(l10n.postBy(_focalStatus.account.effectiveName)),
            actions: [
              IconButton(
                tooltip: l10n.collapseAllBranches,
                icon: const Icon(Icons.unfold_less_rounded),
                onPressed: () => _treeKey.currentState?.collapseAll(),
              ),
              IconButton(
                tooltip: l10n.expandAllBranches,
                icon: const Icon(Icons.unfold_more_rounded),
                onPressed: () => _treeKey.currentState?.expandAll(),
              ),
            ],
          ),
          body: Column(
            children: [
              if (_loading) const LinearProgressIndicator(minHeight: 2),
              if (_error != null)
                MaterialBanner(
                  content: Text(_error!),
                  actions: [
                    TextButton(
                      onPressed: _loadContext,
                      child: Text(l10n.retry),
                    ),
                  ],
                ),
              Expanded(
                child: ThreadTreeView(
                  key: _treeKey,
                  tree: tree,
                  sanitizeLinks: widget.appState.settings.sanitizeLinks,
                  currentUserName: active?.displayName ?? '',
                  currentUserAvatar: active?.avatarUrl ?? '',
                  onReply: _openReply,
                  onBoost: _toggleBoost,
                  onQuote:
                      widget.isSample ||
                          active == null ||
                          active.isReadOnly ||
                          active.kind != ServerKind.mastodon
                      ? null
                      : _openQuote,
                  onFavourite: _toggleFavourite,
                  onBookmark: _toggleBookmark,
                  canEdit: widget.isSample || active == null
                      ? (_) => false
                      : active.ownsStatus,
                  onEdit: widget.isSample ? null : _openEdit,
                  onShare: _shareStatus,
                  onTranslate: (status) => _translateStatus(status),
                  onTranslatePickLanguage: (status) =>
                      _translateStatus(status, pickLanguage: true),
                  translationService: widget.appState.translationService,
                  onOpenUrl: _openUrl,
                  onOpenProfile: _openProfile,
                  onRefresh: widget.isSample ? null : _loadContext,
                  onSelectStatus: (status) {
                    if (status.id == _focalStatus.id) return;
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ThreadScreen(
                          appState: widget.appState,
                          account: _effectiveAccount,
                          focalStatus: status,
                          initialContext: widget.isSample ? _context : null,
                          isSample: widget.isSample,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
