import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/html_text_parser.dart';
import '../../core/time_formatter.dart';
import '../../l10n/app_localizations.dart';
import '../../models/account.dart';
import '../../models/server_tools.dart';
import '../../services/mastodon_client.dart';
import '../../state/app_state.dart';
import '../../state/async_screen_state.dart';
import '../../theme/mammoth_theme.dart';

class _AnnouncementEntry {
  const _AnnouncementEntry({required this.account, required this.announcement});

  final Account account;
  final ServerAnnouncement announcement;
}

/// View and dismiss server announcements across connected Mastodon instances.
class AnnouncementsScreen extends StatefulWidget {
  const AnnouncementsScreen({
    super.key,
    required this.appState,
    this.clientFactory,
  });

  final AppState appState;
  final MastodonClient Function(Account account)? clientFactory;

  @override
  State<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends State<AnnouncementsScreen>
    with AsyncScreenState<AnnouncementsScreen> {
  List<_AnnouncementEntry> _items = const [];

  List<Account> get _mastodonAccounts => widget.appState.accounts
      .where((a) => a.kind == ServerKind.mastodon)
      .toList(growable: false);

  @override
  List<String> get trackedAccountIds =>
      _mastodonAccounts.map((a) => a.id).toList(growable: false);

  @override
  void initState() {
    super.initState();
    _load();
  }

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

    final collected = <_AnnouncementEntry>[];
    final errors = <String>[];
    await Future.wait(
      accounts.map((account) async {
        final client = _clientFor(account);
        try {
          final list = await client.fetchAnnouncements();
          for (final a in list) {
            collected.add(
              _AnnouncementEntry(account: account, announcement: a),
            );
          }
        } catch (e) {
          errors.add('${account.host}: $e');
        } finally {
          client.close();
        }
      }),
    );

    collected.sort(
      (a, b) =>
          b.announcement.publishedAt.compareTo(a.announcement.publishedAt),
    );

    if (mounted) {
      setState(() {
        _items = collected;
        error = AsyncScreenState.joinErrors(errors);
        loading = false;
      });
    }
  }

  @override
  Future<void> loadData() => _load();

  Future<void> _dismiss(_AnnouncementEntry entry) async {
    if (entry.account.isReadOnly) return;
    final client = _clientFor(entry.account);
    try {
      await client.dismissAnnouncement(entry.announcement.id);
      if (mounted) {
        setState(() {
          _items = _items
              .map(
                (i) =>
                    (i.account.id == entry.account.id &&
                        i.announcement.id == entry.announcement.id)
                    ? _AnnouncementEntry(
                        account: i.account,
                        announcement: i.announcement.copyWith(read: true),
                      )
                    : i,
              )
              .toList(growable: false);
        });
      }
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
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.toolAnnouncements)),
      body: Column(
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
                            l10n.noAnnouncementsYet,
                            style: TextStyle(color: palette.textSecondary),
                          ),
                        ),
                      ],
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: _items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final entry = _items[index];
                        final ann = entry.announcement;
                        final baseStyle = TextStyle(
                          color: palette.textPrimary,
                          fontSize: 14,
                          height: 1.38,
                        );
                        final linkStyle = baseStyle.copyWith(
                          color: palette.accent,
                          decoration: TextDecoration.underline,
                        );
                        final spans = parseActivityPubHtml(
                          html: ann.contentHtml,
                          baseStyle: baseStyle,
                          linkStyle: linkStyle,
                          sanitizeLinks: widget.appState.settings.sanitizeLinks,
                          onLinkTap: _openUrl,
                        );
                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: Color(
                                          entry.account.ribbonColorValue,
                                        ),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        '${entry.account.host} · ${formatRelativeTime(ann.publishedAt)}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: palette.textSecondary,
                                        ),
                                      ),
                                    ),
                                    if (!ann.read && !entry.account.isReadOnly)
                                      TextButton(
                                        onPressed: () => _dismiss(entry),
                                        child: const Text('Mark read'),
                                      )
                                    else if (ann.read)
                                      Icon(
                                        Icons.check_circle_outline_rounded,
                                        size: 16,
                                        color: palette.accent,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                SelectableText.rich(
                                  TextSpan(children: spans, style: baseStyle),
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
