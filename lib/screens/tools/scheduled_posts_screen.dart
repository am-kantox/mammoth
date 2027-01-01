import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../models/account.dart';
import '../../models/server_tools.dart';
import '../../services/mastodon_client.dart';
import '../../state/app_state.dart';
import '../../state/async_screen_state.dart';
import '../../theme/mammoth_theme.dart';
import '../../widgets/mobile_gestures.dart';

class _ScheduledEntry {
  const _ScheduledEntry({required this.account, required this.status});

  final Account account;
  final ScheduledStatus status;
}

/// View, reschedule, and cancel server-side scheduled posts across connected
/// Mastodon accounts.
class ScheduledPostsScreen extends StatefulWidget {
  const ScheduledPostsScreen({
    super.key,
    required this.appState,
    this.clientFactory,
  });

  final AppState appState;
  final MastodonClient Function(Account account)? clientFactory;

  @override
  State<ScheduledPostsScreen> createState() => _ScheduledPostsScreenState();
}

class _ScheduledPostsScreenState extends State<ScheduledPostsScreen>
    with AsyncScreenState<ScheduledPostsScreen> {
  List<_ScheduledEntry> _items = const [];

  List<Account> get _mastodonAccounts => widget.appState.accounts
      .where((a) => a.kind == ServerKind.mastodon && !a.isReadOnly)
      .toList(growable: false);

  @override
  List<String> get trackedAccountIds =>
      _mastodonAccounts.map((a) => a.id).toList(growable: false);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Future<void> loadData() => _load();

  MastodonClient _clientFor(Account account) {
    if (widget.clientFactory != null) return widget.clientFactory!(account);
    return widget.appState.createMastodonClientFor(account);
  }

  Future<void> _load() async {
    final accounts = _mastodonAccounts;
    if (accounts.isEmpty) {
      setState(() {
        _items = const [];
        loading = false;
      });
      return;
    }
    setState(() {
      loading = true;
      error = null;
    });

    final collected = <_ScheduledEntry>[];
    final errors = <String>[];
    await Future.wait(
      accounts.map((account) async {
        final client = _clientFor(account);
        try {
          final list = await client.fetchScheduledStatuses();
          for (final s in list) {
            collected.add(_ScheduledEntry(account: account, status: s));
          }
        } catch (e) {
          errors.add('${account.host}: $e');
        } finally {
          client.close();
        }
      }),
    );

    collected.sort(
      (a, b) => a.status.scheduledAt.compareTo(b.status.scheduledAt),
    );

    if (mounted) {
      setState(() {
        _items = collected;
        error = AsyncScreenState.joinErrors(errors);
        loading = false;
      });
    }
  }

  Future<void> _reschedule(_ScheduledEntry entry) async {
    final now = DateTime.now();
    final initial = entry.status.scheduledAt.toLocal().isAfter(now)
        ? entry.status.scheduledAt.toLocal()
        : now.add(const Duration(hours: 1));
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !mounted) return;
    final next = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (next.isBefore(DateTime.now().add(const Duration(minutes: 6)))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Scheduled time must be at least 6 minutes ahead.'),
        ),
      );
      return;
    }

    final client = _clientFor(entry.account);
    try {
      await client.updateScheduledStatus(entry.status.id, scheduledAt: next);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not reschedule: $e')));
      }
    } finally {
      client.close();
    }
  }

  Future<void> _cancel(_ScheduledEntry entry) async {
    final client = _clientFor(entry.account);
    try {
      await client.cancelScheduledStatus(entry.status.id);
      if (mounted) {
        setState(() {
          _items = _items
              .where(
                (i) =>
                    !(i.account.id == entry.account.id &&
                        i.status.id == entry.status.id),
              )
              .toList(growable: false);
        });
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
      appBar: AppBar(title: Text(l10n.toolScheduledPosts)),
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
                        TextButton(onPressed: _load, child: Text(l10n.retry)),
                      ],
                    ),
                  ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _load,
                    child: _items.isEmpty && !loading
                        ? ListView(
                            children: [
                              const SizedBox(height: 80),
                              Center(
                                child: Text(
                                  l10n.noScheduledPostsYet,
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.all(12),
                            itemCount: _items.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final entry = _items[index];
                              final s = entry.status;
                              final when = s.scheduledAt
                                  .toLocal()
                                  .toString()
                                  .substring(0, 16);
                              return SwipeActionTile(
                                itemKey: ValueKey(
                                  'scheduled_${entry.account.id}_${s.id}',
                                ),
                                endAction: SwipeActionConfig(
                                  icon: Icons.delete_outline_rounded,
                                  color: Colors.redAccent,
                                  label: l10n.cancel,
                                ),
                                onEndAction: () => _cancel(entry),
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
                                              Icons.schedule_rounded,
                                              size: 16,
                                              color: palette.accent,
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                '$when · ${entry.account.host} · ${s.visibility}',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: palette.textSecondary,
                                                ),
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: 'Reschedule',
                                              visualDensity:
                                                  VisualDensity.compact,
                                              icon: const Icon(
                                                Icons.edit_calendar_outlined,
                                                size: 18,
                                              ),
                                              onPressed: () =>
                                                  _reschedule(entry),
                                            ),
                                            IconButton(
                                              tooltip: l10n.cancel,
                                              visualDensity:
                                                  VisualDensity.compact,
                                              icon: const Icon(
                                                Icons.delete_outline_rounded,
                                                size: 18,
                                              ),
                                              onPressed: () => _cancel(entry),
                                            ),
                                          ],
                                        ),
                                        if (s.spoilerText.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            'CW: ${s.spoilerText}',
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              color: palette.star,
                                            ),
                                          ),
                                        ],
                                        const SizedBox(height: 6),
                                        Text(s.text),
                                        if (s.mediaCount > 0) ...[
                                          const SizedBox(height: 6),
                                          Text(
                                            '${s.mediaCount} attachment(s)',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: palette.textSecondary,
                                            ),
                                          ),
                                        ],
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
