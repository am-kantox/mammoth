import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/time_formatter.dart';
import '../../l10n/app_localizations.dart';
import '../../models/account.dart';
import '../../models/status.dart';
import '../../services/mastodon_client.dart';
import '../../state/app_state.dart';
import '../../state/async_screen_state.dart';
import '../../theme/mammoth_theme.dart';
import '../../widgets/post_body.dart';
import '../profile_screen.dart';
import '../thread_screen.dart';

class _FavouriteEntry {
  const _FavouriteEntry({required this.account, required this.status});

  final Account account;
  final Status status;
}

/// Browse server-side Favourites across all connected Mastodon accounts.
class FavouritesScreen extends StatefulWidget {
  const FavouritesScreen({
    super.key,
    required this.appState,
    this.clientFactory,
  });

  final AppState appState;
  final MastodonClient Function(Account account)? clientFactory;

  @override
  State<FavouritesScreen> createState() => _FavouritesScreenState();
}

class _FavouritesScreenState extends State<FavouritesScreen>
    with AsyncScreenState<FavouritesScreen> {
  List<_FavouriteEntry> _items = const [];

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

    final collected = <_FavouriteEntry>[];
    final errors = <String>[];
    await Future.wait(
      accounts.map((account) async {
        final client = _clientFor(account);
        try {
          final statuses = await client.fetchFavourites(limit: 40);
          for (final s in statuses) {
            collected.add(_FavouriteEntry(account: account, status: s));
          }
        } catch (e) {
          errors.add('${account.host}: $e');
        } finally {
          client.close();
        }
      }),
    );

    collected.sort((a, b) => b.status.createdAt.compareTo(a.status.createdAt));

    if (mounted) {
      setState(() {
        _items = collected;
        error = AsyncScreenState.joinErrors(errors);
        loading = false;
      });
    }
  }

  Future<void> _unfavourite(_FavouriteEntry entry) async {
    final client = _clientFor(entry.account);
    try {
      await client.toggleFavourite(entry.status.copyWith(favourited: true));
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

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(widget.appState.maybeSanitizeUrl(url));
    if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    final accounts = _mastodonAccounts;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.toolFavourites)),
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
                                  l10n.noFavouritesYet,
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            itemCount: _items.length,
                            separatorBuilder: (_, _) => const Divider(),
                            itemBuilder: (context, index) {
                              final entry = _items[index];
                              final status = entry.status;
                              return InkWell(
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => ThreadScreen(
                                      appState: widget.appState,
                                      account: entry.account,
                                      focalStatus: status,
                                    ),
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    12,
                                    14,
                                    12,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          GestureDetector(
                                            onTap: () => Navigator.of(context)
                                                .push(
                                                  MaterialPageRoute(
                                                    builder: (_) =>
                                                        ProfileScreen(
                                                          appState:
                                                              widget.appState,
                                                          viewerAccount:
                                                              entry.account,
                                                          initialAccount:
                                                              status.account,
                                                          clientFactory: widget
                                                              .clientFactory,
                                                        ),
                                                  ),
                                                ),
                                            child: AccountAvatar(
                                              name:
                                                  status.account.effectiveName,
                                              imageUrl:
                                                  status.account.avatarUrl,
                                              radius: 15,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  status.account.effectiveName,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 13.5,
                                                  ),
                                                ),
                                                Text(
                                                  '${status.account.handle} · ${formatRelativeTime(status.createdAt)}',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    color:
                                                        palette.textSecondary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Unfavourite',
                                            visualDensity:
                                                VisualDensity.compact,
                                            icon: Icon(
                                              Icons.star_rounded,
                                              size: 19,
                                              color: palette.star,
                                            ),
                                            onPressed: () =>
                                                _unfavourite(entry),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      PostBody(
                                        status: status,
                                        sanitizeLinks: widget
                                            .appState
                                            .settings
                                            .sanitizeLinks,
                                        onOpenUrl: _openUrl,
                                        fontSize: 14,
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
