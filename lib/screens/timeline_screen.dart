import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/time_formatter.dart';
import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../models/amic_models.dart';
import '../models/feed_thread_group.dart';
import '../models/server_tools.dart';
import '../models/status.dart';
import '../services/lemmy_client.dart';
import '../services/mastodon_client.dart';
import '../state/app_state.dart';
import '../state/feed_read_tracker.dart';
import '../state/timeline_viewport_anchor.dart';
import '../theme/mammoth_theme.dart';
import '../widgets/collapsed_read_block_tile.dart';
import '../widgets/feed_thread_card.dart';
import '../widgets/mobile_gestures.dart';
import '../widgets/post_body.dart';
import '../widgets/text_prompt_dialog.dart';
import '../widgets/translation_panel.dart';
import '../widgets/viewport_reporter.dart';
import 'add_account_screen.dart';
import 'compose_screen.dart';
import 'profile_screen.dart';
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
  const TimelineScreen({
    super.key,
    required this.appState,
    this.readTracker,
    this.clientFactory,
    this.lemmyClientFactory,
    this.isTabActive = true,
  });

  final AppState appState;
  final FeedReadTracker? readTracker;
  final MastodonClient Function(Account account)? clientFactory;
  final LemmyClient Function(Account account)? lemmyClientFactory;

  /// Whether this timeline tab is currently visible in [HomeShell]. When false
  /// (offstage in [IndexedStack]), background feed updates defer scroll-pixel
  /// revalidation until the user switches back.
  final bool isTabActive;

  @override
  State<TimelineScreen> createState() => TimelineScreenState();
}

class TimelineScreenState extends State<TimelineScreen>
    with WidgetsBindingObserver {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _listViewportKey = GlobalKey();
  late final FeedReadTracker _readTracker;
  late final bool _ownsReadTracker;
  final Map<String, ({FeedThreadGroup group, BuildContext context})>
  _mountedGroups = {};
  final Map<
    String,
    ({String entryKey, Set<String> statusIds, BuildContext context})
  >
  _mountedEntries = {};
  final Set<String> _expandedReadBlockKeys = <String>{};

  TimelineKind _timelineKind = TimelineKind.home;
  String _selectedListKey = '';
  String _selectedListTitle = '';
  List<({Account account, UserList list})> _availableLists = const [];
  final List<AccountStatusRef> _rawRefs = [];
  final Map<String, String> _maxIdByAccountId = {};
  final Map<String, bool> _hasMoreByAccountId = {};
  List<UnifiedFeedItem> _items = const [];
  final Map<String, StatusContext> _contextsByKey = {};
  final List<String> _accountErrors = [];
  AmicMeResponse? _amicMe;
  bool _loading = false;
  bool _loadingMore = false;
  bool _loadMoreScheduled = false;
  bool _resolvingThreads = false;

  /// Error from the Amic-only home path. The Mastodon/Lemmy path reports
  /// per-account failures through [_accountErrors] instead.
  String? _amicError;
  String _loadedAccountsSignature = '';
  int _loadGeneration = 0;
  int _contextResolveGeneration = 0;
  bool _isAppResumed = true;
  bool _metricsRestoreScheduled = false;

  bool get _isViewportInteractive => _isAppResumed && widget.isTabActive;

  /// Viewport anchoring: keeps the toot the user is currently looking at
  /// pinned to its exact vertical position across lock/unlock, metric changes,
  /// cold restarts, new toots arriving, thread grouping, and status updates.
  late final TimelineViewportAnchor _anchor = TimelineViewportAnchor(
    scrollController: _scrollController,
    listViewportKey: _listViewportKey,
    mountedEntries: _mountedEntries,
    entryKeyOf: _entryKey,
    entryStatusIdsOf: _entryStatusIds,
    rebuildEntries: _buildDisplayEntries,
    isMounted: () => mounted,
  );

  int _newPostsAboveCount = 0;

  Key get _centerSliverKey => _anchor.centerSliverKey;

  @override
  void initState() {
    super.initState();
    _ownsReadTracker = widget.readTracker == null;
    _readTracker = widget.readTracker ?? FeedReadTracker();
    _readTracker.addListener(_onReadTrackerChanged);
    _readTracker.init();
    _selectedListKey = widget.appState.settings.defaultFeedListKey;
    _selectedListTitle = widget.appState.settings.defaultFeedListTitle;
    WidgetsBinding.instance.addObserver(this);
    _scrollController.addListener(_onScroll);
    widget.appState.addListener(_onStateChanged);
    _initAndLoad();
  }

  String get _viewportAnchorStorageKey {
    if (_timelineKind == TimelineKind.home && _selectedListKey.isNotEmpty) {
      return 'list_$_selectedListKey';
    }
    return _timelineKind.name;
  }

  ({Account account, String listId, int? lemmyCommunityId})?
  _resolveSelectedList() {
    if (_selectedListKey.isEmpty) return null;
    final sep = _selectedListKey.indexOf('::');
    if (sep <= 0 || sep + 2 >= _selectedListKey.length) return null;
    final accountId = _selectedListKey.substring(0, sep);
    final listId = _selectedListKey.substring(sep + 2);
    for (final a in _timelineAccounts) {
      if (a.id != accountId) continue;
      if (a.kind == ServerKind.lemmy && listId.startsWith('community:')) {
        final cid = int.tryParse(listId.substring('community:'.length));
        if (cid != null) {
          return (account: a, listId: listId, lemmyCommunityId: cid);
        }
      } else if (a.kind == ServerKind.mastodon && !a.isReadOnly) {
        return (account: a, listId: listId, lemmyCommunityId: null);
      }
    }
    return null;
  }

  Future<void> _loadAvailableLists() async {
    final accounts = _timelineAccounts
        .where((a) => a.kind == ServerKind.lemmy || !a.isReadOnly)
        .toList(growable: false);
    if (accounts.isEmpty) {
      if (mounted && _availableLists.isNotEmpty) {
        setState(() => _availableLists = const []);
      }
      return;
    }
    final collected = <({Account account, UserList list})>[];
    await Future.wait(
      accounts.map((account) async {
        if (account.kind == ServerKind.lemmy) {
          final client = _createLemmyClient(account);
          try {
            final communities = await client.fetchCommunities();
            for (final c in communities) {
              collected.add((
                account: account,
                list: UserList(id: 'community:${c.id}', title: '!${c.name}'),
              ));
            }
          } catch (_) {
            // Optional best-effort community fetch.
          } finally {
            client.close();
          }
          return;
        }
        final client = _createMastodonClient(account);
        try {
          final lists = await client.fetchLists();
          for (final l in lists) {
            collected.add((account: account, list: l));
          }
        } catch (_) {
          // Lists endpoint is optional / may fail on offline instances.
        } finally {
          client.close();
        }
      }),
    );
    if (!mounted) return;
    collected.sort(
      (a, b) =>
          a.list.title.toLowerCase().compareTo(b.list.title.toLowerCase()),
    );
    var updatedTitle = _selectedListTitle;
    if (_selectedListKey.isNotEmpty) {
      for (final entry in collected) {
        if ('${entry.account.id}::${entry.list.id}' == _selectedListKey) {
          updatedTitle = entry.list.title;
          break;
        }
      }
    }
    setState(() {
      _availableLists = List.unmodifiable(collected);
      _selectedListTitle = updatedTitle;
    });
  }

  Future<void> _initAndLoad() async {
    await _anchor.loadSavedAnchorFor(_viewportAnchorStorageKey);
    if (!mounted) return;
    unawaited(_loadAvailableLists());
    _refreshIfNeeded(force: true);
  }

  Future<void> _persistViewportAnchor(ViewportAnchor anchor) =>
      _anchor.persistAnchor(_viewportAnchorStorageKey, anchor);

  Future<void> _clearSavedViewportAnchor([String? storageKey]) =>
      _anchor.clearSavedAnchor(storageKey ?? _viewportAnchorStorageKey);

  @override
  void didUpdateWidget(covariant TimelineScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isTabActive && !widget.isTabActive) {
      // Leaving the main feed tab: lock the viewed anchor and cancel any
      // in-flight scroll hold so background loads cannot thrash offstage.
      _anchor.cancelActiveHold();
      _anchor.lockedLifecycleAnchor ??=
          _captureViewportAnchor() ?? _anchor.lastKnownAnchor;
      final locked = _anchor.lockedLifecycleAnchor;
      if (locked != null) {
        unawaited(_persistViewportAnchor(locked));
      }
      _markVisibleGroupsRead();
    } else if (!oldWidget.isTabActive && widget.isTabActive) {
      // Returning to the main feed tab: restore the locked anchor once cleanly.
      final anchor = _anchor.lockedLifecycleAnchor ?? _anchor.lastKnownAnchor;
      _anchor.lockedLifecycleAnchor = null;
      _anchor.cancelActiveHold();
      if (anchor != null && _items.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_isViewportInteractive || _items.isEmpty) return;
          _restoreViewportAnchor(anchor, revalidationPasses: 3);
        });
      }
    }
  }

  @override
  void dispose() {
    _anchor.cancelActiveHold();
    WidgetsBinding.instance.removeObserver(this);
    _readTracker.removeListener(_onReadTrackerChanged);
    if (_ownsReadTracker) {
      _readTracker.dispose();
    }
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    widget.appState.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onReadTrackerChanged() {
    if (mounted) {
      _setStatePreservingViewport(() {});
    }
  }

  MastodonClient _createMastodonClient(Account account) {
    if (widget.clientFactory != null) {
      return widget.clientFactory!(account);
    }
    return widget.appState.createMastodonClientFor(account);
  }

  LemmyClient _createLemmyClient(Account account) {
    if (widget.lemmyClientFactory != null) {
      return widget.lemmyClientFactory!(account);
    }
    return widget.appState.createLemmyClientFor(account);
  }

  String _entryKey(FeedDisplayEntry entry) {
    return switch (entry) {
      ActiveFeedGroupEntry active =>
        'group:${active.group.primaryAccount?.id ?? ""}:${active.group.rootId}',
      CollapsedReadBlockEntry block => 'block:${block.blockKey}',
    };
  }

  Set<String> _entryStatusIds(FeedDisplayEntry entry) {
    return switch (entry) {
      ActiveFeedGroupEntry active =>
        active.group.allNodes.map((n) => n.status.id).toSet(),
      CollapsedReadBlockEntry block => {
        for (final g in block.groups)
          for (final n in g.allNodes) n.status.id,
      },
    };
  }

  List<UnifiedFeedItem> _visibleFeedItems() {
    if (widget.appState.settings.showRepliesInFeed) return _items;
    return _items
        .where((item) => item.status.inReplyToId == null)
        .toList(growable: false);
  }

  /// Cache for [_buildDisplayEntries]. Rebuilding it walks the whole feed and
  /// calls into [FeedReadTracker], and it is requested 2–3 times per build
  /// (once in `build`, once on each side of `_setStatePreservingViewport`).
  List<FeedDisplayEntry>? _displayEntriesCache;
  Object? _displayEntriesCacheKey;

  /// A cheap value-equality key covering every input [_buildDisplayEntries]
  /// reads. Uses the identity of `_items` plus the lengths of the collections
  /// that can change without replacing it.
  ///
  /// This also makes the "before" and "after" snapshots taken on either side of
  /// a `setState` in [_setStatePreservingViewport] consistent: if the tracker
  /// notified in between, the key changes and the second snapshot is rebuilt
  /// from fresh inputs rather than compared against a stale one.
  Object _displayEntriesKey() => (
    _items,
    _contextsByKey.length,
    widget.appState.settings.showRepliesInFeed,
    _readTracker.trackedReadCount,
    _readTracker.lastCollapsedAt,
    _anchor.pinnedUncollapsedStatusIds.length,
  );

  List<FeedDisplayEntry> _buildDisplayEntries() {
    final key = _displayEntriesKey();
    if (_displayEntriesCache != null && _displayEntriesCacheKey == key) {
      return _displayEntriesCache!;
    }
    final visible = _visibleFeedItems();
    if (visible.isEmpty) {
      _displayEntriesCache = const [];
      _displayEntriesCacheKey = key;
      return const [];
    }
    final groups = buildUnifiedFeedThreadGroups(
      items: visible,
      contextsByKey: _contextsByKey,
    );
    final entries = _readTracker.buildDisplayEntries(
      groups,
      pinnedStatusIds: _anchor.pinnedUncollapsedStatusIds,
    );
    _displayEntriesCache = entries;
    _displayEntriesCacheKey = key;
    return entries;
  }

  String _entryStructureSignature(FeedDisplayEntry entry) {
    return switch (entry) {
      ActiveFeedGroupEntry active =>
        'A:${_entryKey(entry)}:${active.group.allNodes.length}:${active.group.initialVisibleIds.length}:${active.group.unfetchedRepliesHint}',
      CollapsedReadBlockEntry block =>
        'C:${_entryKey(entry)}:${block.groups.length}:${_expandedReadBlockKeys.contains(block.blockKey)}',
    };
  }

  ViewportAnchor? _captureViewportAnchor() => _anchor.capture();

  /// Resolves [captured] against [entries] (or the current entries) so we
  /// never shift the `center` sliver to a stale or missing key.
  ({String entryKey, String? statusId, int index, String? collapsedBlockKey})?
  _resolveAnchorInCurrentEntries(
    ViewportAnchor captured, {
    List<FeedDisplayEntry>? entriesOverride,
  }) => _anchor.resolveInEntries(captured, entriesOverride: entriesOverride);

  void _correctPixelsForAnchor(int anchorIndex, double offsetFromTop) =>
      _anchor.correctPixelsForAnchor(anchorIndex, offsetFromTop);

  /// Explicitly restores [target] to its exact vertical offset in the viewport
  /// and runs multi-frame post-layout revalidation to cancel any drift.
  bool _restoreViewportAnchor(
    ViewportAnchor target, {
    int revalidationPasses = 3,
    bool expandIfCollapsed = false,
  }) {
    if (!mounted || _items.isEmpty) return false;
    final resolved = _anchor.resolveInEntries(target);
    if (resolved == null) return false;

    setState(() {
      if (expandIfCollapsed && resolved.collapsedBlockKey != null) {
        _expandedReadBlockKeys.add(resolved.collapsedBlockKey!);
      }
      _anchor.applyResolvedAnchor(
        entryKey: resolved.entryKey,
        statusId: resolved.statusId,
        index: resolved.index,
        offsetFromTop: target.offsetFromTop,
      );
    });

    _anchor.correctPixelsForAnchor(resolved.index, target.offsetFromTop);
    _anchor.scheduleRevalidation(target, remainingPasses: revalidationPasses);
    return true;
  }

  /// Captures and persists the currently viewed message after scrolling stops
  /// without mutating the scroll position or interrupting consecutive swipes.
  void _commitCurrentViewportAnchor({bool persist = true}) {
    if (!mounted || _items.isEmpty || !_scrollController.hasClients) return;
    final captured = _captureViewportAnchor();
    if (captured == null) return;
    _anchor.lastKnownAnchor = captured;
    if (persist) {
      unawaited(_persistViewportAnchor(captured));
    }
  }

  /// Post-frame revalidation pass that verifies the anchored entry sits at its
  /// exact pre-mutation pixel offset and corrects any drift > 0.5px.
  void _scheduleViewportRevalidation(
    ViewportAnchor captured, {
    int remainingPasses = 2,
    int? expectedUserScrollGeneration,
  }) => _anchor.scheduleRevalidation(
    captured,
    remainingPasses: remainingPasses,
    expectedUserScrollGeneration: expectedUserScrollGeneration,
  );

  void _setStatePreservingViewport(
    VoidCallback fn, {
    bool preserveAnchor = true,
  }) {
    final captured = preserveAnchor && _items.isNotEmpty
        ? (_anchor.lockedLifecycleAnchor ??
              _captureViewportAnchor() ??
              _anchor.lastKnownAnchor)
        : null;

    // Snapshot the structural signatures of all entries from index 0 through
    // the currently viewed entry BEFORE mutating. If nothing above or at the
    // viewed entry changes (e.g. appending strictly older posts below in
    // `_loadMore`), we avoid shifting the `center` sliver or touching `pixels`
    // at all so the viewport has literal 0.0px movement.
    List<String>? beforePrefixSignatures;
    int? beforeAnchorIndex;
    if (captured != null) {
      final beforeEntries = _buildDisplayEntries();
      final beforeResolved = _resolveAnchorInCurrentEntries(
        captured,
        entriesOverride: beforeEntries,
      );
      if (beforeResolved != null) {
        beforeAnchorIndex = beforeResolved.index;
        beforePrefixSignatures = [
          for (var i = 0; i <= beforeResolved.index; i++)
            _entryStructureSignature(beforeEntries[i]),
        ];
      }
    }

    int? resolvedAnchorIndex;
    var prefixUnchanged = false;
    setState(() {
      fn();
      if (captured != null) {
        final afterEntries = _buildDisplayEntries();
        final resolved = _resolveAnchorInCurrentEntries(
          captured,
          entriesOverride: afterEntries,
        );
        if (resolved != null) {
          if (beforePrefixSignatures != null &&
              beforeAnchorIndex == resolved.index &&
              resolved.index < afterEntries.length) {
            var same = true;
            for (var i = 0; i <= resolved.index; i++) {
              if (_entryStructureSignature(afterEntries[i]) !=
                  beforePrefixSignatures[i]) {
                same = false;
                break;
              }
            }
            prefixUnchanged = same;
          }
          if (!prefixUnchanged) {
            resolvedAnchorIndex = resolved.index;
            _anchor.applyResolvedAnchor(
              entryKey: resolved.entryKey,
              statusId: resolved.statusId,
              index: resolved.index,
              offsetFromTop: captured.offsetFromTop,
            );
          }
        }
      }
    });

    if (captured == null || prefixUnchanged) return;
    if (resolvedAnchorIndex != null) {
      _correctPixelsForAnchor(resolvedAnchorIndex!, captured.offsetFromTop);
    }
    if (_isViewportInteractive) {
      _scheduleViewportRevalidation(captured);
    }
  }

  void _scrollToNewestPosts() {
    _anchor.resetForTopOfFeed();
    unawaited(_clearSavedViewportAnchor());
    setState(() {
      _newPostsAboveCount = 0;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final target = _scrollController.position.minScrollExtent;
      if ((_scrollController.position.pixels - target).abs() > 1.0) {
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  /// Public hook to trigger a feed refresh (preserving the current viewport).
  Future<void> refreshFeed() => _loadFeed(reset: false);

  /// Forces a scroll to the top and refreshes the active timeline (used on
  /// long-pressing the bottom-bar Home icon).
  Future<void> forceRefreshFromTop() async {
    _scrollToNewestPosts();
    await _loadFeed(reset: false);
  }

  /// Called when the user taps either the bottom Home nav button or the top
  /// Home timeline button while already on the main feed:
  /// 1. Marks visible posts read & collapses read blocks (same as backgrounding),
  /// 2. Downloads the latest updates from all connected servers, and
  /// 3. Scrolls the feed smoothly up to the newest toot.
  Future<void> handleHomeButtonPressed() async {
    _markVisibleGroupsRead();
    await _readTracker.collapseIfIdle();
    if (!mounted) return;
    _expandedReadBlockKeys.clear();
    _scrollToNewestPosts();
    if (_timelineKind != TimelineKind.home) {
      setState(() => _timelineKind = TimelineKind.home);
      await _loadFeed(reset: true);
    } else {
      await _loadFeed(reset: false);
    }
    if (!mounted) return;
    _scrollToNewestPosts();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive) {
      _isAppResumed = false;
      _anchor.cancelActiveHold();
      // Capture and lock the exact viewed message on the first transition away
      // from resumed so locking the phone never mutates or collapses the
      // visible viewport.
      _anchor.lockedLifecycleAnchor ??=
          _captureViewportAnchor() ?? _anchor.lastKnownAnchor;
      final locked = _anchor.lockedLifecycleAnchor;
      if (locked != null) {
        unawaited(_persistViewportAnchor(locked));
      }
      _markVisibleGroupsRead();
      unawaited(_readTracker.persistReadState());
    } else if (state == AppLifecycleState.resumed) {
      _isAppResumed = true;
      _anchor.cancelActiveHold();
      final anchor = _anchor.lockedLifecycleAnchor ?? _anchor.lastKnownAnchor;
      _anchor.lockedLifecycleAnchor = null;
      if (anchor != null && _items.isNotEmpty && widget.isTabActive) {
        _restoreViewportAnchor(anchor, revalidationPasses: 4);
      }
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (!_isViewportInteractive || _metricsRestoreScheduled) return;
    final anchor =
        _anchor.lockedLifecycleAnchor ??
        _captureViewportAnchor() ??
        _anchor.lastKnownAnchor;
    if (anchor == null || _items.isEmpty) return;
    _metricsRestoreScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _metricsRestoreScheduled = false;
      if (!mounted || !_isViewportInteractive || _items.isEmpty) return;
      _restoreViewportAnchor(anchor, revalidationPasses: 3);
    });
  }

  void _scheduleMarkVisibleGroupsRead() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _markVisibleGroupsRead();
    });
  }

  void _markVisibleGroupsRead() {
    final viewportBox =
        _listViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.attached || !viewportBox.hasSize) {
      return;
    }
    final viewportTop = viewportBox.localToGlobal(Offset.zero).dy;
    final viewportBottom = viewportTop + viewportBox.size.height;

    for (final entry in _mountedGroups.values.toList(growable: false)) {
      if (!entry.context.mounted) continue;
      final box = entry.context.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final top = box.localToGlobal(Offset.zero).dy;
      final bottom = top + box.size.height;
      // Mark read if any part of the post card is visibly inside the viewport.
      if (bottom > viewportTop + 8 && top < viewportBottom - 8) {
        _readTracker.markGroupRead(entry.group);
      }
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (_newPostsAboveCount > 0 && pos.pixels <= pos.minScrollExtent + 24) {
      setState(() => _newPostsAboveCount = 0);
    }
    if (_loading || _loadingMore || _loadMoreScheduled) return;
    if (pos.pixels >= pos.maxScrollExtent - 320) {
      _loadMoreScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadMoreScheduled = false;
        if (!mounted || !_scrollController.hasClients) return;
        if (_loading || _loadingMore) return;
        final currentPos = _scrollController.position;
        if (currentPos.pixels >= currentPos.maxScrollExtent - 320) {
          _loadMore();
        }
      });
    }
  }

  /// Mastodon and Lemmy accounts that participate in the unified timeline.
  List<Account> get _timelineAccounts => widget.appState.accounts
      .where((a) => a.kind == ServerKind.mastodon || a.kind == ServerKind.lemmy)
      .toList(growable: false);

  /// Accounts included in the main feed (always includes the sole account when
  /// only one account is configured).
  List<Account> get _feedMastodonAccounts {
    final all = _timelineAccounts;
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
    final prevSig = _loadedAccountsSignature;
    _refreshIfNeeded();
    if (_loadedAccountsSignature != prevSig) {
      unawaited(_loadAvailableLists());
    } else if (mounted) {
      setState(() {});
    }
  }

  void _refreshIfNeeded({bool force = false}) {
    final sig = _computeAccountsSignature();
    if (!force && sig == _loadedAccountsSignature) return;
    _loadedAccountsSignature = sig;

    final accounts = widget.appState.accounts;
    if (accounts.isEmpty) {
      _contextsByKey.clear();
      setState(() {
        _items = const [];
        _amicMe = null;
        _amicError = null;
        _accountErrors.clear();
      });
      return;
    }

    final timelineAccounts = _timelineAccounts;
    if (timelineAccounts.isNotEmpty &&
        timelineAccounts.every((a) => a.isReadOnly) &&
        _timelineKind == TimelineKind.home) {
      _timelineKind = TimelineKind.local;
    }
    // Clear resolved thread contexts immediately before the reload they
    // belong to, so the clear and the reload can never be separated by an
    // early return.
    _contextsByKey.clear();
    _loadFeed(reset: true);
  }

  Future<void> _loadFeed({bool reset = false}) async {
    final accounts = widget.appState.accounts;
    if (accounts.isEmpty) return;
    final gen = ++_loadGeneration;

    _setStatePreservingViewport(() {
      _loading = true;
      _amicError = null;
      _accountErrors.clear();
      if (reset) {
        _anchor.anchorEntryKey = null;
        _anchor.anchorStatusId = null;
        _newPostsAboveCount = 0;
      }
    }, preserveAnchor: !reset && _items.isNotEmpty);

    final timelineAccounts = _timelineAccounts;
    if (timelineAccounts.isEmpty) {
      // Only Amic account(s) configured -> load Amic home.
      final client = widget.appState.createAmicClient();
      try {
        final me = await client.fetchMe();
        if (mounted && gen == _loadGeneration) setState(() => _amicMe = me);
      } catch (e) {
        if (mounted && gen == _loadGeneration) {
          setState(() => _amicError = e.toString());
        }
      } finally {
        client.close();
        if (mounted && gen == _loadGeneration) setState(() => _loading = false);
      }
      return;
    }

    final selectedList = _timelineKind == TimelineKind.home
        ? _resolveSelectedList()
        : null;
    final feedAccounts = selectedList != null
        ? <Account>[selectedList.account]
        : _feedMastodonAccounts;
    if (feedAccounts.isEmpty) {
      setState(() {
        _items = const [];
        _loading = false;
      });
      return;
    }

    // Fan out across all feed-enabled Mastodon accounts in parallel with
    // per-account fault isolation (or fetch the selected Mastodon List).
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
        if (account.kind == ServerKind.lemmy) {
          final lemmy = _createLemmyClient(account);
          try {
            final page = await lemmy.fetchPostsPage(
              kind: kindForAccount,
              communityId: selectedList?.lemmyCommunityId,
            );
            final statuses = page.statuses;
            for (final s in statuses) {
              rawRefs.add(AccountStatusRef(account: account, status: s));
            }
            if (statuses.isNotEmpty && page.nextMaxId != null) {
              nextMaxIds[account.id] = page.nextMaxId!;
              nextHasMore[account.id] = true;
            } else {
              nextHasMore[account.id] = false;
            }
          } catch (e) {
            errors.add('${account.host}: $e');
          } finally {
            lemmy.close();
          }
          return;
        }
        final client = _createMastodonClient(account);
        try {
          final page = selectedList != null
              ? await client.fetchListTimelinePage(selectedList.listId)
              : await client.fetchTimelinePage(kindForAccount);
          final statuses = page.statuses;
          for (final s in statuses) {
            if (s.isHiddenByFilter) continue;
            rawRefs.add(AccountStatusRef(account: account, status: s));
          }
          if (statuses.isNotEmpty && page.nextMaxId != null) {
            nextMaxIds[account.id] = page.nextMaxId!;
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

    final hadExistingItems = !reset && _items.isNotEmpty;
    final previousTopTime = hadExistingItems
        ? _items.first.status.createdAt
        : null;
    final previousUris = hadExistingItems
        ? _items
              .map((i) => i.status.uri.isNotEmpty ? i.status.uri : i.contextKey)
              .toSet()
        : const <String>{};

    if (reset || _rawRefs.isEmpty) {
      _rawRefs
        ..clear()
        ..addAll(rawRefs);
      _maxIdByAccountId
        ..clear()
        ..addAll(nextMaxIds);
      _hasMoreByAccountId
        ..clear()
        ..addAll(nextHasMore);
    } else {
      // Merge fresh posts with existing loaded history so the post currently
      // in view never disappears when refreshing.
      final byKey = <String, AccountStatusRef>{
        for (final existing in _rawRefs) existing.contextKey: existing,
      };
      for (final fresh in rawRefs) {
        byKey[fresh.contextKey] = fresh;
      }
      _rawRefs
        ..clear()
        ..addAll(byKey.values);
      for (final entry in nextMaxIds.entries) {
        _maxIdByAccountId.putIfAbsent(entry.key, () => entry.value);
      }
      for (final entry in nextHasMore.entries) {
        _hasMoreByAccountId.putIfAbsent(entry.key, () => entry.value);
      }
    }

    final merged = mergeUnifiedFeedItems(_rawRefs);
    var addedNewAbove = 0;
    if (hadExistingItems && previousTopTime != null) {
      for (final item in merged) {
        final key = item.status.uri.isNotEmpty
            ? item.status.uri
            : item.contextKey;
        if (!previousUris.contains(key) &&
            item.status.createdAt.isAfter(previousTopTime)) {
          addedNewAbove++;
        }
      }
    }

    final pendingRestore =
        reset &&
            _anchor.pendingRestoredAnchor != null &&
            _anchor.pendingRestoredAnchor!.anchorStorageKey ==
                _viewportAnchorStorageKey
        ? _anchor.pendingRestoredAnchor
        : null;
    if (pendingRestore != null) {
      _anchor.pendingRestoredAnchor = null;
    }

    _setStatePreservingViewport(() {
      _items = merged;
      _accountErrors
        ..clear()
        ..addAll(errors);
      _loading = false;
      _loadingMore = false;
      if (addedNewAbove > 0) {
        _newPostsAboveCount += addedNewAbove;
      }
    }, preserveAnchor: hadExistingItems);

    if (pendingRestore != null && merged.isNotEmpty) {
      _anchor.pinnedUncollapsedStatusIds = pendingRestore.visibleStatusIds;
      final target = (
        entryKey: pendingRestore.entryKey,
        statusIds: pendingRestore.statusIds,
        offsetFromTop: pendingRestore.offsetFromTop,
      );
      _restoreViewportAnchor(
        target,
        revalidationPasses: 4,
        expandIfCollapsed: true,
      );
    }

    _scheduleMarkVisibleGroupsRead();

    unawaited(_resolveFeedContexts(merged, gen));
  }

  /// Loads a batch (~100) of older messages across all feed-enabled accounts
  /// that still have older posts available, appending them strictly below the
  /// current scroll position without jumping the viewport.
  Future<void> _loadMore() async {
    if (_loading || _loadingMore) return;
    final selectedList = _timelineKind == TimelineKind.home
        ? _resolveSelectedList()
        : null;
    final candidateAccounts = selectedList != null
        ? <Account>[selectedList.account]
        : _feedMastodonAccounts;
    final feedAccounts = candidateAccounts
        .where(
          (a) =>
              (_hasMoreByAccountId[a.id] ?? false) &&
              _maxIdByAccountId[a.id] != null,
        )
        .toList(growable: false);
    if (feedAccounts.isEmpty) return;

    const targetBatchSize = 100;
    const pageSize = 40;
    const maxPagesPerAccount = 5;
    final perAccountTarget = (targetBatchSize / feedAccounts.length).ceil();

    final gen = _loadGeneration;
    setState(() => _loadingMore = true);

    final existingKeys = _rawRefs.map((r) => r.contextKey).toSet();
    final newlyAdded = <AccountStatusRef>[];
    final errors = <String>[];
    // Pagination cursors are accumulated locally and committed only after the
    // generation guard below, so a superseded `_loadMore` cannot advance the
    // cursors that the `_loadFeed` which superseded it is about to read.
    final nextMaxIds = <String, String>{};
    final nextHasMore = <String, bool>{};

    await Future.wait(
      feedAccounts.map((account) async {
        var maxId = _maxIdByAccountId[account.id];
        if (maxId == null) return;
        final kindForAccount =
            account.isReadOnly && _timelineKind == TimelineKind.home
            ? TimelineKind.local
            : _timelineKind;
        if (account.kind == ServerKind.lemmy) {
          final lemmy = _createLemmyClient(account);
          try {
            var addedForAccount = 0;
            var hasMore = true;
            for (var attempt = 0; attempt < maxPagesPerAccount; attempt++) {
              final page = await lemmy.fetchPostsPage(
                kind: kindForAccount,
                limit: pageSize,
                maxId: maxId,
                communityId: selectedList?.lemmyCommunityId,
              );
              final statuses = page.statuses;
              if (statuses.isEmpty) {
                hasMore = false;
                break;
              }
              final nextMaxId = page.nextMaxId;
              if (nextMaxId == null || nextMaxId == maxId) {
                hasMore = false;
              } else {
                nextMaxIds[account.id] = nextMaxId;
                maxId = nextMaxId;
              }
              for (final s in statuses) {
                final ref = AccountStatusRef(account: account, status: s);
                if (existingKeys.add(ref.contextKey)) {
                  newlyAdded.add(ref);
                  addedForAccount++;
                }
              }
              if (addedForAccount >= perAccountTarget || !hasMore) {
                break;
              }
            }
            nextHasMore[account.id] = hasMore;
          } catch (e) {
            errors.add('${account.host}: $e');
          } finally {
            lemmy.close();
          }
          return;
        }
        final client = _createMastodonClient(account);
        try {
          var addedForAccount = 0;
          var hasMore = true;
          for (var attempt = 0; attempt < maxPagesPerAccount; attempt++) {
            final page = selectedList != null
                ? await client.fetchListTimelinePage(
                    selectedList.listId,
                    limit: pageSize,
                    maxId: maxId,
                  )
                : await client.fetchTimelinePage(
                    kindForAccount,
                    limit: pageSize,
                    maxId: maxId,
                  );
            final statuses = page.statuses;
            if (statuses.isEmpty) {
              hasMore = false;
              break;
            }
            final nextMaxId = page.nextMaxId;
            if (nextMaxId == null || nextMaxId == maxId) {
              hasMore = false;
            } else {
              nextMaxIds[account.id] = nextMaxId;
              maxId = nextMaxId;
            }
            for (final s in statuses) {
              if (s.isHiddenByFilter) continue;
              final ref = AccountStatusRef(account: account, status: s);
              if (existingKeys.add(ref.contextKey)) {
                newlyAdded.add(ref);
                addedForAccount++;
              }
            }
            if (addedForAccount >= perAccountTarget || !hasMore) {
              break;
            }
          }
          nextHasMore[account.id] = hasMore;
        } catch (e) {
          errors.add('${account.host}: $e');
        } finally {
          client.close();
        }
      }),
    );

    if (!mounted || gen != _loadGeneration) {
      // A newer `_loadFeed` superseded this batch. Drop the cursors and make
      // sure the "loading more" spinner does not stay up forever.
      if (mounted) setState(() => _loadingMore = false);
      return;
    }
    _maxIdByAccountId.addAll(nextMaxIds);
    _hasMoreByAccountId.addAll(nextHasMore);
    if (newlyAdded.isNotEmpty) {
      _setStatePreservingViewport(() {
        _rawRefs.addAll(newlyAdded);
        _items = mergeUnifiedFeedItems(_rawRefs);
        if (errors.isNotEmpty) {
          _accountErrors
            ..clear()
            ..addAll(errors);
        }
        _loadingMore = false;
      });
      unawaited(_resolveFeedContexts(_items, gen));
    } else {
      _setStatePreservingViewport(() {
        if (errors.isNotEmpty) {
          _accountErrors
            ..clear()
            ..addAll(errors);
        }
        _loadingMore = false;
      });
    }
  }

  /// Resolves thread contexts per owning account with bounded concurrency.
  ///
  /// Reuses a single [MastodonClient] per owning account across the pass (to
  /// avoid redundant TLS handshakes) and cancels superseded passes via
  /// [_contextResolveGeneration] so overlapping loads never fight over the
  /// viewport.
  Future<void> _resolveFeedContexts(
    List<UnifiedFeedItem> items,
    int gen,
  ) async {
    final candidates = items
        .where(
          (i) =>
              i.primaryAccount.kind == ServerKind.mastodon &&
              (i.status.inReplyToId != null || i.status.repliesCount > 0),
        )
        .toList();
    if (candidates.isEmpty) return;

    final resolveGen = ++_contextResolveGeneration;
    if (mounted && gen == _loadGeneration) {
      setState(() => _resolvingThreads = true);
    }

    final coveredKeys = <String>{..._contextsByKey.keys};
    final clientsByAccountId = <String, MastodonClient>{};

    MastodonClient clientFor(Account account) => clientsByAccountId.putIfAbsent(
      account.id,
      () => _createMastodonClient(account),
    );

    try {
      const batchSize = 6;
      for (var i = 0; i < candidates.length; i += batchSize) {
        if (!mounted ||
            gen != _loadGeneration ||
            resolveGen != _contextResolveGeneration) {
          return;
        }
        final batch = candidates
            .skip(i)
            .take(batchSize)
            .where((item) => !coveredKeys.contains(item.contextKey))
            .toList();
        if (batch.isEmpty) continue;

        final results = await Future.wait(
          batch.map((item) async {
            final client = clientFor(item.primaryAccount);
            try {
              final ctx = await client.fetchStatusContext(item.status.id);
              return (item, ctx);
            } catch (_) {
              return null;
            }
          }),
        );

        if (!mounted ||
            gen != _loadGeneration ||
            resolveGen != _contextResolveGeneration) {
          return;
        }
        final pendingContexts = <String, StatusContext>{};
        for (final entry in results) {
          if (entry == null) continue;
          final (item, ctx) = entry;
          final acctId = item.primaryAccount.id;
          pendingContexts[item.contextKey] = ctx;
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
              pendingContexts[memberKey] = StatusContext(
                ancestors: ctx.ancestors.isNotEmpty
                    ? ctx.ancestors
                    : (member.id == item.status.id ? const [] : [item.status]),
                descendants: allInThread
                    .where((other) => other.id != member.id)
                    .toList(),
              );
            }
          }
        }
        if (pendingContexts.isNotEmpty &&
            mounted &&
            gen == _loadGeneration &&
            resolveGen == _contextResolveGeneration) {
          _setStatePreservingViewport(() {
            _contextsByKey.addAll(pendingContexts);
          });
        }
      }
    } finally {
      for (final client in clientsByAccountId.values) {
        client.close();
      }
      if (mounted &&
          gen == _loadGeneration &&
          resolveGen == _contextResolveGeneration) {
        setState(() => _resolvingThreads = false);
      }
    }
  }

  void _updateStatusForAccount(Account account, Status updated) {
    if (!mounted) return;
    // In-place status updates (favourite, boost, bookmark, edit) keep the
    // exact same list structure and ordering. Avoid shifting the `center`
    // sliver or correcting scroll pixels so the feed never jumps or remounts
    // visible cards.
    setState(() {
      for (var i = 0; i < _rawRefs.length; i++) {
        final ref = _rawRefs[i];
        if (ref.account.id == account.id && ref.status.id == updated.id) {
          _rawRefs[i] = AccountStatusRef(
            account: ref.account,
            status: ref.status.mergeUpdated(updated),
          );
        }
      }

      _items = _items.map((item) {
        if (item.primaryAccount.id == account.id &&
            item.status.id == updated.id) {
          return UnifiedFeedItem(
            primaryAccount: item.primaryAccount,
            status: item.status.mergeUpdated(updated),
            sources: item.sources
                .map(
                  (ref) =>
                      ref.account.id == account.id &&
                          ref.status.id == updated.id
                      ? AccountStatusRef(
                          account: ref.account,
                          status: ref.status.mergeUpdated(updated),
                        )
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
              .map((s) => s.id == updated.id ? s.mergeUpdated(updated) : s)
              .toList(),
          descendants: ctx.descendants
              .map((s) => s.id == updated.id ? s.mergeUpdated(updated) : s)
              .toList(),
        );
      }
    });
  }

  Future<void> _editStatus(Account account, Status status) async {
    if (!account.ownsStatus(status)) return;
    final updated = await Navigator.of(context).push<Status>(
      MaterialPageRoute(
        builder: (_) => ComposeScreen(
          appState: widget.appState,
          account: account,
          editStatus: status,
        ),
      ),
    );
    if (updated != null && mounted) {
      _updateStatusForAccount(account, updated);
    }
  }

  Future<void> _toggleFavourite(Account account, Status status) async {
    if (account.isReadOnly) return;
    if (account.kind == ServerKind.lemmy) {
      final postId = parseLemmyPostId(status.id);
      if (postId == null) return;
      final client = _createLemmyClient(account);
      try {
        final updated = await client.votePost(
          postId,
          status.favourited ? 0 : 1,
        );
        if (mounted) {
          _updateStatusForAccount(account, updated);
        }
      } finally {
        client.close();
      }
      return;
    }
    if (account.kind != ServerKind.mastodon) return;
    final client = _createMastodonClient(account);
    try {
      final updated = await client.toggleFavourite(status);
      if (mounted) {
        _updateStatusForAccount(account, updated);
      }
    } finally {
      client.close();
    }
  }

  Future<void> _toggleBoost(Account account, Status status) async {
    if (account.isReadOnly || account.kind != ServerKind.mastodon) return;
    final client = _createMastodonClient(account);
    try {
      final updated = await client.toggleReblog(status);
      if (mounted) {
        _updateStatusForAccount(account, updated);
      }
    } finally {
      client.close();
    }
  }

  Future<void> _toggleBookmark(Account account, Status status) async {
    if (account.isReadOnly) return;
    if (account.kind == ServerKind.lemmy) {
      final postId = parseLemmyPostId(status.id);
      if (postId == null) return;
      final client = _createLemmyClient(account);
      try {
        final updated = await client.savePost(postId, !status.bookmarked);
        if (mounted) {
          _updateStatusForAccount(account, updated);
        }
      } finally {
        client.close();
      }
      return;
    }
    if (account.kind != ServerKind.mastodon) return;
    final client = _createMastodonClient(account);
    try {
      final updated = await client.toggleBookmark(status);
      if (mounted) {
        _updateStatusForAccount(account, updated);
      }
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

  void _pickAccountForAction({
    required String title,
    required Status status,
    required void Function(Account account) onAccount,
    String? extraLabel,
    IconData? extraIcon,
    VoidCallback? onExtra,
  }) {
    final writable = _timelineAccounts
        .where((a) => a.kind == ServerKind.mastodon && !a.isReadOnly)
        .toList(growable: false);
    if (writable.length < 2) {
      if (onExtra != null) {
        onExtra();
      }
      return;
    }
    showAccountActionPickerSheet(
      context: context,
      title: title,
      accounts: writable,
      onSelectAccount: onAccount,
      extraActionLabel: extraLabel,
      extraActionIcon: extraIcon,
      onExtraAction: onExtra,
    );
  }

  void _openListsBottomSheet({
    required MammothPalette palette,
    required AppLocalizations l10n,
    required bool showRibbons,
  }) {
    MammothHaptics.selection();
    showMammothBottomSheet<String>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  l10n.toolLists,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              ListTile(
                key: const Key('timeline_list_option_default'),
                leading: Icon(
                  Icons.home_rounded,
                  size: 20,
                  color: _selectedListKey.isEmpty
                      ? palette.accent
                      : palette.textSecondary,
                ),
                title: Text(
                  l10n.timelineHome,
                  style: TextStyle(
                    fontWeight: _selectedListKey.isEmpty
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
                trailing: _selectedListKey.isEmpty
                    ? Icon(Icons.check_rounded, size: 18, color: palette.accent)
                    : null,
                onTap: () => Navigator.of(sheetCtx).pop(''),
              ),
              if (_availableLists.isNotEmpty) const Divider(height: 1),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final entry in _availableLists)
                      ListTile(
                        key: Key('timeline_list_option_${entry.list.id}'),
                        leading: showRibbons
                            ? Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: Color(entry.account.ribbonColorValue),
                                  shape: BoxShape.circle,
                                ),
                              )
                            : Icon(
                                Icons.list_alt_rounded,
                                size: 20,
                                color:
                                    _selectedListKey ==
                                        '${entry.account.id}::${entry.list.id}'
                                    ? palette.accent
                                    : palette.textSecondary,
                              ),
                        title: Text(
                          entry.list.title,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight:
                                _selectedListKey ==
                                    '${entry.account.id}::${entry.list.id}'
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                        subtitle: showRibbons
                            ? Text(
                                entry.account.fullHandle,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: palette.textSecondary,
                                ),
                              )
                            : null,
                        trailing:
                            _selectedListKey ==
                                '${entry.account.id}::${entry.list.id}'
                            ? Icon(
                                Icons.check_rounded,
                                size: 18,
                                color: palette.accent,
                              )
                            : null,
                        onTap: () =>
                            Navigator.of(sheetCtx)
                                .pop('${entry.account.id}::${entry.list.id}'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ).then((selectedKey) {
      if (selectedKey == null || !mounted) return;
      MammothHaptics.selection();
      var selectedTitle = '';
      if (selectedKey.isNotEmpty) {
        for (final entry in _availableLists) {
          if ('${entry.account.id}::${entry.list.id}' == selectedKey) {
            selectedTitle = entry.list.title;
            break;
          }
        }
      }
      widget.appState.setDefaultFeedList(selectedKey, selectedTitle);
      _anchor.resetForTopOfFeed();
      setState(() {
        _timelineKind = TimelineKind.home;
        _selectedListKey = selectedKey;
        _selectedListTitle = selectedTitle;
      });
      unawaited(_clearSavedViewportAnchor());
      _loadFeed(reset: true);
    });
  }

  void _switchTimelineBySwipe(int delta, bool hasWritableAccount) {
    final available = <TimelineKind>[
      if (hasWritableAccount) TimelineKind.home,
      TimelineKind.local,
      TimelineKind.federated,
    ];
    final currentIdx = available.indexOf(_timelineKind);
    if (currentIdx < 0) return;
    final nextIdx = currentIdx + delta;
    if (nextIdx < 0 || nextIdx >= available.length) return;
    final target = available[nextIdx];
    MammothHaptics.selection();
    _anchor.resetForTopOfFeed();
    unawaited(_clearSavedViewportAnchor(target.name));
    setState(() => _timelineKind = target);
    _loadFeed(reset: true);
  }

  Future<void> _shareStatus(Status status) async {
    final raw = status.url;
    final clean = widget.appState.maybeSanitizeUrl(raw);
    await Clipboard.setData(ClipboardData(text: clean));
    if (!mounted) return;
    // Only claim the link was cleaned when sanitization actually changed it.
    final label = clean != raw ? 'Copied clean link' : 'Copied link';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$label: $clean')));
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

  Future<void> _translateStatus(
    Account account,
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
      account: account,
      fallbackAccounts: widget.appState.accounts,
    );
  }

  void _openProfile(Account account, StatusAccount target) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          appState: widget.appState,
          viewerAccount: account,
          initialAccount: target,
        ),
      ),
    );
  }

  Future<void> _followOnAmicDialog() async {
    final actor = await showTextPromptDialog(
      context,
      title: 'Follow ActivityPub actor',
      hintText: '@alice@mastodon.social or actor URI',
      confirmLabel: 'Follow',
    );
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

  Future<void> _unfollowOnAmic(String actor) async {
    final client = widget.appState.createAmicClient();
    try {
      await client.unfollowActor(actor);
      await _loadFeed();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Unfollow failed: $e')));
      }
    } finally {
      client.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final accounts = widget.appState.accounts;
    final activeAccount = widget.appState.activeAccount;
    if (accounts.isEmpty || activeAccount == null) {
      return _EmptyWelcomeView(appState: widget.appState);
    }

    final timelineAccounts = _timelineAccounts;
    if (timelineAccounts.isEmpty) {
      return _buildAmicHome(activeAccount);
    }

    final hasWritableAccount = timelineAccounts.any((a) => !a.isReadOnly);
    final mainAccountId = timelineAccounts.first.id;
    final showRibbons = timelineAccounts.length > 1;
    final selectedList = _timelineKind == TimelineKind.home
        ? _resolveSelectedList()
        : null;
    final hasMoreAny = selectedList != null
        ? (_hasMoreByAccountId[selectedList.account.id] ?? false)
        : _feedMastodonAccounts.any((a) => _hasMoreByAccountId[a.id] ?? false);
    final displayEntries = _buildDisplayEntries();

    // Resolve the current viewport anchor index so items inserted or resized
    // above the anchor grow upward in the negative sliver without shifting
    // the toot the user is currently looking at.
    final anchorIndex = _anchor.anchorIndexIn(displayEntries);

    Widget buildFeedCard(FeedThreadGroup group) {
      final owner = group.primaryAccount ?? timelineAccounts.first;
      return VisibleGroupReporter(
        trackingKey: '${owner.id}_${group.rootId}',
        group: group,
        onMount: (key, grp, ctx) =>
            _mountedGroups[key] = (group: grp, context: ctx),
        onUnmount: (key, ctx) {
          if (_mountedGroups[key]?.context == ctx) {
            _mountedGroups.remove(key);
          }
        },
        child: FeedThreadCard(
          key: ValueKey('feed_group_${owner.id}_${group.rootId}'),
          group: group,
          sanitizeLinks: widget.appState.settings.sanitizeLinks,
          showAccountRibbon: showRibbons,
          mainAccountId: mainAccountId,
          onOpenThread: (status) {
            _readTracker.markGroupRead(group);
            _openThread(owner, status);
          },
          onReply: (status) {
            _readTracker.markGroupRead(group);
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ComposeScreen(
                  appState: widget.appState,
                  account: owner,
                  replyTo: status,
                  conversationStatuses: group.allNodes
                      .map((n) => n.status)
                      .toList(growable: false),
                ),
              ),
            );
          },
          onReplyLongPress: (status) => _pickAccountForAction(
            title: l10n.reply,
            status: status,
            onAccount: (acct) {
              _readTracker.markGroupRead(group);
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ComposeScreen(
                    appState: widget.appState,
                    account: acct,
                    replyTo: status,
                    conversationStatuses: group.allNodes
                        .map((n) => n.status)
                        .toList(growable: false),
                  ),
                ),
              );
            },
          ),
          onBoost: owner.kind == ServerKind.mastodon
              ? (status) {
                  _readTracker.markGroupRead(group);
                  _toggleBoost(owner, status);
                }
              : null,
          onBoostLongPress: owner.kind == ServerKind.mastodon
              ? (status) => _pickAccountForAction(
                  title: l10n.boost,
                  status: status,
                  onAccount: (acct) {
                    _readTracker.markGroupRead(group);
                    _toggleBoost(acct, status);
                  },
                  extraLabel: !owner.isReadOnly && status.canQuote
                      ? l10n.quotePost
                      : null,
                  extraIcon: Icons.format_quote_rounded,
                  onExtra: !owner.isReadOnly && status.canQuote
                      ? () {
                          _readTracker.markGroupRead(group);
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ComposeScreen(
                                appState: widget.appState,
                                account: owner,
                                quoteStatus: status,
                              ),
                            ),
                          );
                        }
                      : null,
                )
              : null,
          onQuote: !owner.isReadOnly && owner.kind == ServerKind.mastodon
              ? (status) {
                  _readTracker.markGroupRead(group);
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ComposeScreen(
                        appState: widget.appState,
                        account: owner,
                        quoteStatus: status,
                      ),
                    ),
                  );
                }
              : null,
          onFavourite: (status) {
            _readTracker.markGroupRead(group);
            _toggleFavourite(owner, status);
          },
          onFavouriteLongPress: (status) => _pickAccountForAction(
            title: l10n.favourite,
            status: status,
            onAccount: (acct) {
              _readTracker.markGroupRead(group);
              _toggleFavourite(acct, status);
            },
          ),
          onBookmark: (status) {
            _readTracker.markGroupRead(group);
            _toggleBookmark(owner, status);
          },
          onBookmarkLongPress: (status) => _pickAccountForAction(
            title: l10n.bookmark,
            status: status,
            onAccount: (acct) {
              _readTracker.markGroupRead(group);
              _toggleBookmark(acct, status);
            },
          ),
          canEdit: owner.ownsStatus,
          onEdit: (status) {
            _readTracker.markGroupRead(group);
            _editStatus(owner, status);
          },
          onShare: _shareStatus,
          onTranslate: (status) => _translateStatus(owner, status),
          onTranslatePickLanguage: (status) =>
              _translateStatus(owner, status, pickLanguage: true),
          translationService: widget.appState.translationService,
          onOpenUrl: _openUrl,
          onOpenProfile: (acct) => _openProfile(owner, acct),
        ),
      );
    }

    Widget buildDisplayEntry(FeedDisplayEntry entry) {
      final key = _entryKey(entry);
      final statusIds = _entryStatusIds(entry);
      final body = switch (entry) {
        ActiveFeedGroupEntry activeEntry => buildFeedCard(activeEntry.group),
        CollapsedReadBlockEntry block => CollapsedReadBlockTile(
          key: ValueKey(block.blockKey),
          block: block,
          expanded: _expandedReadBlockKeys.contains(block.blockKey),
          onToggle: () {
            _setStatePreservingViewport(() {
              if (!_expandedReadBlockKeys.remove(block.blockKey)) {
                _expandedReadBlockKeys.add(block.blockKey);
              }
            });
          },
          groupBuilder: (group, _) => buildFeedCard(group),
        ),
      };
      return EntryViewportReporter(
        key: ValueKey('entry_$key'),
        entryKey: key,
        statusIds: statusIds,
        onMount: (k, ids, ctx) =>
            _mountedEntries[k] = (entryKey: k, statusIds: ids, context: ctx),
        onUnmount: (k, ctx) {
          if (_mountedEntries[k]?.context == ctx) {
            _mountedEntries.remove(k);
          }
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [body, const Divider(height: 1)],
        ),
      );
    }

    final entryKeyToIndex = <String, int>{
      for (var i = 0; i < displayEntries.length; i++)
        'entry_${_entryKey(displayEntries[i])}': i,
    };

    final palette = MammothPalette.of(context);
    final segments = [
      (
        key: const Key('timeline_kind_home'),
        value: TimelineKind.home,
        icon: Icons.home_rounded,
        tooltip: l10n.timelineHome,
        enabled: hasWritableAccount,
      ),
      (
        key: const Key('timeline_kind_local'),
        value: TimelineKind.local,
        icon: Icons.groups_rounded,
        tooltip: l10n.timelineLocal,
        enabled: true,
      ),
      (
        key: const Key('timeline_kind_federated'),
        value: TimelineKind.federated,
        icon: Icons.public_rounded,
        tooltip: l10n.timelineFederated,
        enabled: true,
      ),
    ];

    final showReplies = widget.appState.settings.showRepliesInFeed;
    final isListActive =
        _timelineKind == TimelineKind.home && selectedList != null;
    final activeListLabel = _selectedListTitle.isNotEmpty
        ? _selectedListTitle
        : l10n.toolLists;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 40,
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: palette.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Row(
                    children: [
                      for (var i = 0; i < segments.length; i++) ...[
                        if (i > 0) Container(width: 1, color: palette.border),
                        Expanded(
                          child: Tooltip(
                            message: segments[i].tooltip,
                            child: InkWell(
                              key: segments[i].key,
                              onTap: !segments[i].enabled
                                  ? null
                                  : () {
                                      MammothHaptics.selection();
                                      final target = segments[i].value;
                                      if (target == TimelineKind.home &&
                                          _timelineKind == TimelineKind.home) {
                                        handleHomeButtonPressed();
                                      } else if (target == _timelineKind) {
                                        _scrollToNewestPosts();
                                        _loadFeed(reset: false);
                                      } else {
                                        _anchor.resetForTopOfFeed();
                                        unawaited(
                                          _clearSavedViewportAnchor(
                                            target.name,
                                          ),
                                        );
                                        setState(() => _timelineKind = target);
                                        _loadFeed(reset: true);
                                      }
                                    },
                              child: Container(
                                color: _timelineKind == segments[i].value
                                    ? palette.accent.withValues(alpha: 0.16)
                                    : Colors.transparent,
                                alignment: Alignment.center,
                                child: Icon(
                                  segments[i].icon,
                                  size: 20,
                                  color: !segments[i].enabled
                                      ? palette.textSecondary.withValues(
                                          alpha: 0.4,
                                        )
                                      : (_timelineKind == segments[i].value
                                            ? palette.accent
                                            : palette.textSecondary),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (hasWritableAccount) ...[
                const SizedBox(width: 8),
                Tooltip(
                  message: isListActive
                      ? '${l10n.toolLists}: $activeListLabel'
                      : l10n.toolLists,
                  child: InkWell(
                    key: const Key('timeline_lists_button'),
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => _openListsBottomSheet(
                      palette: palette,
                      l10n: l10n,
                      showRibbons: showRibbons,
                    ),
                    child: Container(
                      height: 40,
                      padding: EdgeInsets.symmetric(
                        horizontal: isListActive ? 10 : 9,
                      ),
                      decoration: BoxDecoration(
                        color: isListActive
                            ? palette.accent.withValues(alpha: 0.16)
                            : palette.surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isListActive ? palette.accent : palette.border,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.list_alt_rounded,
                            size: 19,
                            color: isListActive
                                ? palette.accent
                                : palette.textSecondary,
                          ),
                          if (isListActive) ...[
                            const SizedBox(width: 5),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 96),
                              child: Text(
                                activeListLabel,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: palette.accent,
                                ),
                              ),
                            ),
                          ],
                          Icon(
                            Icons.arrow_drop_down_rounded,
                            size: 18,
                            color: isListActive
                                ? palette.accent
                                : palette.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 8),
              Tooltip(
                message: showReplies
                    ? 'Showing replies (tap to hide)'
                    : 'Hiding replies (tap to show)',
                child: InkWell(
                  key: const Key('timeline_toggle_replies'),
                  borderRadius: BorderRadius.circular(20),
                  onTap: () {
                    MammothHaptics.selection();
                    _setStatePreservingViewport(() {
                      widget.appState.setShowRepliesInFeed(!showReplies);
                    });
                  },
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: showReplies
                          ? palette.accent.withValues(alpha: 0.16)
                          : palette.surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: showReplies ? palette.accent : palette.border,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      showReplies
                          ? Icons.forum_rounded
                          : Icons.chat_bubble_outline_rounded,
                      size: 19,
                      color: showReplies
                          ? palette.accent
                          : palette.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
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
                TextButton(
                  onPressed: () => _loadFeed(reset: false),
                  child: Text(l10n.retry),
                ),
              ],
            ),
          ),
        Expanded(
          key: _listViewportKey,
          child: GestureDetector(
            key: const Key('timeline_horizontal_swipe'),
            behavior: HitTestBehavior.translucent,
            onHorizontalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0.0;
              if (velocity < -600) {
                _switchTimelineBySwipe(1, hasWritableAccount);
              } else if (velocity > 600) {
                _switchTimelineBySwipe(-1, hasWritableAccount);
              }
            },
            child: Stack(
              children: [
                RefreshIndicator(
                  onRefresh: () {
                    MammothHaptics.selection();
                    return _loadFeed(reset: false);
                  },
                  child: displayEntries.isEmpty && !_loading
                      ? ListView(
                          children: [
                            const SizedBox(height: 80),
                            Center(
                              child: Text(
                                l10n.noPostsYet,
                                style: const TextStyle(
                                  color: MammothColors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        )
                      : NotificationListener<ScrollNotification>(
                          onNotification: (notification) {
                            if (notification is ScrollStartNotification) {
                              if (notification.dragDetails != null) {
                                _anchor.isUserDragging = true;
                                _anchor.userScrollGeneration++;
                              }
                            } else if (notification
                                is ScrollUpdateNotification) {
                              if (notification.dragDetails != null) {
                                _anchor.isUserDragging = true;
                                _anchor.userScrollGeneration++;
                              }
                            } else if (notification is UserScrollNotification) {
                              if (notification.direction !=
                                  ScrollDirection.idle) {
                                _anchor.userScrollGeneration++;
                              }
                            } else if (notification is ScrollEndNotification) {
                              _anchor.isUserDragging = false;
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (!mounted || !_scrollController.hasClients) {
                                  return;
                                }
                                if (_scrollController
                                    .position
                                    .isScrollingNotifier
                                    .value) {
                                  return;
                                }
                                _markVisibleGroupsRead();
                                _commitCurrentViewportAnchor();
                              });
                            }
                            return false;
                          },
                          child: CustomScrollView(
                            controller: _scrollController,
                            center: _centerSliverKey,
                            slivers: [
                              if (anchorIndex > 0)
                                SliverList(
                                  delegate: SliverChildBuilderDelegate(
                                    (context, index) {
                                      // Slivers before `center` grow upward from
                                      // scroll offset 0, so index 0 is immediately
                                      // above the anchored entry.
                                      final entry =
                                          displayEntries[anchorIndex -
                                              1 -
                                              index];
                                      return buildDisplayEntry(entry);
                                    },
                                    childCount: anchorIndex,
                                    findChildIndexCallback: (Key key) {
                                      if (key is! ValueKey<String>) return null;
                                      final entryIdx =
                                          entryKeyToIndex[key.value];
                                      if (entryIdx == null ||
                                          entryIdx >= anchorIndex) {
                                        return null;
                                      }
                                      return anchorIndex - 1 - entryIdx;
                                    },
                                  ),
                                ),
                              SliverList(
                                key: _centerSliverKey,
                                delegate: SliverChildBuilderDelegate(
                                  (context, index) {
                                    final actualIndex = anchorIndex + index;
                                    if (actualIndex == displayEntries.length) {
                                      return SizedBox(
                                        height: 56,
                                        child: Center(
                                          child: _loadingMore
                                              ? const SizedBox(
                                                  width: 22,
                                                  height: 22,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                      ),
                                                )
                                              : TextButton(
                                                  onPressed: _loadMore,
                                                  child: Text(
                                                    l10n.loadOlderPosts,
                                                  ),
                                                ),
                                        ),
                                      );
                                    }
                                    return buildDisplayEntry(
                                      displayEntries[actualIndex],
                                    );
                                  },
                                  childCount:
                                      (displayEntries.length - anchorIndex) +
                                      (hasMoreAny || _loadingMore ? 1 : 0),
                                  findChildIndexCallback: (Key key) {
                                    if (key is! ValueKey<String>) return null;
                                    final entryIdx = entryKeyToIndex[key.value];
                                    if (entryIdx == null ||
                                        entryIdx < anchorIndex) {
                                      return null;
                                    }
                                    return entryIdx - anchorIndex;
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
                if (_loading || _resolvingThreads)
                  const Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: LinearProgressIndicator(minHeight: 2),
                  ),
                if (_newPostsAboveCount > 0)
                  Positioned(
                    top: 10,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: FilledButton.icon(
                        key: const Key('timeline_new_posts_pill'),
                        onPressed: _scrollToNewestPosts,
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                        ),
                        icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                        label: Text(l10n.newPostsPill(_newPostsAboveCount)),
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

  Widget _buildAmicHome(Account active) {
    final l10n = AppLocalizations.of(context);
    final me = _amicMe;
    return RefreshIndicator(
      onRefresh: () => _loadFeed(reset: true),
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          if (_amicError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _amicError!,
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
          if (me == null && _loading)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  l10n.loadingAmicProfile,
                  style: const TextStyle(color: MammothColors.textSecondary),
                ),
              ),
            )
          else if (me == null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.couldNotLoadAmicProfile,
                      style: const TextStyle(
                        color: MammothColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => _loadFeed(reset: true),
                      child: Text(l10n.retry),
                    ),
                  ],
                ),
              ),
            )
          else if (me.notes.isEmpty)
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
                  onPressed: () => _unfollowOnAmic(rel.actor),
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
