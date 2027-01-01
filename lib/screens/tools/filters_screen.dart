import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../models/account.dart';
import '../../models/server_tools.dart';
import '../../services/mastodon_client.dart';
import '../../state/app_state.dart';
import '../../state/async_screen_state.dart';
import '../../theme/mammoth_theme.dart';
import '../../widgets/mobile_gestures.dart';

/// Manage server-side Mastodon Filters v2 (stop-words / keyword filters)
/// across all connected Mastodon accounts.
class FiltersScreen extends StatefulWidget {
  const FiltersScreen({super.key, required this.appState, this.clientFactory});

  final AppState appState;
  final MastodonClient Function(Account account)? clientFactory;

  @override
  State<FiltersScreen> createState() => _FiltersScreenState();
}

class _FiltersScreenState extends State<FiltersScreen>
    with AsyncScreenState<FiltersScreen> {
  Account? _selectedAccount;
  List<ServerFilter> _filters = const [];

  List<Account> get _mastodonAccounts => widget.appState.accounts
      .where((a) => a.kind == ServerKind.mastodon && !a.isReadOnly)
      .toList(growable: false);

  @override
  List<String> get trackedAccountIds =>
      _mastodonAccounts.map((a) => a.id).toList(growable: false);

  @override
  Future<void> loadData() => _loadFilters();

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
    _loadFilters();
  }

  MastodonClient _clientFor(Account account) {
    if (widget.clientFactory != null) return widget.clientFactory!(account);
    return widget.appState.createMastodonClientFor(account);
  }

  Future<void> _loadFilters() async {
    final account = _selectedAccount;
    if (account == null) {
      setState(() {
        _filters = const [];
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
      final list = await client.fetchFilters();
      if (mounted) {
        setState(() {
          _filters = list;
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

  Future<void> _openEditor({ServerFilter? existing}) async {
    final account = _selectedAccount;
    if (account == null) return;
    final result = await showDialog<_FilterDraft>(
      context: context,
      builder: (_) => _FilterEditorDialog(existing: existing),
    );
    if (result == null || !mounted) return;

    final client = _clientFor(account);
    try {
      if (existing == null) {
        await client.createFilter(
          title: result.title,
          context: result.contexts,
          filterAction: result.action,
          expiresInSeconds: result.expiresInSeconds,
          keywords: result.keywords,
        );
      } else {
        final keptIds = result.keywords
            .map((k) => k.id)
            .whereType<String>()
            .toSet();
        final attrs =
            <({String? id, String keyword, bool wholeWord, bool destroy})>[
              for (final kw in result.keywords)
                (
                  id: kw.id,
                  keyword: kw.keyword,
                  wholeWord: kw.wholeWord,
                  destroy: false,
                ),
              for (final old in existing.keywords)
                if (old.id != null && !keptIds.contains(old.id))
                  (
                    id: old.id,
                    keyword: old.keyword,
                    wholeWord: old.wholeWord,
                    destroy: true,
                  ),
            ];
        await client.updateFilter(
          existing.id,
          title: result.title,
          context: result.contexts,
          filterAction: result.action,
          expiresInSeconds: result.expiresInSeconds,
          keywordsAttributes: attrs,
        );
      }
      await _loadFilters();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not save filter: $e')));
      }
    } finally {
      client.close();
    }
  }

  Future<void> _deleteFilter(ServerFilter filter) async {
    final account = _selectedAccount;
    if (account == null) return;
    final client = _clientFor(account);
    try {
      await client.deleteFilter(filter.id);
      if (mounted) {
        setState(() {
          _filters = _filters.where((f) => f.id != filter.id).toList();
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not delete filter: $e')));
      }
    } finally {
      client.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    final accounts = _mastodonAccounts;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.toolFilters)),
      floatingActionButton: _selectedAccount != null
          ? FloatingActionButton.extended(
              key: const Key('filters_add_button'),
              onPressed: () => _openEditor(),
              icon: const Icon(Icons.add_rounded),
              label: Text(l10n.addFilter),
            )
          : null,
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
                                _loadFilters();
                              },
                            ),
                        ],
                      ),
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
                          onPressed: _loadFilters,
                          child: Text(l10n.retry),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _loadFilters,
                    child: _filters.isEmpty && !loading
                        ? ListView(
                            children: [
                              const SizedBox(height: 80),
                              Center(
                                child: Text(
                                  l10n.noFiltersYet,
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 84),
                            itemCount: _filters.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final filter = _filters[index];
                              return SwipeActionTile(
                                itemKey: ValueKey('filter_${filter.id}'),
                                endAction: SwipeActionConfig(
                                  icon: Icons.delete_outline_rounded,
                                  color: Colors.redAccent,
                                  label: l10n.delete,
                                ),
                                onEndAction: () => _deleteFilter(filter),
                                child: Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Icon(
                                              filter.isHide
                                                  ? Icons.visibility_off_rounded
                                                  : Icons.warning_amber_rounded,
                                              size: 18,
                                              color: filter.isHide
                                                  ? Colors.redAccent
                                                  : palette.star,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                filter.title,
                                                style: const TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                            IconButton(
                                              key: Key(
                                                'filter_edit_${filter.id}',
                                              ),
                                              tooltip: l10n.editFilter,
                                              visualDensity:
                                                  VisualDensity.compact,
                                              icon: const Icon(
                                                Icons.edit_outlined,
                                                size: 18,
                                              ),
                                              onPressed: () =>
                                                  _openEditor(existing: filter),
                                            ),
                                            IconButton(
                                              key: Key(
                                                'filter_delete_${filter.id}',
                                              ),
                                              tooltip: l10n.delete,
                                              visualDensity:
                                                  VisualDensity.compact,
                                              icon: const Icon(
                                                Icons.delete_outline_rounded,
                                                size: 18,
                                              ),
                                              onPressed: () =>
                                                  _deleteFilter(filter),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            for (final kw in filter.keywords)
                                              Chip(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                label: Text(
                                                  kw.wholeWord
                                                      ? kw.keyword
                                                      : '*${kw.keyword}*',
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          '${filter.isHide ? "Hide" : "Warn"} · ${filter.context.join(", ")}${filter.expiresAt != null ? " · expires ${filter.expiresAt!.toLocal().toString().substring(0, 16)}" : ""}',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: palette.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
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

class _FilterDraft {
  const _FilterDraft({
    required this.title,
    required this.contexts,
    required this.action,
    required this.keywords,
    this.expiresInSeconds,
  });

  final String title;
  final List<String> contexts;
  final String action;
  final List<FilterKeyword> keywords;
  final int? expiresInSeconds;
}

class _FilterEditorDialog extends StatefulWidget {
  const _FilterEditorDialog({this.existing});

  final ServerFilter? existing;

  @override
  State<_FilterEditorDialog> createState() => _FilterEditorDialogState();
}

class _FilterEditorDialogState extends State<_FilterEditorDialog> {
  static const _allContexts = [
    (id: 'home', label: 'Home'),
    (id: 'notifications', label: 'Notifications'),
    (id: 'public', label: 'Public'),
    (id: 'thread', label: 'Threads'),
    (id: 'account', label: 'Profiles'),
  ];

  late final TextEditingController _titleController;
  final TextEditingController _keywordController = TextEditingController();
  late final Set<String> _contexts;
  late String _action;
  late final List<FilterKeyword> _keywords;
  bool _wholeWord = true;
  int? _expiresInSeconds;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _titleController = TextEditingController(text: e?.title ?? '');
    _contexts = Set<String>.from(e?.context ?? const ['home', 'public']);
    _action = e?.filterAction ?? 'warn';
    _keywords = List<FilterKeyword>.from(e?.keywords ?? const []);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _keywordController.dispose();
    super.dispose();
  }

  void _addKeyword() {
    final text = _keywordController.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _keywords.add(FilterKeyword(keyword: text, wholeWord: _wholeWord));
      _keywordController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);

    return AlertDialog(
      title: Text(widget.existing == null ? l10n.addFilter : l10n.editFilter),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const Key('filter_title_input'),
                controller: _titleController,
                decoration: const InputDecoration(
                  labelText: 'Filter name',
                  hintText: 'e.g. Spoilers, Politics…',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Stop-words / keywords',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('filter_keyword_input'),
                      controller: _keywordController,
                      decoration: const InputDecoration(
                        hintText: 'Add keyword…',
                        isDense: true,
                      ),
                      onSubmitted: (_) => _addKeyword(),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    key: const Key('filter_keyword_add'),
                    onPressed: _addKeyword,
                    child: const Text('Add'),
                  ),
                ],
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'Match whole word',
                  style: TextStyle(fontSize: 12.5),
                ),
                value: _wholeWord,
                onChanged: (v) => setState(() => _wholeWord = v ?? true),
              ),
              if (_keywords.isNotEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (var i = 0; i < _keywords.length; i++)
                      InputChip(
                        label: Text(
                          _keywords[i].wholeWord
                              ? _keywords[i].keyword
                              : '*${_keywords[i].keyword}*',
                        ),
                        onDeleted: () => setState(() => _keywords.removeAt(i)),
                      ),
                  ],
                ),
              const SizedBox(height: 12),
              Text(
                'Filter action',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'warn', label: Text('Warn')),
                  ButtonSegment(value: 'hide', label: Text('Hide')),
                ],
                selected: {_action},
                onSelectionChanged: (s) => setState(() => _action = s.first),
              ),
              const SizedBox(height: 12),
              Text(
                'Apply to',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final ctx in _allContexts)
                    FilterChip(
                      label: Text(
                        ctx.label,
                        style: const TextStyle(fontSize: 12),
                      ),
                      selected: _contexts.contains(ctx.id),
                      onSelected: (selected) {
                        setState(() {
                          if (selected) {
                            _contexts.add(ctx.id);
                          } else if (_contexts.length > 1) {
                            _contexts.remove(ctx.id);
                          }
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int?>(
                initialValue: _expiresInSeconds,
                decoration: const InputDecoration(
                  labelText: 'Expires after',
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(value: null, child: Text('Never')),
                  DropdownMenuItem(value: 3600, child: Text('1 hour')),
                  DropdownMenuItem(value: 86400, child: Text('1 day')),
                  DropdownMenuItem(value: 604800, child: Text('7 days')),
                  DropdownMenuItem(value: 2592000, child: Text('30 days')),
                ],
                onChanged: (v) => setState(() => _expiresInSeconds = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('filter_save_button'),
          onPressed: () {
            final pending = _keywordController.text.trim();
            if (pending.isNotEmpty) {
              _keywords.add(
                FilterKeyword(keyword: pending, wholeWord: _wholeWord),
              );
            }
            final title = _titleController.text.trim();
            if (title.isEmpty) return;
            Navigator.of(context).pop(
              _FilterDraft(
                title: title,
                contexts: _contexts.toList(growable: false),
                action: _action,
                keywords: List<FilterKeyword>.from(_keywords),
                expiresInSeconds: _expiresInSeconds,
              ),
            );
          },
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
