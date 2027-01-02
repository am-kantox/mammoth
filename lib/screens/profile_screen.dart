import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/e2ee_service.dart';
import '../core/html_text_parser.dart';
import '../core/time_formatter.dart';
import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../models/amic_models.dart';
import '../models/status.dart';
import '../services/amic_client.dart';
import '../services/e2ee_key_store.dart';
import '../services/mastodon_client.dart';
import '../services/translation_service.dart';
import '../state/app_state.dart';
import '../theme/mammoth_theme.dart';
import '../widgets/handle_name_text.dart';
import '../widgets/image_viewer_dialog.dart';
import '../widgets/mobile_gestures.dart';
import '../widgets/post_body.dart';
import '../widgets/thread_post_tile.dart';
import '../widgets/translation_panel.dart';
import 'compose_screen.dart';
import 'thread_screen.dart';

enum _ProfileFeedFilter { posts, postsAndReplies, media }

class _ServerUserNote {
  const _ServerUserNote({
    required this.account,
    required this.note,
    this.remoteAccountId,
    this.amicActor,
  });

  final Account account;
  final String note;
  final String? remoteAccountId;
  final String? amicActor;
}

/// Displays a Fediverse user's profile: banner, avatar, bio, metadata fields,
/// follower/following/post counts, follow/unfollow control, personal notes from
/// all connected servers (including Amic), and their posts.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.appState,
    required this.initialAccount,
    this.viewerAccount,
    this.clientFactory,
    this.amicClientFactory,
  });

  final AppState appState;
  final StatusAccount initialAccount;
  final Account? viewerAccount;
  final MastodonClient Function(Account account)? clientFactory;
  final AmicClient Function(Account account)? amicClientFactory;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final ScrollController _scrollController = ScrollController();

  AccountProfile? _profile;
  AccountRelationship? _relationship;
  List<Status> _statuses = const [];
  final Map<String, _ServerUserNote> _notesByAccountId = {};
  final Map<
    String,
    ({
      Account account,
      AccountRelationship relationship,
      String remoteAccountId,
    })
  >
  _relationshipsByAccountId = {};
  _ProfileFeedFilter _filter = _ProfileFeedFilter.posts;
  bool _loadingProfile = true;
  bool _loadingStatuses = true;
  bool _loadingNotes = false;
  bool _loadingMore = false;
  bool _togglingFollow = false;
  bool _savingNote = false;
  bool _savingModeration = false;
  E2eePublicKey? _peerE2eeKey;
  PinnedPeerKey? _pinnedPeerKey;
  bool _peerKeyChanged = false;
  bool _hasMore = true;
  String? _nextMaxId;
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

  MastodonClient _createMastodonClientFor(Account account) {
    if (widget.clientFactory != null) {
      return widget.clientFactory!(account);
    }
    return widget.appState.createMastodonClientFor(account);
  }

  AmicClient _createAmicClientFor(Account account) {
    if (widget.amicClientFactory != null) {
      return widget.amicClientFactory!(account);
    }
    return widget.appState.createAmicClientFor(account);
  }

  MastodonClient _createClient() {
    final viewer = _effectiveViewer;
    if (viewer != null) {
      return _createMastodonClientFor(viewer);
    }
    return widget.appState.createMastodonClient();
  }

  StatusAccount get _displayAccount =>
      _profile?.account ?? widget.initialAccount;

  String _normalizeActorUrl(String raw) {
    var trimmed = raw.trim().toLowerCase();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  /// Canonical lowercase `user@host` handle of the viewed profile.
  String get _canonicalHandle {
    final acct = _displayAccount;
    final raw = acct.acct.trim().replaceFirst(RegExp(r'^@'), '');
    if (raw.contains('@')) return raw.toLowerCase();
    final urlHost = Uri.tryParse(acct.url)?.host ?? '';
    final host = urlHost.isNotEmpty ? urlHost : (_effectiveViewer?.host ?? '');
    final user = raw.isNotEmpty ? raw : acct.username.trim();
    if (user.isNotEmpty && host.isNotEmpty) {
      return '$user@$host'.toLowerCase();
    }
    return user.toLowerCase();
  }

  String get _canonicalDisplayHandle => _canonicalHandle.isNotEmpty
      ? '@$_canonicalHandle'
      : _displayAccount.handle;

  bool _isSameAsAccount(Account account) {
    final targetHandle = _canonicalHandle;
    final accHandle = account.fullHandle
        .trim()
        .replaceFirst(RegExp(r'^@'), '')
        .toLowerCase();
    if (targetHandle.isNotEmpty && targetHandle == accHandle) return true;
    final targetUrl = _normalizeActorUrl(_displayAccount.url);
    final accUrl = _normalizeActorUrl(account.actorId);
    return targetUrl.isNotEmpty && targetUrl == accUrl;
  }

  bool get _isOwnProfile {
    final viewer = _effectiveViewer;
    if (viewer == null) return false;
    final targetAcct = _displayAccount.acct.toLowerCase();
    return targetAcct == viewer.acct.toLowerCase() ||
        targetAcct == viewer.username.toLowerCase() ||
        _isSameAsAccount(viewer);
  }

  /// All connected authenticated accounts (Mastodon and Amic) that can store a
  /// personal note about the viewed user.
  List<Account> get _noteEligibleAccounts {
    final result = <Account>[];
    final seenIds = <String>{};
    void maybeAdd(Account account) {
      if (!seenIds.add(account.id)) return;
      if (account.isReadOnly) return;
      if (account.kind == ServerKind.amic &&
          (account.sessionCookie == null || account.sessionCookie!.isEmpty)) {
        return;
      }
      if (_isSameAsAccount(account)) return;
      result.add(account);
    }

    for (final account in widget.appState.accounts) {
      maybeAdd(account);
    }
    if (widget.viewerAccount != null) {
      maybeAdd(widget.viewerAccount!);
    }
    return result;
  }

  /// All connected authenticated Mastodon accounts that can mute/block this user.
  List<Account> get _moderationEligibleAccounts => _noteEligibleAccounts
      .where((a) => a.kind == ServerKind.mastodon)
      .toList(growable: false);

  bool _matchesAmicItem(AmicApprovedItem item) {
    final targetHandle = _canonicalHandle;
    final itemHandle = item.handle
        .trim()
        .replaceFirst(RegExp(r'^@'), '')
        .toLowerCase();
    if (targetHandle.isNotEmpty &&
        itemHandle.isNotEmpty &&
        itemHandle == targetHandle) {
      return true;
    }
    final itemActor = item.actor.trim();
    final itemActorAsHandle = itemActor
        .replaceFirst(RegExp(r'^@'), '')
        .toLowerCase();
    if (targetHandle.isNotEmpty && itemActorAsHandle == targetHandle) {
      return true;
    }
    final targetUrl = _normalizeActorUrl(_displayAccount.url);
    final itemActorUrl = _normalizeActorUrl(itemActor);
    if (targetUrl.isNotEmpty &&
        itemActorUrl.isNotEmpty &&
        targetUrl == itemActorUrl) {
      return true;
    }
    if (targetHandle.contains('@')) {
      final parts = targetHandle.split('@');
      if (parts.length == 2) {
        final user = parts[0];
        final host = parts[1];
        if (itemActorUrl == 'https://$host/users/$user' ||
            itemActorUrl == 'https://$host/@$user') {
          return true;
        }
      }
    }
    return false;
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

      if (fetchedProfile != null) {
        final discoveredKey = await E2eeKeyStore.extractPublicKeyFromProfile(
          fetchedProfile,
        );
        if (discoveredKey != null && mounted) {
          final observed = await widget.appState.e2eeKeyStore.observePeerKey(
            _canonicalHandle,
            discoveredKey,
          );
          if (mounted) {
            setState(() {
              _peerE2eeKey = discoveredKey;
              _pinnedPeerKey = observed.pinned;
              _peerKeyChanged = observed.keyChanged;
            });
          }
        }
      }

      final viewer = _effectiveViewer;
      final canQueryRelationship =
          viewer != null &&
          !viewer.isReadOnly &&
          !_isOwnProfile &&
          resolvedId.isNotEmpty;

      await Future.wait([
        if (canQueryRelationship)
          client
              .fetchRelationship(resolvedId)
              .then((rel) {
                if (!mounted) return;
                setState(() {
                  _relationship = rel;
                  if (rel != null) {
                    _relationshipsByAccountId[viewer.id] = (
                      account: viewer,
                      relationship: rel,
                      remoteAccountId: resolvedId,
                    );
                    _notesByAccountId[viewer.id] = _ServerUserNote(
                      account: viewer,
                      note: rel.note.trim(),
                      remoteAccountId: resolvedId,
                    );
                  }
                });
              })
              .catchError((_) {}),
        _loadNotesFromOtherServers(
          viewerAccountId: canQueryRelationship ? viewer.id : null,
        ),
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

  Future<void> _loadNotesFromOtherServers({String? viewerAccountId}) async {
    final eligible = _noteEligibleAccounts
        .where((a) => a.id != viewerAccountId)
        .toList(growable: false);
    if (eligible.isEmpty) return;

    if (mounted) setState(() => _loadingNotes = true);

    Future<void> fetchForAccount(Account account) async {
      if (account.kind == ServerKind.amic) {
        final amicClient = _createAmicClientFor(account);
        try {
          final approved = await amicClient.fetchApproved();
          AmicApprovedItem? matched;
          for (final item in approved.items) {
            if (_matchesAmicItem(item)) {
              matched = item;
              break;
            }
          }
          if (!mounted) return;
          setState(() {
            _notesByAccountId[account.id] = _ServerUserNote(
              account: account,
              note: matched?.note?.trim() ?? '',
              amicActor: matched?.actor,
            );
          });
        } catch (_) {
          // Best-effort: other connected servers may be unreachable or unauthorized.
        } finally {
          amicClient.close();
        }
        return;
      }

      // Connected Mastodon server other than the primary viewer.
      final handle = _canonicalHandle;
      if (handle.isEmpty) return;
      final mastodonClient = _createMastodonClientFor(account);
      try {
        final remoteProfile = await mastodonClient.lookupAccount(handle);
        final remoteId = remoteProfile.account.id.trim();
        if (remoteId.isEmpty) return;
        final rel = await mastodonClient.fetchRelationship(remoteId);
        if (!mounted) return;
        setState(() {
          if (rel != null) {
            _relationshipsByAccountId[account.id] = (
              account: account,
              relationship: rel,
              remoteAccountId: remoteId,
            );
          }
          _notesByAccountId[account.id] = _ServerUserNote(
            account: account,
            note: rel?.note.trim() ?? '',
            remoteAccountId: remoteId,
          );
        });
      } catch (_) {
        // Remote user may not yet be federated on this server.
      } finally {
        mastodonClient.close();
      }
    }

    try {
      await Future.wait(eligible.map(fetchForAccount));
    } finally {
      if (mounted) setState(() => _loadingNotes = false);
    }
  }

  Future<void> _saveNoteForAccount(Account account, String noteText) async {
    final trimmed = noteText.trim();
    setState(() => _savingNote = true);
    try {
      if (account.kind == ServerKind.amic) {
        final amicClient = _createAmicClientFor(account);
        try {
          final existing = _notesByAccountId[account.id];
          final actorTarget = (existing?.amicActor?.isNotEmpty == true)
              ? existing!.amicActor!
              : (_displayAccount.url.trim().isNotEmpty
                    ? _displayAccount.url.trim()
                    : _canonicalDisplayHandle);
          try {
            await amicClient.setApprovedNote(actor: actorTarget, note: trimmed);
          } on AmicApiException catch (e) {
            if (e.statusCode == 404 && trimmed.isNotEmpty) {
              await amicClient.approveSuggestion(actorTarget);
              await amicClient.setApprovedNote(
                actor: actorTarget,
                note: trimmed,
              );
            } else {
              rethrow;
            }
          }
          if (mounted) {
            setState(() {
              _notesByAccountId[account.id] = _ServerUserNote(
                account: account,
                note: trimmed,
                amicActor: actorTarget,
              );
            });
          }
        } finally {
          amicClient.close();
        }
        return;
      }

      // Mastodon server
      final client = _createMastodonClientFor(account);
      try {
        var remoteId = _notesByAccountId[account.id]?.remoteAccountId;
        if (remoteId == null || remoteId.isEmpty) {
          if (_effectiveViewer?.id == account.id &&
              _displayAccount.id.trim().isNotEmpty) {
            remoteId = _displayAccount.id.trim();
          } else {
            final handle = _canonicalHandle;
            try {
              final found = await client.lookupAccount(handle);
              remoteId = found.account.id.trim();
            } catch (_) {
              final search = await client.search(
                _canonicalDisplayHandle,
                type: 'accounts',
                resolve: true,
                limit: 1,
              );
              if (search.accounts.isNotEmpty) {
                remoteId = search.accounts.first.id.trim();
              }
            }
          }
        }
        if (remoteId == null || remoteId.isEmpty) {
          throw StateError(
            'Could not resolve $_canonicalDisplayHandle on ${account.host}',
          );
        }
        final updatedRel = await client.setAccountNote(remoteId, trimmed);
        if (mounted) {
          setState(() {
            if (_effectiveViewer?.id == account.id) {
              _relationship = updatedRel;
            }
            _notesByAccountId[account.id] = _ServerUserNote(
              account: account,
              note: updatedRel.note.trim(),
              remoteAccountId: remoteId,
            );
          });
        }
      } finally {
        client.close();
      }
    } finally {
      if (mounted) setState(() => _savingNote = false);
    }
  }

  Future<void> _openNoteEditor({Account? initialAccount}) async {
    final eligible = _noteEligibleAccounts;
    if (eligible.isEmpty || _savingNote) return;

    final l10n = AppLocalizations.of(context);
    final selectedAccount =
        initialAccount ??
        eligible.firstWhere(
          (a) => a.id == _effectiveViewer?.id,
          orElse: () => eligible.first,
        );

    final existingNotes = <String, String>{
      for (final a in eligible) a.id: _notesByAccountId[a.id]?.note ?? '',
    };

    final result =
        await showMammothBottomSheet<({Account account, String note})>(
          context: context,
          builder: (_) => _NoteEditorDialog(
            handle: _canonicalDisplayHandle,
            accounts: eligible,
            initialAccount: selectedAccount,
            existingNotes: existingNotes,
          ),
        );

    if (result == null || !mounted) return;
    try {
      await _saveNoteForAccount(result.account, result.note);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.noteSaved)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Action failed: $e')));
      }
    }
  }

  Future<String> _resolveMastodonAccountIdFor(
    Account account,
    MastodonClient client,
  ) async {
    final cached =
        _relationshipsByAccountId[account.id]?.remoteAccountId ??
        _notesByAccountId[account.id]?.remoteAccountId;
    if (cached != null && cached.isNotEmpty) return cached;
    if (_effectiveViewer?.id == account.id &&
        _displayAccount.id.trim().isNotEmpty) {
      return _displayAccount.id.trim();
    }
    final handle = _canonicalHandle;
    try {
      final found = await client.lookupAccount(handle);
      if (found.account.id.trim().isNotEmpty) return found.account.id.trim();
    } catch (_) {
      final search = await client.search(
        _canonicalDisplayHandle,
        type: 'accounts',
        resolve: true,
        limit: 1,
      );
      if (search.accounts.isNotEmpty) {
        return search.accounts.first.id.trim();
      }
    }
    throw StateError(
      'Could not resolve $_canonicalDisplayHandle on ${account.host}',
    );
  }

  Future<void> _applyModerationAction({
    required Account account,
    required String action,
    bool muteNotifications = true,
    int muteDuration = 0,
  }) async {
    setState(() => _savingModeration = true);
    final client = _createMastodonClientFor(account);
    try {
      final remoteId = await _resolveMastodonAccountIdFor(account, client);
      final AccountRelationship updated;
      switch (action) {
        case 'mute':
          updated = await client.muteAccount(
            remoteId,
            notifications: muteNotifications,
            duration: muteDuration,
          );
        case 'unmute':
          updated = await client.unmuteAccount(remoteId);
        case 'block':
          updated = await client.blockAccount(remoteId);
        case 'unblock':
          updated = await client.unblockAccount(remoteId);
        default:
          return;
      }
      if (mounted) {
        setState(() {
          if (_effectiveViewer?.id == account.id) {
            _relationship = updated;
          }
          _relationshipsByAccountId[account.id] = (
            account: account,
            relationship: updated,
            remoteAccountId: remoteId,
          );
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Action failed: $e')));
      }
    } finally {
      client.close();
      if (mounted) setState(() => _savingModeration = false);
    }
  }

  Future<void> _openModerationDialog({Account? initialAccount}) async {
    final eligible = _moderationEligibleAccounts;
    if (eligible.isEmpty || _savingModeration) return;
    final selected =
        initialAccount ??
        eligible.firstWhere(
          (a) => a.id == _effectiveViewer?.id,
          orElse: () => eligible.first,
        );

    final result =
        await showDialog<
          ({Account account, String action, bool notifications, int duration})
        >(
          context: context,
          builder: (_) => _ModerationDialog(
            handle: _canonicalDisplayHandle,
            accounts: eligible,
            initialAccount: selected,
            relationships: {
              for (final e in _relationshipsByAccountId.entries)
                e.key: e.value.relationship,
            },
          ),
        );

    if (result == null || !mounted) return;
    await _applyModerationAction(
      account: result.account,
      action: result.action,
      muteNotifications: result.notifications,
      muteDuration: result.duration,
    );
  }

  Future<void> _fetchStatusesWithClient(
    MastodonClient client,
    String accountId, {
    required bool append,
  }) async {
    final maxId = append ? _nextMaxId : null;
    try {
      final page = await client.fetchAccountStatusesPage(
        accountId,
        limit: 20,
        maxId: maxId,
        excludeReplies: _filter == _ProfileFeedFilter.posts,
        onlyMedia: _filter == _ProfileFeedFilter.media,
      );
      final fetched = page.statuses;
      if (!mounted) return;
      final nextCursor = page.nextMaxId;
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
        _nextMaxId = nextCursor;
        _hasMore =
            fetched.isNotEmpty && nextCursor != null && nextCursor != maxId;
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
      _nextMaxId = null;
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
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Action failed: $e')));
      }
    } finally {
      client.close();
      if (mounted) setState(() => _togglingFollow = false);
    }
  }

  void _replaceStatus(Status updated) {
    setState(() {
      _statuses = _statuses
          .map((s) => s.id == updated.id ? s.mergeUpdated(updated) : s)
          .toList(growable: false);
    });
  }

  Future<void> _editStatus(Status status) async {
    final viewer = _effectiveViewer;
    if (viewer == null || !viewer.ownsStatus(status)) return;
    final updated = await Navigator.of(context).push<Status>(
      MaterialPageRoute(
        builder: (_) => ComposeScreen(
          appState: widget.appState,
          account: viewer,
          editStatus: status,
        ),
      ),
    );
    if (updated != null && mounted) {
      _replaceStatus(updated);
    }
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
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Copied clean link: $clean')));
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
      fallbackAccounts: widget.appState.accounts,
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
          amicClientFactory: widget.amicClientFactory,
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
        viewer != null &&
        !viewer.isReadOnly &&
        !_isOwnProfile &&
        acct.id.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: HandleNameText(
          acct.effectiveName,
          emojis: acct.emojis,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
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
        onRefresh: () {
          MammothHaptics.selection();
          return _loadAll();
        },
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
                      TextButton(onPressed: _loadAll, child: Text(l10n.retry)),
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
                    MammothHaptics.selection();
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
                delegate: SliverChildBuilderDelegate((context, index) {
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
                        onQuote:
                            viewer != null &&
                                !viewer.isReadOnly &&
                                viewer.kind == ServerKind.mastodon
                            ? () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => ComposeScreen(
                                    appState: widget.appState,
                                    account: viewer,
                                    quoteStatus: status,
                                  ),
                                ),
                              )
                            : null,
                        onFavourite: () => _toggleFavourite(status),
                        onBookmark: () => _toggleBookmark(status),
                        onEdit: viewer != null && viewer.ownsStatus(status)
                            ? () => _editStatus(status)
                            : null,
                        onShare: () => _shareStatus(status),
                        onTranslate: () => _translateStatus(status),
                        onTranslatePickLanguage: () =>
                            _translateStatus(status, pickLanguage: true),
                        translationService: widget.appState.translationService,
                        onOpenUrl: _openUrl,
                      ),
                      const Divider(height: 1),
                    ],
                  );
                }, childCount: _statuses.length + (_hasMore ? 1 : 0)),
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
                width: double.infinity,
                child: NetworkImageWithPlaceholder(
                  url: headerUrl,
                  fit: BoxFit.cover,
                  height: 140,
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
                    if (_moderationEligibleAccounts.isNotEmpty) ...[
                      IconButton(
                        key: const Key('profile_moderate_button'),
                        tooltip: 'Mute / Block',
                        onPressed: _savingModeration
                            ? null
                            : () => _openModerationDialog(),
                        icon: Icon(
                          _relationshipsByAccountId.values.any(
                                (r) =>
                                    r.relationship.blocking ||
                                    r.relationship.muting,
                              )
                              ? Icons.shield_rounded
                              : Icons.shield_outlined,
                          size: 20,
                          color:
                              _relationshipsByAccountId.values.any(
                                (r) => r.relationship.blocking,
                              )
                              ? Colors.redAccent
                              : (_relationshipsByAccountId.values.any(
                                      (r) => r.relationship.muting,
                                    )
                                    ? palette.star
                                    : palette.textSecondary),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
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
                    HandleNameText(
                      acct.effectiveName,
                      emojis: acct.emojis,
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
                    if (_peerE2eeKey != null)
                      GestureDetector(
                        key: const Key('profile_e2ee_badge'),
                        onTap: _showSafetyNumberDialog,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color:
                                (_peerKeyChanged
                                        ? Colors.redAccent
                                        : palette.accent)
                                    .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color:
                                  (_peerKeyChanged
                                          ? Colors.redAccent
                                          : palette.accent)
                                      .withValues(alpha: 0.45),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _peerKeyChanged
                                    ? Icons.warning_amber_rounded
                                    : Icons.lock_rounded,
                                size: 12,
                                color: _peerKeyChanged
                                    ? Colors.redAccent
                                    : palette.accent,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _peerKeyChanged
                                    ? 'E2EE Key Changed'
                                    : (_pinnedPeerKey?.verified == true
                                          ? 'E2EE Verified'
                                          : 'E2EE'),
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: _peerKeyChanged
                                      ? Colors.redAccent
                                      : palette.accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                SelectableText(
                  acct.handle,
                  style: TextStyle(fontSize: 13, color: palette.textSecondary),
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
                if (_moderationEligibleAccounts.isNotEmpty)
                  _buildModerationBanner(context, palette: palette),
                if (_noteEligibleAccounts.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _buildNotesSection(context, palette: palette),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
        ],
      ),
    );
  }

  Future<void> _showSafetyNumberDialog() async {
    final peerKey = _peerE2eeKey;
    final viewer = _effectiveViewer;
    if (peerKey == null || viewer == null || viewer.isReadOnly) return;
    final myIdentity = await widget.appState.e2eeKeyStore.getOrCreateIdentity(
      viewer.id,
    );
    final safetyNumber = await myIdentity.publicKey.safetyNumberWith(peerKey);
    if (!mounted) return;
    final isVerified = _pinnedPeerKey?.verified ?? false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text('E2EE Safety Number · $_canonicalDisplayHandle'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Compare this Safety Number with your contact out-of-band to verify end-to-end encryption:',
              style: TextStyle(fontSize: 12.5),
            ),
            const SizedBox(height: 10),
            SelectableText(
              safetyNumber,
              key: const Key('profile_e2ee_safety_number'),
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Key ID: ${peerKey.keyId}',
              style: const TextStyle(fontSize: 11.5),
            ),
            if (_peerKeyChanged) ...[
              const SizedBox(height: 10),
              const Text(
                'Warning: this contact’s published key has changed since you first saw it.',
                style: TextStyle(
                  color: Colors.redAccent,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
        actions: [
          if (_peerKeyChanged)
            TextButton(
              onPressed: () async {
                final updated = await widget.appState.e2eeKeyStore
                    .acceptChangedPeerKey(_canonicalHandle, peerKey);
                if (mounted) {
                  setState(() {
                    _pinnedPeerKey = updated;
                    _peerKeyChanged = false;
                  });
                }
                if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
              },
              child: const Text('Accept new key'),
            ),
          TextButton(
            onPressed: () async {
              await widget.appState.e2eeKeyStore.markPeerVerified(
                _canonicalHandle,
                !isVerified,
              );
              if (mounted) {
                setState(() {
                  _pinnedPeerKey = widget.appState.e2eeKeyStore.pinnedPeerFor(
                    _canonicalHandle,
                  );
                });
              }
              if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
            },
            child: Text(isVerified ? 'Unverify' : 'Mark verified'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ComposeScreen(
                    appState: widget.appState,
                    account: viewer,
                    initialDirectRecipient: _canonicalDisplayHandle,
                    initialEncryptDirect: true,
                    clientFactory: widget.clientFactory,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.lock_rounded, size: 16),
            label: const Text('Encrypted DM'),
          ),
        ],
      ),
    );
  }

  Widget _buildModerationBanner(
    BuildContext context, {
    required MammothPalette palette,
  }) {
    final active = _moderationEligibleAccounts
        .map((a) => _relationshipsByAccountId[a.id])
        .whereType<
          ({
            Account account,
            AccountRelationship relationship,
            String remoteAccountId,
          })
        >()
        .where((e) => e.relationship.muting || e.relationship.blocking)
        .toList(growable: false);
    if (active.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        key: const Key('profile_moderation_status'),
        decoration: BoxDecoration(
          color: palette.surfaceElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active.any((e) => e.relationship.blocking)
                ? Colors.redAccent.withValues(alpha: 0.45)
                : palette.star.withValues(alpha: 0.45),
          ),
        ),
        child: Column(
          children: [
            for (var i = 0; i < active.length; i++) ...[
              if (i > 0) Divider(height: 1, color: palette.border),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: _savingModeration
                    ? null
                    : () => _openModerationDialog(
                        initialAccount: active[i].account,
                      ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: Color(active[i].account.ribbonColorValue),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          active[i].account.fullHandle,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                      if (active[i].relationship.muting) ...[
                        _Badge(label: 'Muted', palette: palette),
                        const SizedBox(width: 6),
                      ],
                      if (active[i].relationship.blocking)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.redAccent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: Colors.redAccent.withValues(alpha: 0.5),
                            ),
                          ),
                          child: const Text(
                            'Blocked',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.redAccent,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildNotesSection(
    BuildContext context, {
    required MammothPalette palette,
  }) {
    final l10n = AppLocalizations.of(context);
    final eligible = _noteEligibleAccounts;
    final nonEmptyNotes = <_ServerUserNote>[];
    for (final account in eligible) {
      final entry = _notesByAccountId[account.id];
      if (entry != null && entry.note.trim().isNotEmpty) {
        nonEmptyNotes.add(entry);
      }
    }

    if (nonEmptyNotes.isEmpty) {
      return Row(
        children: [
          OutlinedButton.icon(
            key: const Key('profile_add_note_button'),
            onPressed: _savingNote ? null : () => _openNoteEditor(),
            icon: const Icon(Icons.note_add_outlined, size: 16),
            label: Text(l10n.addNote),
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          if (_loadingNotes) ...[
            const SizedBox(width: 10),
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 1.8),
            ),
          ],
        ],
      );
    }

    return Container(
      key: const Key('profile_notes_section'),
      decoration: BoxDecoration(
        color: palette.surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 6, 6),
            child: Row(
              children: [
                Icon(
                  Icons.sticky_note_2_outlined,
                  size: 15,
                  color: palette.accent,
                ),
                const SizedBox(width: 6),
                Text(
                  l10n.userNotes,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: palette.textSecondary,
                  ),
                ),
                if (_loadingNotes) ...[
                  const SizedBox(width: 8),
                  const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 1.6),
                  ),
                ],
                const Spacer(),
                TextButton.icon(
                  key: const Key('profile_add_note_button'),
                  onPressed: _savingNote ? null : () => _openNoteEditor(),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: Text(
                    l10n.addNote,
                    style: const TextStyle(fontSize: 12),
                  ),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < nonEmptyNotes.length; i++) ...[
            Divider(height: 1, color: palette.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 6, 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: Color(
                                  nonEmptyNotes[i].account.ribbonColorValue,
                                ),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                nonEmptyNotes[i].account.fullHandle,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: palette.textSecondary,
                                ),
                              ),
                            ),
                            if (nonEmptyNotes[i].account.kind ==
                                ServerKind.amic) ...[
                              const SizedBox(width: 6),
                              _Badge(label: 'Amic', palette: palette),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        SelectableText(
                          nonEmptyNotes[i].note,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.35,
                            color: palette.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: Key(
                      'profile_edit_note_${nonEmptyNotes[i].account.id}',
                    ),
                    tooltip: l10n.editNote,
                    icon: Icon(
                      Icons.edit_outlined,
                      size: 16,
                      color: palette.textSecondary,
                    ),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    onPressed: _savingNote
                        ? null
                        : () => _openNoteEditor(
                            initialAccount: nonEmptyNotes[i].account,
                          ),
                  ),
                ],
              ),
            ),
          ],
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
    this.onQuote,
    this.onFavourite,
    this.onBookmark,
    this.onEdit,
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
  final VoidCallback? onQuote;
  final VoidCallback? onFavourite;
  final VoidCallback? onBookmark;
  final VoidCallback? onEdit;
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
                    child: HandleNameText(
                      status.rebloggedBy!.effectiveName,
                      emojis: status.rebloggedBy!.emojis,
                      suffix: ' boosted',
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
                        HandleNameText(
                          status.account.effectiveName,
                          emojis: status.account.emojis,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '${status.account.handle} · ${formatRelativeTime(status.createdAt)}${status.editedAt != null ? ' · ${AppLocalizations.of(context).editedLabel}' : ''}',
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
              onQuote: onQuote,
              onFavourite: onFavourite,
              onBookmark: onBookmark,
              onEdit: onEdit,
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

class _NoteEditorDialog extends StatefulWidget {
  const _NoteEditorDialog({
    required this.handle,
    required this.accounts,
    required this.initialAccount,
    required this.existingNotes,
  });

  final String handle;
  final List<Account> accounts;
  final Account initialAccount;
  final Map<String, String> existingNotes;

  @override
  State<_NoteEditorDialog> createState() => _NoteEditorDialogState();
}

class _NoteEditorDialogState extends State<_NoteEditorDialog> {
  late Account _selectedAccount;
  late final Map<String, String> _drafts;
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _selectedAccount = widget.initialAccount;
    _drafts = Map<String, String>.from(widget.existingNotes);
    _controller = TextEditingController(
      text: _drafts[_selectedAccount.id] ?? '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    final existingNote = widget.existingNotes[_selectedAccount.id] ?? '';

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.noteForUser(widget.handle),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              if (widget.accounts.length > 1) ...[
                Text(
                  l10n.server,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: palette.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final acc in widget.accounts)
                      ChoiceChip(
                        key: Key('note_server_chip_${acc.id}'),
                        selected: acc.id == _selectedAccount.id,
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
                          acc.kind == ServerKind.amic
                              ? 'Amic (${acc.host})'
                              : acc.host,
                          style: const TextStyle(fontSize: 12),
                        ),
                        onSelected: (_) {
                          _drafts[_selectedAccount.id] = _controller.text;
                          setState(() {
                            _selectedAccount = acc;
                            _controller.text = _drafts[acc.id] ?? '';
                            _controller.selection = TextSelection.collapsed(
                              offset: _controller.text.length,
                            );
                          });
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ] else ...[
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: Color(_selectedAccount.ribbonColorValue),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _selectedAccount.kind == ServerKind.amic
                          ? 'Amic · ${_selectedAccount.host}'
                          : _selectedAccount.fullHandle,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: palette.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              TextField(
                key: const Key('profile_note_input'),
                controller: _controller,
                autofocus: true,
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(hintText: l10n.noteHint),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(l10n.cancel),
                  ),
                  if (existingNote.isNotEmpty)
                    TextButton(
                      key: const Key('profile_note_clear_button'),
                      onPressed: () =>
                          Navigator.of(context)
                              .pop((account: _selectedAccount, note: '')),
                      child: Text(l10n.clear),
                    ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const Key('profile_note_save_button'),
                    onPressed: () => Navigator.of(
                      context,
                    ).pop((account: _selectedAccount, note: _controller.text)),
                    child: Text(l10n.save),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModerationDialog extends StatefulWidget {
  const _ModerationDialog({
    required this.handle,
    required this.accounts,
    required this.initialAccount,
    required this.relationships,
  });

  final String handle;
  final List<Account> accounts;
  final Account initialAccount;
  final Map<String, AccountRelationship> relationships;

  @override
  State<_ModerationDialog> createState() => _ModerationDialogState();
}

class _ModerationDialogState extends State<_ModerationDialog> {
  late Account _selectedAccount;
  int _muteDuration = 0;
  bool _muteNotifications = true;

  @override
  void initState() {
    super.initState();
    _selectedAccount = widget.initialAccount;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    final rel = widget.relationships[_selectedAccount.id];
    final isMuted = rel?.muting ?? false;
    final isBlocked = rel?.blocking ?? false;

    return AlertDialog(
      title: Text('Moderate ${widget.handle}'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.accounts.length > 1) ...[
              Text(
                l10n.server,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final acc in widget.accounts)
                    ChoiceChip(
                      key: Key('mod_server_chip_${acc.id}'),
                      selected: acc.id == _selectedAccount.id,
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
                      onSelected: (_) => setState(() => _selectedAccount = acc),
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ] else ...[
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: Color(_selectedAccount.ribbonColorValue),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _selectedAccount.fullHandle,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            if (!isMuted) ...[
              Text(
                'Mute duration',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final opt in const [
                    (label: 'Indefinite', seconds: 0),
                    (label: '1h', seconds: 3600),
                    (label: '24h', seconds: 86400),
                    (label: '7d', seconds: 604800),
                  ])
                    ChoiceChip(
                      label: Text(
                        opt.label,
                        style: const TextStyle(fontSize: 12),
                      ),
                      selected: _muteDuration == opt.seconds,
                      showCheckmark: false,
                      onSelected: (_) =>
                          setState(() => _muteDuration = opt.seconds),
                    ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text(
                  'Hide notifications',
                  style: TextStyle(fontSize: 13),
                ),
                value: _muteNotifications,
                onChanged: (v) => setState(() => _muteNotifications = v),
              ),
            ],
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('profile_mod_mute_button'),
                    onPressed: () => Navigator.of(context).pop((
                      account: _selectedAccount,
                      action: isMuted ? 'unmute' : 'mute',
                      notifications: _muteNotifications,
                      duration: _muteDuration,
                    )),
                    icon: Icon(
                      isMuted
                          ? Icons.volume_up_rounded
                          : Icons.volume_off_rounded,
                      size: 17,
                    ),
                    label: Text(isMuted ? 'Unmute' : 'Mute'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    key: const Key('profile_mod_block_button'),
                    style: isBlocked
                        ? null
                        : FilledButton.styleFrom(
                            backgroundColor: Colors.redAccent,
                            foregroundColor: Colors.white,
                          ),
                    onPressed: () => Navigator.of(context).pop((
                      account: _selectedAccount,
                      action: isBlocked ? 'unblock' : 'block',
                      notifications: true,
                      duration: 0,
                    )),
                    icon: Icon(
                      isBlocked ? Icons.lock_open_rounded : Icons.block_rounded,
                      size: 17,
                    ),
                    label: Text(isBlocked ? 'Unblock' : 'Block'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.close),
        ),
      ],
    );
  }
}
