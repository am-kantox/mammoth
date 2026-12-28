import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../models/amic_models.dart';
import '../state/app_state.dart';
import '../theme/mammoth_theme.dart';

/// Full Amic client hub (`amic.oeditus.com`):
/// - Discover: Suggestions, Bridges, Reciprocal (with subject & language filters)
/// - Graph: Interactive 2-hop neighborhood graph visualization
/// - Search & Why-Not: Actor search, polite crawl queue, Why-Not diagnostics, corpus summary
/// - Curated: Approved suggestions (with notes + export/import), History & Bookmarks, Sync
class AmicHubScreen extends StatefulWidget {
  const AmicHubScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<AmicHubScreen> createState() => _AmicHubScreenState();
}

class _AmicHubScreenState extends State<AmicHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _poiController = TextEditingController();
  final _subjectsController = TextEditingController();
  final _langsController = TextEditingController();
  final _searchController = TextEditingController();
  final _whyNotActorController = TextEditingController();

  String _discoverMode = 'suggestions';
  AmicSuggestionCollection? _suggestions;
  AmicGraphResponse? _graph;
  AmicGraphNode? _selectedNode;
  List<AmicSearchActor> _searchResults = const [];
  AmicWhyNot? _whyNotResult;
  AmicSummary? _summary;
  AmicApprovedDocument? _approved;
  List<AmicHistoryItem> _history = const [];

  bool _loading = false;
  String? _statusMessage;
  String _lastPrefilledPoi = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    widget.appState.addListener(_syncPersonOfInterest);
    _syncPersonOfInterest();
    _loadSummary();
  }

  String _resolveMainAccountPoi() {
    final active = widget.appState.activeAccount;
    if (active != null && !active.isReadOnly) {
      return active.amicIdentity;
    }
    for (final a in widget.appState.accounts) {
      if (!a.isReadOnly) return a.amicIdentity;
    }
    return '';
  }

  void _syncPersonOfInterest() {
    final nextPoi = _resolveMainAccountPoi();
    final current = _poiController.text.trim();
    if (current.isEmpty || current == _lastPrefilledPoi) {
      if (nextPoi != _poiController.text) {
        _poiController.text = nextPoi;
      }
      _lastPrefilledPoi = nextPoi;
    }
  }

  @override
  void dispose() {
    widget.appState.removeListener(_syncPersonOfInterest);
    _tabController.dispose();
    _poiController.dispose();
    _subjectsController.dispose();
    _langsController.dispose();
    _searchController.dispose();
    _whyNotActorController.dispose();
    super.dispose();
  }

  List<String> _splitCsv(String raw) =>
      raw.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

  Future<void> _loadSummary() async {
    final client = widget.appState.createAmicClient();
    try {
      final summary = await client.fetchSummary();
      if (mounted) setState(() => _summary = summary);
    } catch (_) {
      // Non-fatal if offline.
    } finally {
      client.close();
    }
  }

  Future<void> _runDiscover() async {
    final poi = _poiController.text.trim();
    if (poi.isEmpty) {
      setState(
        () => _statusMessage = 'Enter a handle or ActivityPub URI first.',
      );
      return;
    }
    setState(() {
      _loading = true;
      _statusMessage = null;
    });
    final client = widget.appState.createAmicClient();
    try {
      final subjects = _splitCsv(_subjectsController.text);
      final langs = _splitCsv(_langsController.text);
      final AmicSuggestionCollection result;
      switch (_discoverMode) {
        case 'bridges':
          result = await client.fetchBridges(
            personOfInterest: poi,
            subjects: subjects,
            languages: langs,
          );
        case 'reciprocal':
          result = await client.fetchReciprocal(
            personOfInterest: poi,
            subjects: subjects,
            languages: langs,
          );
        default:
          result = await client.fetchSuggestions(
            personOfInterest: poi,
            subjects: subjects,
            languages: langs,
          );
      }
      if (mounted) setState(() => _suggestions = result);
    } catch (e) {
      if (mounted) setState(() => _statusMessage = e.toString());
    } finally {
      client.close();
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadGraph() async {
    final poi = _poiController.text.trim();
    if (poi.isEmpty) {
      setState(
        () => _statusMessage = 'Enter a handle or ActivityPub URI first.',
      );
      return;
    }
    setState(() {
      _loading = true;
      _statusMessage = null;
    });
    final client = widget.appState.createAmicClient();
    try {
      final graph = await client.fetchGraph(poi);
      if (mounted) {
        setState(() {
          _graph = graph;
          _selectedNode = graph.nodes.isNotEmpty ? graph.nodes.first : null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _statusMessage = e.toString());
    } finally {
      client.close();
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _runSearch() async {
    final q = _searchController.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _loading = true;
      _statusMessage = null;
    });
    final client = widget.appState.createAmicClient();
    try {
      final results = await client.searchActors(q);
      if (mounted) setState(() => _searchResults = results);
    } catch (e) {
      if (mounted) setState(() => _statusMessage = e.toString());
    } finally {
      client.close();
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _runWhyNot() async {
    final poi = _poiController.text.trim();
    final target = _whyNotActorController.text.trim();
    if (poi.isEmpty || target.isEmpty) return;
    setState(() {
      _loading = true;
      _statusMessage = null;
    });
    final client = widget.appState.createAmicClient();
    try {
      final result = await client.fetchWhyNot(
        personOfInterest: poi,
        candidateActor: target,
      );
      if (mounted) setState(() => _whyNotResult = result);
    } catch (e) {
      if (mounted) setState(() => _statusMessage = e.toString());
    } finally {
      client.close();
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _queueCrawl(String actor) async {
    final client = widget.appState.createAmicClient();
    try {
      final msg = await client.queueCrawl(actor);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      client.close();
    }
  }

  Future<void> _loadCurated() async {
    final client = widget.appState.createAmicClient();
    if (!client.isAuthenticated) {
      setState(
        () => _statusMessage = 'Sign in to an Amic account to manage approved suggestions & history.',
      );
      return;
    }
    setState(() {
      _loading = true;
      _statusMessage = null;
    });
    try {
      final approved = await client.fetchApproved();
      final history = await client.fetchHistory();
      if (mounted) {
        setState(() {
          _approved = approved;
          _history = history;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _statusMessage = e.toString());
    } finally {
      client.close();
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _approveActor(String actor) async {
    final client = widget.appState.createAmicClient();
    if (!client.isAuthenticated) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sign in to an Amic account to approve suggestions.'),
        ),
      );
      return;
    }
    try {
      await client.approveSuggestion(actor);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Approved $actor')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      client.close();
    }
  }

  Future<void> _bookmarkActor(String actor) async {
    final client = widget.appState.createAmicClient();
    if (!client.isAuthenticated) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sign in to an Amic account to bookmark actors.'),
        ),
      );
      return;
    }
    try {
      await client.addBookmark(actor);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Bookmarked $actor')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      client.close();
    }
  }

  Future<void> _followActor(String actor) async {
    final client = widget.appState.createAmicClient();
    if (!client.isAuthenticated) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Sign in to an Amic account to send ActivityPub Follow.',
          ),
        ),
      );
      return;
    }
    try {
      await client.followActor(actor);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Sent ActivityPub Follow to $actor')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      client.close();
    }
  }

  Future<void> _editApprovedNote(AmicApprovedItem item) async {
    final controller = TextEditingController(text: item.note ?? '');
    final updated = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'Note for ${item.handle.isNotEmpty ? item.handle : item.actor}',
        ),
        content: TextField(
          controller: controller,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'Personal curation note'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (updated == null) return;

    final client = widget.appState.createAmicClient();
    try {
      await client.setApprovedNote(actor: item.actor, note: updated);
      await _loadCurated();
    } finally {
      client.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        TabBar(
          controller: _tabController,
          isScrollable: true,
          tabs: const [
            Tab(text: 'Discover'),
            Tab(text: 'Graph'),
            Tab(text: 'Search & Why-Not'),
            Tab(text: 'Curated & History'),
          ],
          onTap: (idx) {
            if (idx == 3) _loadCurated();
          },
        ),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        if (_statusMessage != null)
          Container(
            width: double.infinity,
            color: MammothPalette.of(context).surfaceElevated,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Text(
              _statusMessage!,
              style: TextStyle(
                fontSize: 12.5,
                color: MammothPalette.of(context).star,
              ),
            ),
          ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              _buildDiscoverTab(),
              _buildGraphTab(),
              _buildSearchTab(),
              _buildCuratedTab(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDiscoverTab() {
    final palette = MammothPalette.of(context);
    final placeholderStyle = TextStyle(
      color: palette.textSecondary.withValues(alpha: 0.65),
      fontSize: 13.5,
    );

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        TextField(
          controller: _poiController,
          decoration: InputDecoration(
            labelText: 'Person of interest (@handle@host or ActivityPub URI)',
            hintText: '@alice@mastodon.social',
            hintStyle: placeholderStyle,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _subjectsController,
                decoration: InputDecoration(
                  hintText: 'Subjects (csv)',
                  hintStyle: placeholderStyle,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _langsController,
                decoration: InputDecoration(
                  hintText: 'Languages (csv)',
                  hintStyle: placeholderStyle,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: 'suggestions',
              icon: Icon(Icons.auto_awesome_rounded, size: 20),
              tooltip: 'Suggestions',
            ),
            ButtonSegment(
              value: 'bridges',
              icon: Icon(Icons.alt_route_rounded, size: 20),
              tooltip: 'Bridges',
            ),
            ButtonSegment(
              value: 'reciprocal',
              icon: Icon(Icons.sync_alt_rounded, size: 20),
              tooltip: 'Reciprocal',
            ),
          ],
          selected: {_discoverMode},
          onSelectionChanged: (set) =>
              setState(() => _discoverMode = set.first),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _loading ? null : _runDiscover,
                icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                label: const Text('Query Amic'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: _loading
                  ? null
                  : () {
                      if (_poiController.text.trim().isNotEmpty) {
                        _queueCrawl(_poiController.text.trim());
                      }
                    },
              icon: const Icon(Icons.radar_rounded, size: 18),
              label: const Text('Crawl'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_suggestions != null) ...[
          Text(
            '${_suggestions!.totalItems} results for ${_suggestions!.personOfInterest}',
            style: TextStyle(fontSize: 12.5, color: palette.textSecondary),
          ),
          const SizedBox(height: 8),
          for (final item in _suggestions!.items)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.suggestion,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: palette.accent,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: palette.accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${(item.confidence * 100).round()}%',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: palette.accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (final reason in item.reasons)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          '• $reason',
                          style: TextStyle(
                            fontSize: 13,
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        IconButton.outlined(
                          tooltip: 'Approve',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.check_rounded,
                            size: 18,
                            color: palette.accent,
                          ),
                          onPressed: () => _approveActor(item.suggestion),
                        ),
                        const SizedBox(width: 8),
                        IconButton.outlined(
                          tooltip: 'Bookmark',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.bookmark_border_rounded,
                            size: 18,
                            color: palette.accent,
                          ),
                          onPressed: () => _bookmarkActor(item.suggestion),
                        ),
                        const SizedBox(width: 8),
                        IconButton.outlined(
                          tooltip: 'Follow',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.person_add_alt_1_rounded,
                            size: 18,
                            color: palette.accent,
                          ),
                          onPressed: () => _followActor(item.suggestion),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildGraphTab() {
    final graph = _graph;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _poiController,
                decoration: const InputDecoration(
                  labelText: 'Actor for 2-hop graph',
                  hintText: '@alice@mastodon.social',
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _loading ? null : _loadGraph,
              child: const Text('Load'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (graph == null)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Load any indexed actor to visualize their 2-hop Fediverse neighborhood graph, topics, and ranked suggestions.',
                style: TextStyle(color: MammothColors.textSecondary),
              ),
            ),
          )
        else ...[
          if (graph.note != null && graph.note!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                graph.note!,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: MammothColors.star,
                ),
              ),
            ),
          Card(
            child: SizedBox(
              height: 260,
              child: CustomPaint(
                painter: _AmicGraphPainter(
                  nodes: graph.nodes,
                  edges: graph.edges,
                  selectedId: _selectedNode?.id,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Nodes (${graph.nodes.length}) · Edges (${graph.edges.length})',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final node in graph.nodes.take(30))
                ChoiceChip(
                  label: Text(node.name.isNotEmpty ? node.name : node.id),
                  selected: _selectedNode?.id == node.id,
                  onSelected: (_) => setState(() => _selectedNode = node),
                ),
            ],
          ),
          if (_selectedNode != null) ...[
            const SizedBox(height: 10),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _selectedNode!.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${_selectedNode!.id} · cluster: ${_selectedNode!.cluster} · quality: ${(_selectedNode!.quality * 100).round()}%',
                      style: const TextStyle(
                        fontSize: 12,
                        color: MammothColors.textSecondary,
                      ),
                    ),
                    if (_selectedNode!.inclination.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(_selectedNode!.inclination),
                    ],
                    if (_selectedNode!.topics.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final t in _selectedNode!.topics)
                            Chip(
                              label: Text('#$t'),
                              visualDensity: VisualDensity.compact,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildSearchTab() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (_summary != null)
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Amic Corpus Summary',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${_summary!.actors} indexed actors · ${_summary!.follows} follows · ${_summary!.hosts.length} hosts',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: MammothColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchController,
                decoration: const InputDecoration(
                  labelText: 'Search indexed actors',
                  hintText: 'username or domain',
                ),
                onSubmitted: (_) => _runSearch(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _loading ? null : _runSearch,
              child: const Text('Search'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        for (final actor in _searchResults)
          ListTile(
            dense: true,
            title: Text(actor.label),
            subtitle: Text(actor.id),
            trailing: IconButton(
              tooltip: 'Inspect graph',
              icon: const Icon(Icons.hub_outlined, size: 19),
              onPressed: () {
                _poiController.text = actor.id;
                _tabController.animateTo(1);
                _loadGraph();
              },
            ),
          ),
        const SizedBox(height: 14),
        const Divider(),
        const SizedBox(height: 12),
        const Text(
          'Why-Not Inspector',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _whyNotActorController,
          decoration: const InputDecoration(
            labelText: 'Candidate actor (@handle@host or URI)',
            hintText: 'Why was this actor not suggested?',
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.tonal(
          onPressed: _loading ? null : _runWhyNot,
          child: const Text('Explain why not'),
        ),
        if (_whyNotResult != null) ...[
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _whyNotResult!.suggested
                        ? 'Would be suggested'
                        : 'Blocked: ${_whyNotResult!.reason ?? 'unknown'}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _whyNotResult!.suggested
                          ? MammothColors.link
                          : MammothColors.star,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(_whyNotResult!.message),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildCuratedTab() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: _loading ? null : _loadCurated,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Refresh'),
            ),
            if (_approved != null)
              OutlinedButton.icon(
                onPressed: () async {
                  final json = const JsonEncoder.withIndent('  ')
                      .convert(_approved!.toJson());
                  await Clipboard.setData(ClipboardData(text: json));
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Copied amic-approved-suggestions/1 JSON',
                        ),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('Export JSON'),
              ),
            OutlinedButton.icon(
              onPressed: () async {
                final client = widget.appState.createAmicClient();
                if (!client.isAuthenticated) return;
                try {
                  await client.triggerSync();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Fediverse sync triggered')),
                    );
                  }
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text('$e')));
                  }
                } finally {
                  client.close();
                }
              },
              icon: const Icon(Icons.sync_rounded, size: 18),
              label: const Text('Sync Fediverse'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const Text(
          'Approved Suggestions',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        if (_approved == null || _approved!.items.isEmpty)
          const Text(
            'No approved suggestions yet.',
            style: TextStyle(color: MammothColors.textSecondary),
          )
        else
          for (final item in _approved!.items)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(item.handle.isNotEmpty ? item.handle : item.actor),
                subtitle: item.note != null && item.note!.isNotEmpty
                    ? Text(item.note!)
                    : Text(
                        item.actor,
                        style: const TextStyle(
                          fontSize: 12,
                          color: MammothColors.textSecondary,
                        ),
                      ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Edit note',
                      icon: const Icon(Icons.edit_note_rounded, size: 20),
                      onPressed: () => _editApprovedNote(item),
                    ),
                    IconButton(
                      tooltip: 'Remove',
                      icon: const Icon(Icons.delete_outline_rounded, size: 19),
                      onPressed: () async {
                        final client = widget.appState.createAmicClient();
                        try {
                          await client.removeApproved(item.actor);
                          await _loadCurated();
                        } finally {
                          client.close();
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
        const SizedBox(height: 14),
        Row(
          children: [
            const Text(
              'History & Bookmarks',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const Spacer(),
            if (_history.isNotEmpty)
              TextButton(
                onPressed: () async {
                  final client = widget.appState.createAmicClient();
                  try {
                    await client.clearHistory();
                    await _loadCurated();
                  } finally {
                    client.close();
                  }
                },
                child: const Text('Clear all'),
              ),
          ],
        ),
        if (_history.isEmpty)
          const Text(
            'No history items.',
            style: TextStyle(color: MammothColors.textSecondary),
          )
        else
          for (final h in _history)
            ListTile(
              dense: true,
              leading: Chip(
                label: Text(h.kind, style: const TextStyle(fontSize: 11)),
                visualDensity: VisualDensity.compact,
              ),
              title: Text(h.label.isNotEmpty ? h.label : h.query),
              trailing: IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () async {
                  final client = widget.appState.createAmicClient();
                  try {
                    await client.deleteHistoryItem(h.id);
                    await _loadCurated();
                  } finally {
                    client.close();
                  }
                },
              ),
            ),
      ],
    );
  }
}

class _AmicGraphPainter extends CustomPainter {
  _AmicGraphPainter({
    required this.nodes,
    required this.edges,
    required this.selectedId,
  });

  final List<AmicGraphNode> nodes;
  final List<AmicGraphEdge> edges;
  final String? selectedId;

  @override
  void paint(Canvas canvas, Size size) {
    if (nodes.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = math.min(size.width, size.height) * 0.42;

    final positions = <String, Offset>{};
    final nonSeed = nodes.where((n) => !n.seed).toList();
    for (final n in nodes) {
      if (n.seed) {
        positions[n.id] = center;
      }
    }
    for (var i = 0; i < nonSeed.length; i++) {
      final n = nonSeed[i];
      final angle = (2 * math.pi * i) / math.max(1, nonSeed.length);
      final ring = switch (n.cluster) {
        'top_10' => maxRadius * 0.48,
        'next_20' => maxRadius * 0.76,
        _ => maxRadius,
      };
      positions[n.id] = Offset(
        center.dx + ring * math.cos(angle),
        center.dy + ring * math.sin(angle),
      );
    }

    final edgePaint = Paint()
      ..color = MammothColors.border
      ..strokeWidth = 1.0;

    for (final e in edges) {
      final a = positions[e.from];
      final b = positions[e.to];
      if (a != null && b != null) {
        canvas.drawLine(a, b, edgePaint);
      }
    }

    for (final n in nodes) {
      final p = positions[n.id];
      if (p == null) continue;
      final isSelected = n.id == selectedId;
      final color = n.seed
          ? MammothColors.star
          : (n.followed ? MammothColors.link : const Color(0xFF64B5F6));
      final radius = n.seed ? 8.0 : (isSelected ? 7.0 : 4.5);

      canvas.drawCircle(p, radius, Paint()..color = color);
      if (isSelected) {
        canvas.drawCircle(
          p,
          radius + 3,
          Paint()
            ..color = Colors.white70
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AmicGraphPainter oldDelegate) =>
      oldDelegate.nodes != nodes ||
      oldDelegate.edges != edges ||
      oldDelegate.selectedId != selectedId;
}
