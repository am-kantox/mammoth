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

/// Manage Mastodon custom Lists, edit members, and browse List timelines.
class ListsScreen extends StatefulWidget {
  const ListsScreen({super.key, required this.appState, this.clientFactory});

  final AppState appState;
  final MastodonClient Function(Account account)? clientFactory;

  @override
  State<ListsScreen> createState() => _ListsScreenState();
}

class _ListsScreenState extends State<ListsScreen>
    with AsyncScreenState<ListsScreen> {
  Account? _selectedAccount;
  List<UserList> _lists = const [];

  List<Account> get _mastodonAccounts => widget.appState.accounts
      .where((a) => a.kind == ServerKind.mastodon && !a.isReadOnly)
      .toList(growable: false);

  @override
  List<String> get trackedAccountIds =>
      _mastodonAccounts.map((a) => a.id).toList(growable: false);

  @override
  Future<void> loadData() => _loadLists();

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
    _loadLists();
  }

  MastodonClient _clientFor(Account account) {
    if (widget.clientFactory != null) return widget.clientFactory!(account);
    return widget.appState.createMastodonClientFor(account);
  }

  Future<void> _loadLists() async {
    final account = _selectedAccount;
    if (account == null) {
      setState(() {
        _lists = const [];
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
      final fetched = await client.fetchLists();
      if (mounted) {
        setState(() {
          _lists = fetched;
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

  Future<void> _openEditor({UserList? existing}) async {
    final account = _selectedAccount;
    if (account == null) return;
    final result =
        await showDialog<
          ({String title, String repliesPolicy, bool exclusive})
        >(
          context: context,
          builder: (_) => _ListEditorDialog(existing: existing),
        );
    if (result == null || !mounted) return;
    final client = _clientFor(account);
    try {
      if (existing == null) {
        await client.createList(
          title: result.title,
          repliesPolicy: result.repliesPolicy,
          exclusive: result.exclusive,
        );
      } else {
        await client.updateList(
          existing.id,
          title: result.title,
          repliesPolicy: result.repliesPolicy,
          exclusive: result.exclusive,
        );
      }
      await _loadLists();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not save list: $e')));
      }
    } finally {
      client.close();
    }
  }

  Future<void> _deleteList(UserList list) async {
    final account = _selectedAccount;
    if (account == null) return;
    final client = _clientFor(account);
    try {
      await client.deleteList(list.id);
      if (mounted) {
        setState(() {
          _lists = _lists.where((l) => l.id != list.id).toList();
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not delete list: $e')));
      }
    } finally {
      client.close();
    }
  }

  void _openMembers(UserList list) {
    final account = _selectedAccount;
    if (account == null) return;
    showDialog<void>(
      context: context,
      builder: (_) => _ListMembersDialog(
        appState: widget.appState,
        account: account,
        list: list,
        clientFactory: widget.clientFactory,
      ),
    );
  }

  void _openListTimeline(UserList list) {
    final account = _selectedAccount;
    if (account == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _ListTimelineScreen(
          appState: widget.appState,
          account: account,
          list: list,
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
      appBar: AppBar(title: Text(l10n.toolLists)),
      floatingActionButton: _selectedAccount != null
          ? FloatingActionButton.extended(
              key: const Key('lists_add_button'),
              onPressed: () => _openEditor(),
              icon: const Icon(Icons.add_rounded),
              label: Text(l10n.createList),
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
                                _loadLists();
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
                          onPressed: _loadLists,
                          child: Text(l10n.retry),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _loadLists,
                    child: _lists.isEmpty && !loading
                        ? ListView(
                            children: [
                              const SizedBox(height: 80),
                              Center(
                                child: Text(
                                  l10n.noListsYet,
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.only(bottom: 84),
                            itemCount: _lists.length,
                            separatorBuilder: (_, _) => const Divider(),
                            itemBuilder: (context, index) {
                              final list = _lists[index];
                              return SwipeActionTile(
                                itemKey: ValueKey('list_${list.id}'),
                                borderRadius: 0,
                                endAction: SwipeActionConfig(
                                  icon: Icons.delete_outline_rounded,
                                  color: Colors.redAccent,
                                  label: l10n.delete,
                                ),
                                onEndAction: () => _deleteList(list),
                                child: ListTile(
                                  leading: Icon(
                                    Icons.list_alt_rounded,
                                    color: palette.accent,
                                  ),
                                  title: Text(
                                    list.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'Replies: ${list.repliesPolicy}${list.exclusive ? " · Exclusive" : ""}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: palette.textSecondary,
                                    ),
                                  ),
                                  onTap: () => _openListTimeline(list),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Members',
                                        icon: const Icon(
                                          Icons.group_outlined,
                                          size: 20,
                                        ),
                                        onPressed: () => _openMembers(list),
                                      ),
                                      IconButton(
                                        tooltip: 'Edit',
                                        icon: const Icon(
                                          Icons.edit_outlined,
                                          size: 19,
                                        ),
                                        onPressed: () =>
                                            _openEditor(existing: list),
                                      ),
                                      IconButton(
                                        tooltip: l10n.delete,
                                        icon: const Icon(
                                          Icons.delete_outline_rounded,
                                          size: 19,
                                        ),
                                        onPressed: () => _deleteList(list),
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
            ),
    );
  }
}

class _ListEditorDialog extends StatefulWidget {
  const _ListEditorDialog({this.existing});

  final UserList? existing;

  @override
  State<_ListEditorDialog> createState() => _ListEditorDialogState();
}

class _ListEditorDialogState extends State<_ListEditorDialog> {
  late final TextEditingController _titleController;
  late String _repliesPolicy;
  late bool _exclusive;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(
      text: widget.existing?.title ?? '',
    );
    _repliesPolicy = widget.existing?.repliesPolicy ?? 'list';
    _exclusive = widget.existing?.exclusive ?? false;
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(widget.existing == null ? l10n.createList : 'Edit list'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('list_title_input'),
              controller: _titleController,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'List name'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _repliesPolicy,
              decoration: const InputDecoration(
                labelText: 'Show replies to',
                isDense: true,
              ),
              items: const [
                DropdownMenuItem(value: 'list', child: Text('Members of list')),
                DropdownMenuItem(
                  value: 'followed',
                  child: Text('Any followed user'),
                ),
                DropdownMenuItem(value: 'none', child: Text('No one')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _repliesPolicy = v);
              },
            ),
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Hide members from Home timeline'),
              value: _exclusive,
              onChanged: (v) => setState(() => _exclusive = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('list_save_button'),
          onPressed: () {
            final title = _titleController.text.trim();
            if (title.isEmpty) return;
            Navigator.of(context).pop((
              title: title,
              repliesPolicy: _repliesPolicy,
              exclusive: _exclusive,
            ));
          },
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

class _ListMembersDialog extends StatefulWidget {
  const _ListMembersDialog({
    required this.appState,
    required this.account,
    required this.list,
    this.clientFactory,
  });

  final AppState appState;
  final Account account;
  final UserList list;
  final MastodonClient Function(Account account)? clientFactory;

  @override
  State<_ListMembersDialog> createState() => _ListMembersDialogState();
}

class _ListMembersDialogState extends State<_ListMembersDialog> {
  final TextEditingController _searchController = TextEditingController();
  List<StatusAccount> _members = const [];
  List<StatusAccount> _searchResults = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadMembers();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  MastodonClient _client() {
    if (widget.clientFactory != null) {
      return widget.clientFactory!(widget.account);
    }
    return widget.appState.createMastodonClientFor(widget.account);
  }

  Future<void> _loadMembers() async {
    setState(() => _loading = true);
    final client = _client();
    try {
      final members = await client.fetchListAccounts(widget.list.id);
      if (mounted) {
        setState(() {
          _members = members;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    } finally {
      client.close();
    }
  }

  Future<void> _searchAccounts() async {
    final q = _searchController.text.trim();
    if (q.isEmpty) return;
    final client = _client();
    try {
      final res = await client.search(q, type: 'accounts', limit: 10);
      if (mounted) setState(() => _searchResults = res.accounts);
    } finally {
      client.close();
    }
  }

  Future<void> _addMember(StatusAccount account) async {
    final client = _client();
    try {
      await client.addAccountsToList(widget.list.id, [account.id]);
      await _loadMembers();
    } finally {
      client.close();
    }
  }

  Future<void> _removeMember(StatusAccount account) async {
    final client = _client();
    try {
      await client.removeAccountsFromList(widget.list.id, [account.id]);
      if (mounted) {
        setState(() {
          _members = _members.where((m) => m.id != account.id).toList();
        });
      }
    } finally {
      client.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final memberIds = _members.map((m) => m.id).toSet();

    return AlertDialog(
      title: Text('${widget.list.title} · Members'),
      content: SizedBox(
        width: 380,
        height: 400,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    decoration: const InputDecoration(
                      hintText: 'Search @user to add…',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _searchAccounts(),
                  ),
                ),
                const SizedBox(width: 6),
                FilledButton(onPressed: _searchAccounts, child: Text(l10n.go)),
              ],
            ),
            const SizedBox(height: 8),
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: ListView(
                children: [
                  if (_searchResults.isNotEmpty) ...[
                    for (final acct in _searchResults)
                      if (!memberIds.contains(acct.id))
                        ListTile(
                          dense: true,
                          title: Text(acct.effectiveName),
                          subtitle: Text(acct.handle),
                          trailing: IconButton(
                            icon: const Icon(Icons.person_add_alt_1_rounded),
                            onPressed: () => _addMember(acct),
                          ),
                        ),
                    const Divider(),
                  ],
                  for (final m in _members)
                    ListTile(
                      dense: true,
                      title: Text(m.effectiveName),
                      subtitle: Text(m.handle),
                      trailing: IconButton(
                        icon: const Icon(Icons.person_remove_outlined),
                        onPressed: () => _removeMember(m),
                      ),
                    ),
                ],
              ),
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

class _ListTimelineScreen extends StatefulWidget {
  const _ListTimelineScreen({
    required this.appState,
    required this.account,
    required this.list,
    this.clientFactory,
  });

  final AppState appState;
  final Account account;
  final UserList list;
  final MastodonClient Function(Account account)? clientFactory;

  @override
  State<_ListTimelineScreen> createState() => _ListTimelineScreenState();
}

class _ListTimelineScreenState extends State<_ListTimelineScreen> {
  List<Status> _statuses = const [];
  bool _loading = true;
  String? _nextMaxId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  MastodonClient _client() {
    if (widget.clientFactory != null) {
      return widget.clientFactory!(widget.account);
    }
    return widget.appState.createMastodonClientFor(widget.account);
  }

  Future<void> _load({bool append = false}) async {
    setState(() => _loading = true);
    final client = _client();
    try {
      final page = await client.fetchListTimelinePage(
        widget.list.id,
        maxId: append ? _nextMaxId : null,
      );
      final visible = page.statuses.where((s) => !s.isHiddenByFilter).toList();
      if (mounted) {
        setState(() {
          _statuses = append ? [..._statuses, ...visible] : visible;
          _nextMaxId = page.nextMaxId;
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
      appBar: AppBar(title: Text(widget.list.title)),
      body: RefreshIndicator(
        onRefresh: () => _load(append: false),
        child: _loading && _statuses.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _statuses.isEmpty
            ? ListView(
                children: [
                  const SizedBox(height: 80),
                  Center(
                    child: Text(
                      'No posts in this list yet.',
                      style: TextStyle(color: palette.textSecondary),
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
