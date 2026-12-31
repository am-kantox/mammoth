import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/time_formatter.dart';
import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../models/status.dart';
import '../services/mastodon_client.dart';
import '../services/translation_service.dart';
import '../state/app_state.dart';
import '../theme/mammoth_theme.dart';
import '../widgets/post_body.dart';
import 'profile_screen.dart';
import 'thread_screen.dart';

enum SearchAuthorMode { any, me, specificUser }

enum SearchDatePreset { any, today, pastWeek, pastMonth, custom }

/// Structured, human-friendly Mastodon search filters that compile into exact
/// Mastodon 4.2+ search operator syntax (with no spaces after colons).
class MastodonSearchFilters {
  const MastodonSearchFilters({
    this.keywords = '',
    this.exactPhrase = false,
    this.authorMode = SearchAuthorMode.any,
    this.authorHandle = '',
    this.inLibraryOnly = false,
    this.hasMedia = false,
    this.hasPoll = false,
    this.hasEmbed = false,
    this.isReply = false,
    this.isSensitive = false,
    this.languageCode = '',
    this.datePreset = SearchDatePreset.any,
    this.afterDate,
    this.beforeDate,
    this.duringDate,
  });

  final String keywords;
  final bool exactPhrase;
  final SearchAuthorMode authorMode;
  final String authorHandle;
  final bool inLibraryOnly;
  final bool hasMedia;
  final bool hasPoll;
  final bool hasEmbed;
  final bool isReply;
  final bool isSensitive;
  final String languageCode;
  final SearchDatePreset datePreset;
  final DateTime? afterDate;
  final DateTime? beforeDate;
  final DateTime? duringDate;

  bool get hasAnyFilter =>
      authorMode != SearchAuthorMode.any ||
      inLibraryOnly ||
      hasMedia ||
      hasPoll ||
      hasEmbed ||
      isReply ||
      isSensitive ||
      languageCode.isNotEmpty ||
      datePreset != SearchDatePreset.any ||
      exactPhrase;

  int get activeFilterCount {
    var count = 0;
    if (exactPhrase) count++;
    if (authorMode == SearchAuthorMode.me ||
        (authorMode == SearchAuthorMode.specificUser &&
            authorHandle.trim().isNotEmpty)) {
      count++;
    }
    if (inLibraryOnly) count++;
    if (hasMedia) count++;
    if (hasPoll) count++;
    if (hasEmbed) count++;
    if (isReply) count++;
    if (isSensitive) count++;
    if (languageCode.isNotEmpty) count++;
    if (datePreset != SearchDatePreset.any) count++;
    return count;
  }

  static String formatIsoDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Compiles the friendly UI selections into a valid Mastodon search query.
  String buildQuery({DateTime? now}) {
    final parts = <String>[];
    final trimmed = keywords.trim();
    if (trimmed.isNotEmpty) {
      if (exactPhrase && !trimmed.startsWith('"') && !trimmed.endsWith('"')) {
        parts.add('"$trimmed"');
      } else {
        parts.add(trimmed);
      }
    }

    switch (authorMode) {
      case SearchAuthorMode.any:
        break;
      case SearchAuthorMode.me:
        parts.add('from:me');
      case SearchAuthorMode.specificUser:
        final raw = authorHandle.trim();
        if (raw.isNotEmpty) {
          final normalized = raw.startsWith('@') ? raw : '@$raw';
          parts.add('from:$normalized');
        }
    }

    if (inLibraryOnly) parts.add('in:library');
    if (hasMedia) parts.add('has:media');
    if (hasPoll) parts.add('has:poll');
    if (hasEmbed) parts.add('has:embed');
    if (isReply) parts.add('is:reply');
    if (isSensitive) parts.add('is:sensitive');
    if (languageCode.trim().isNotEmpty) {
      parts.add('language:${languageCode.trim().toLowerCase()}');
    }

    final today = (now ?? DateTime.now()).toLocal();
    switch (datePreset) {
      case SearchDatePreset.any:
        break;
      case SearchDatePreset.today:
        parts.add('during:${formatIsoDate(today)}');
      case SearchDatePreset.pastWeek:
        parts.add(
          'after:${formatIsoDate(today.subtract(const Duration(days: 7)))}',
        );
      case SearchDatePreset.pastMonth:
        parts.add(
          'after:${formatIsoDate(today.subtract(const Duration(days: 30)))}',
        );
      case SearchDatePreset.custom:
        if (duringDate != null) {
          parts.add('during:${formatIsoDate(duringDate!)}');
        } else {
          if (afterDate != null) {
            parts.add('after:${formatIsoDate(afterDate!)}');
          }
          if (beforeDate != null) {
            parts.add('before:${formatIsoDate(beforeDate!)}');
          }
        }
    }

    return parts.join(' ');
  }

  MastodonSearchFilters copyWith({
    String? keywords,
    bool? exactPhrase,
    SearchAuthorMode? authorMode,
    String? authorHandle,
    bool? inLibraryOnly,
    bool? hasMedia,
    bool? hasPoll,
    bool? hasEmbed,
    bool? isReply,
    bool? isSensitive,
    String? languageCode,
    SearchDatePreset? datePreset,
    DateTime? afterDate,
    bool clearAfterDate = false,
    DateTime? beforeDate,
    bool clearBeforeDate = false,
    DateTime? duringDate,
    bool clearDuringDate = false,
  }) {
    return MastodonSearchFilters(
      keywords: keywords ?? this.keywords,
      exactPhrase: exactPhrase ?? this.exactPhrase,
      authorMode: authorMode ?? this.authorMode,
      authorHandle: authorHandle ?? this.authorHandle,
      inLibraryOnly: inLibraryOnly ?? this.inLibraryOnly,
      hasMedia: hasMedia ?? this.hasMedia,
      hasPoll: hasPoll ?? this.hasPoll,
      hasEmbed: hasEmbed ?? this.hasEmbed,
      isReply: isReply ?? this.isReply,
      isSensitive: isSensitive ?? this.isSensitive,
      languageCode: languageCode ?? this.languageCode,
      datePreset: datePreset ?? this.datePreset,
      afterDate: clearAfterDate ? null : (afterDate ?? this.afterDate),
      beforeDate: clearBeforeDate ? null : (beforeDate ?? this.beforeDate),
      duringDate: clearDuringDate ? null : (duringDate ?? this.duringDate),
    );
  }
}

/// Standalone full-screen wrapper around [VisualSearchView] (opened from the
/// top AppBar search icon).
class SearchScreen extends StatelessWidget {
  const SearchScreen({super.key, required this.appState, this.clientFactory});

  final AppState appState;
  final MastodonClient Function(Account account)? clientFactory;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.search)),
      body: VisualSearchView(appState: appState, clientFactory: clientFactory),
    );
  }
}

/// Tech-not-savvy-friendly visual Mastodon search builder & results view.
///
/// Lets users search posts, people, and hashtags with plain-English filters
/// (author lookup-as-you-type, media/poll/link/reply/CW toggles, language
/// dropdown, and calendar date presets) without memorizing Mastodon's operator
/// syntax (`from:`, `has:`, `is:`, `in:`, `before:`, `after:`, `during:`,
/// `language:`).
class VisualSearchView extends StatefulWidget {
  const VisualSearchView({
    super.key,
    required this.appState,
    this.clientFactory,
    this.onOpenByUrl,
  });

  final AppState appState;
  final MastodonClient Function(Account account)? clientFactory;
  final VoidCallback? onOpenByUrl;

  @override
  State<VisualSearchView> createState() => _VisualSearchViewState();
}

class _VisualSearchViewState extends State<VisualSearchView> {
  final TextEditingController _keywordsController = TextEditingController();
  final TextEditingController _authorController = TextEditingController();

  MastodonSearchFilters _filters = const MastodonSearchFilters();
  String _searchScope = 'all';
  bool _filtersExpanded = true;

  // Lookup-as-you-type suggestions for the "Posted by" author picker.
  Timer? _authorDebounce;
  int _authorLookupGen = 0;
  bool _loadingAuthors = false;
  List<StatusAccount> _authorSuggestions = const [];

  MastodonSearchResult? _searchResult;
  String _lastExecutedQuery = '';
  bool _searching = false;
  String? _searchError;

  @override
  void dispose() {
    _authorDebounce?.cancel();
    _keywordsController.dispose();
    _authorController.dispose();
    super.dispose();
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

  MastodonClient _clientFor(Account? account) {
    if (account != null && widget.clientFactory != null) {
      return widget.clientFactory!(account);
    }
    if (account != null) {
      return widget.appState.createMastodonClientFor(account);
    }
    return widget.appState.createMastodonClient();
  }

  void _onAuthorTextChanged(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^@+'), '');
    setState(() {
      _filters = _filters.copyWith(
        authorMode: SearchAuthorMode.specificUser,
        authorHandle: cleaned.isEmpty ? '' : '@$cleaned',
      );
    });
    _authorDebounce?.cancel();
    if (cleaned.length < 2) {
      setState(() {
        _authorSuggestions = const [];
        _loadingAuthors = false;
      });
      return;
    }
    final gen = ++_authorLookupGen;
    _authorDebounce = Timer(const Duration(milliseconds: 200), () async {
      if (!mounted || gen != _authorLookupGen) return;
      setState(() => _loadingAuthors = true);
      final client = _clientFor(_searchAccount);
      try {
        final res = await client.search(
          cleaned,
          type: 'accounts',
          resolve: false,
          limit: 6,
        );
        if (!mounted || gen != _authorLookupGen) return;
        setState(() {
          _authorSuggestions = res.accounts;
          _loadingAuthors = false;
        });
      } catch (_) {
        if (mounted && gen == _authorLookupGen) {
          setState(() {
            _authorSuggestions = const [];
            _loadingAuthors = false;
          });
        }
      } finally {
        client.close();
      }
    });
  }

  void _selectAuthorSuggestion(StatusAccount acct) {
    _authorDebounce?.cancel();
    _authorLookupGen++;
    final handle = acct.handle;
    _authorController.text = handle;
    setState(() {
      _filters = _filters.copyWith(
        authorMode: SearchAuthorMode.specificUser,
        authorHandle: handle,
      );
      _authorSuggestions = const [];
      _loadingAuthors = false;
    });
  }

  Future<void> _pickDate({required String field}) async {
    final initial = switch (field) {
      'after' => _filters.afterDate ?? DateTime.now(),
      'before' => _filters.beforeDate ?? DateTime.now(),
      _ => _filters.duringDate ?? DateTime.now(),
    };
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2016, 1, 1),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (field == 'during') {
        _filters = _filters.copyWith(
          datePreset: SearchDatePreset.custom,
          duringDate: picked,
          clearAfterDate: true,
          clearBeforeDate: true,
        );
      } else if (field == 'after') {
        _filters = _filters.copyWith(
          datePreset: SearchDatePreset.custom,
          afterDate: picked,
          clearDuringDate: true,
        );
      } else {
        _filters = _filters.copyWith(
          datePreset: SearchDatePreset.custom,
          beforeDate: picked,
          clearDuringDate: true,
        );
      }
    });
  }

  void _clearAllFilters() {
    _authorDebounce?.cancel();
    _authorController.clear();
    setState(() {
      _filters = MastodonSearchFilters(keywords: _keywordsController.text);
      _authorSuggestions = const [];
      _loadingAuthors = false;
    });
  }

  Future<void> _runSearch([String? overrideQuery]) async {
    final effectiveFilters = _filters.copyWith(
      keywords: _keywordsController.text,
    );
    final query = (overrideQuery ?? effectiveFilters.buildQuery()).trim();
    if (query.isEmpty) return;

    if (overrideQuery != null) {
      _keywordsController.text = overrideQuery;
      _filters = MastodonSearchFilters(keywords: overrideQuery);
    }

    setState(() {
      _searching = true;
      _searchError = null;
      _lastExecutedQuery = query;
      _filtersExpanded = false;
      _authorSuggestions = const [];
    });

    final client = _clientFor(_searchAccount);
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
    final palette = MammothPalette.of(context);
    final l10n = AppLocalizations.of(context);
    final liveQuery = _filters
        .copyWith(keywords: _keywordsController.text)
        .buildQuery();
    final activeCount = _filters.activeFilterCount;
    final res = _searchResult;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
      children: [
        // 1. Primary keyword input + Search button
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('tools_search_input'),
                controller: _keywordsController,
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _runSearch(),
                decoration: InputDecoration(
                  hintText: 'Words, #hashtags, or @people…',
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  suffixIcon: _keywordsController.text.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear',
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            _keywordsController.clear();
                            setState(() {});
                          },
                        )
                      : null,
                  isDense: true,
                ),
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
        const SizedBox(height: 10),

        // 2. Scope selector + Filters expand/collapse toggle
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final entry in const [
                    ('all', 'Everything'),
                    ('statuses', 'Posts'),
                    ('accounts', 'People'),
                    ('hashtags', 'Hashtags'),
                  ])
                    ChoiceChip(
                      label: Text(
                        entry.$2,
                        style: const TextStyle(fontSize: 12),
                      ),
                      selected: _searchScope == entry.$1,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) {
                        setState(() => _searchScope = entry.$1);
                        if (_lastExecutedQuery.isNotEmpty) {
                          _runSearch();
                        }
                      },
                    ),
                ],
              ),
            ),
            TextButton.icon(
              key: const Key('search_toggle_filters'),
              onPressed: () =>
                  setState(() => _filtersExpanded = !_filtersExpanded),
              icon: Icon(
                _filtersExpanded
                    ? Icons.expand_less_rounded
                    : Icons.tune_rounded,
                size: 18,
              ),
              label: Text(
                activeCount > 0 ? 'Filters ($activeCount)' : 'Filters',
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
          ],
        ),

        // 3. Visual, plain-English filter builder
        if (_filtersExpanded) ...[
          const SizedBox(height: 8),
          Card(
            key: const Key('search_filters_card'),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        'Easy Search Filters',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      if (_filters.hasAnyFilter)
                        TextButton(
                          key: const Key('search_clear_filters'),
                          onPressed: _clearAllFilters,
                          child: const Text(
                            'Reset',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Posted by (from:)
                  Text(
                    'Posted by',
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
                      ChoiceChip(
                        key: const Key('search_author_any'),
                        label: const Text('Anyone'),
                        selected: _filters.authorMode == SearchAuthorMode.any,
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) {
                          _authorController.clear();
                          setState(() {
                            _filters = _filters.copyWith(
                              authorMode: SearchAuthorMode.any,
                              authorHandle: '',
                            );
                            _authorSuggestions = const [];
                          });
                        },
                      ),
                      ChoiceChip(
                        key: const Key('search_author_me'),
                        label: const Text('Only me'),
                        selected: _filters.authorMode == SearchAuthorMode.me,
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) {
                          setState(() {
                            _filters = _filters.copyWith(
                              authorMode: SearchAuthorMode.me,
                            );
                            _authorSuggestions = const [];
                          });
                        },
                      ),
                      ChoiceChip(
                        key: const Key('search_author_specific'),
                        label: const Text('Specific person…'),
                        selected:
                            _filters.authorMode ==
                            SearchAuthorMode.specificUser,
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) {
                          setState(() {
                            _filters = _filters.copyWith(
                              authorMode: SearchAuthorMode.specificUser,
                            );
                          });
                        },
                      ),
                    ],
                  ),
                  if (_filters.authorMode == SearchAuthorMode.specificUser) ...[
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('search_author_input'),
                      controller: _authorController,
                      onChanged: _onAuthorTextChanged,
                      decoration: InputDecoration(
                        labelText: 'Type a name or @username (2+ letters)',
                        prefixIcon: const Icon(
                          Icons.person_search_rounded,
                          size: 19,
                        ),
                        suffixIcon: _loadingAuthors
                            ? const Padding(
                                padding: EdgeInsets.all(10),
                                child: SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            : null,
                        isDense: true,
                      ),
                    ),
                    if (_authorSuggestions.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Material(
                          key: const Key('search_author_suggestions'),
                          color: palette.surfaceElevated,
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(color: palette.border),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final acct in _authorSuggestions)
                                ListTile(
                                  dense: true,
                                  leading: AccountAvatar(
                                    name: acct.effectiveName,
                                    imageUrl: acct.avatarUrl,
                                    radius: 15,
                                  ),
                                  title: Text(
                                    acct.effectiveName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    acct.handle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: palette.textSecondary,
                                    ),
                                  ),
                                  onTap: () => _selectAuthorSuggestion(acct),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],

                  const SizedBox(height: 12),

                  // Must include (has:, is:, in:, exact phrase)
                  Text(
                    'Must include',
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
                      FilterChip(
                        key: const Key('search_filter_media'),
                        avatar: const Icon(
                          Icons.photo_library_outlined,
                          size: 16,
                        ),
                        label: const Text('Photos / Videos'),
                        selected: _filters.hasMedia,
                        visualDensity: VisualDensity.compact,
                        onSelected: (v) => setState(
                          () => _filters = _filters.copyWith(hasMedia: v),
                        ),
                      ),
                      FilterChip(
                        key: const Key('search_filter_poll'),
                        avatar: const Icon(Icons.poll_outlined, size: 16),
                        label: const Text('Poll'),
                        selected: _filters.hasPoll,
                        visualDensity: VisualDensity.compact,
                        onSelected: (v) => setState(
                          () => _filters = _filters.copyWith(hasPoll: v),
                        ),
                      ),
                      FilterChip(
                        key: const Key('search_filter_embed'),
                        avatar: const Icon(Icons.link_rounded, size: 16),
                        label: const Text('Link / Embed'),
                        selected: _filters.hasEmbed,
                        visualDensity: VisualDensity.compact,
                        onSelected: (v) => setState(
                          () => _filters = _filters.copyWith(hasEmbed: v),
                        ),
                      ),
                      FilterChip(
                        key: const Key('search_filter_reply'),
                        avatar: const Icon(Icons.reply_rounded, size: 16),
                        label: const Text('Replies'),
                        selected: _filters.isReply,
                        visualDensity: VisualDensity.compact,
                        onSelected: (v) => setState(
                          () => _filters = _filters.copyWith(isReply: v),
                        ),
                      ),
                      FilterChip(
                        key: const Key('search_filter_sensitive'),
                        avatar: const Icon(
                          Icons.warning_amber_rounded,
                          size: 16,
                        ),
                        label: const Text('Content warning'),
                        selected: _filters.isSensitive,
                        visualDensity: VisualDensity.compact,
                        onSelected: (v) => setState(
                          () => _filters = _filters.copyWith(isSensitive: v),
                        ),
                      ),
                      FilterChip(
                        key: const Key('search_filter_library'),
                        avatar: const Icon(Icons.bookmarks_outlined, size: 16),
                        label: const Text('My library'),
                        selected: _filters.inLibraryOnly,
                        visualDensity: VisualDensity.compact,
                        onSelected: (v) => setState(
                          () => _filters = _filters.copyWith(inLibraryOnly: v),
                        ),
                      ),
                      FilterChip(
                        key: const Key('search_filter_exact'),
                        avatar: const Icon(
                          Icons.format_quote_rounded,
                          size: 16,
                        ),
                        label: const Text('Exact phrase'),
                        selected: _filters.exactPhrase,
                        visualDensity: VisualDensity.compact,
                        onSelected: (v) => setState(
                          () => _filters = _filters.copyWith(exactPhrase: v),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  // Date filter (after:, before:, during:)
                  Text(
                    'When',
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
                      for (final preset in const [
                        (SearchDatePreset.any, 'Any time'),
                        (SearchDatePreset.today, 'Today'),
                        (SearchDatePreset.pastWeek, 'Past 7 days'),
                        (SearchDatePreset.pastMonth, 'Past 30 days'),
                        (SearchDatePreset.custom, 'Pick dates…'),
                      ])
                        ChoiceChip(
                          key: Key('search_date_${preset.$1.name}'),
                          label: Text(preset.$2),
                          selected: _filters.datePreset == preset.$1,
                          showCheckmark: false,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => setState(
                            () => _filters = _filters.copyWith(
                              datePreset: preset.$1,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (_filters.datePreset == SearchDatePreset.custom) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _pickDate(field: 'after'),
                          icon: const Icon(
                            Icons.calendar_today_outlined,
                            size: 15,
                          ),
                          label: Text(
                            _filters.afterDate != null
                                ? 'After ${MastodonSearchFilters.formatIsoDate(_filters.afterDate!)}'
                                : 'After date',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _pickDate(field: 'before'),
                          icon: const Icon(
                            Icons.calendar_today_outlined,
                            size: 15,
                          ),
                          label: Text(
                            _filters.beforeDate != null
                                ? 'Before ${MastodonSearchFilters.formatIsoDate(_filters.beforeDate!)}'
                                : 'Before date',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _pickDate(field: 'during'),
                          icon: const Icon(Icons.event_outlined, size: 15),
                          label: Text(
                            _filters.duringDate != null
                                ? 'On ${MastodonSearchFilters.formatIsoDate(_filters.duringDate!)}'
                                : 'Exact day',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ],

                  const SizedBox(height: 12),

                  // Language dropdown (language:)
                  DropdownButtonFormField<String>(
                    key: const Key('search_language_dropdown'),
                    initialValue: _filters.languageCode,
                    decoration: const InputDecoration(
                      labelText: 'Language',
                      prefixIcon: Icon(Icons.translate_rounded, size: 18),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Any language'),
                      ),
                      for (final lang in kTranslationLanguages)
                        DropdownMenuItem(
                          value: lang.code,
                          child: Text(lang.displayLabel),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setState(
                          () => _filters = _filters.copyWith(languageCode: v),
                        );
                      }
                    },
                  ),

                  if (liveQuery.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      key: const Key('search_query_preview'),
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: palette.surfaceElevated,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: palette.border),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.auto_fix_high_rounded,
                            size: 14,
                            color: palette.accent,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              liveQuery,
                              style: TextStyle(
                                fontSize: 12,
                                fontFamily: 'monospace',
                                color: palette.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          key: const Key('search_apply_button'),
                          onPressed: _searching || liveQuery.isEmpty
                              ? null
                              : () => _runSearch(),
                          icon: const Icon(Icons.search_rounded, size: 18),
                          label: const Text('Search Mastodon'),
                        ),
                      ),
                      if (widget.onOpenByUrl != null) ...[
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: widget.onOpenByUrl,
                          icon: const Icon(Icons.link_rounded, size: 16),
                          label: const Text('Open URL'),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],

        if (_searching) ...[
          const SizedBox(height: 10),
          const LinearProgressIndicator(minHeight: 2),
        ],
        if (_searchError != null) ...[
          const SizedBox(height: 10),
          Text(_searchError!, style: const TextStyle(color: Colors.redAccent)),
        ],

        // 4. Search results or helpful plain-English tip
        if (res == null && !_searching) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: palette.surfaceElevated.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: palette.accent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Tip: On Mastodon, keyword search finds posts from people who opted into search, while #hashtags find any public post your server knows about.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      color: palette.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ] else if (res != null && res.isEmpty && !_searching) ...[
          const SizedBox(height: 36),
          Center(
            child: Text(
              l10n.noResultsFound,
              style: TextStyle(color: palette.textSecondary),
            ),
          ),
        ] else if (res != null) ...[
          if (res.hashtags.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Hashtags',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: palette.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tag in res.hashtags)
                  ActionChip(
                    label: Text('#$tag'),
                    onPressed: () => _runSearch('#$tag'),
                  ),
              ],
            ),
          ],
          if (res.accounts.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'People',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: palette.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            for (final acct in res.accounts)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: AccountAvatar(
                  name: acct.effectiveName,
                  imageUrl: acct.avatarUrl,
                  radius: 18,
                ),
                title: Text(
                  acct.effectiveName,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  acct.handle,
                  style: TextStyle(fontSize: 12, color: palette.textSecondary),
                ),
                onTap: () => _openProfile(_searchAccount, acct),
                trailing: IconButton(
                  tooltip: 'Search posts by ${acct.handle}',
                  icon: const Icon(Icons.manage_search_rounded, size: 20),
                  onPressed: () {
                    _authorController.text = acct.handle;
                    setState(() {
                      _filters = _filters.copyWith(
                        authorMode: SearchAuthorMode.specificUser,
                        authorHandle: acct.handle,
                      );
                      _searchScope = 'statuses';
                    });
                    _runSearch();
                  },
                ),
              ),
          ],
          if (res.statuses.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'Posts',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: palette.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            for (final status in res.statuses)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  onTap: () => _openThread(_searchAccount, status),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            GestureDetector(
                              onTap: () =>
                                  _openProfile(_searchAccount, status.account),
                              child: AccountAvatar(
                                name: status.account.effectiveName,
                                imageUrl: status.account.avatarUrl,
                                radius: 14,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: GestureDetector(
                                onTap: () => _openProfile(
                                  _searchAccount,
                                  status.account,
                                ),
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
                          ],
                        ),
                        const SizedBox(height: 6),
                        PostBody(
                          status: status,
                          sanitizeLinks: widget.appState.settings.sanitizeLinks,
                          onOpenUrl: _openUrl,
                          e2eeKeyStore: widget.appState.e2eeKeyStore,
                          viewerAccountId: _searchAccount?.id,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ],
      ],
    );
  }
}
