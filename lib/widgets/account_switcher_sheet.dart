import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../state/app_state.dart';
import '../theme/mammoth_theme.dart';
import 'handle_name_text.dart';
import 'post_body.dart';

/// Bottom sheet for switching between multiple Mastodon & Amic accounts or
/// adding/removing accounts.
class AccountSwitcherSheet extends StatelessWidget {
  const AccountSwitcherSheet({
    super.key,
    required this.appState,
    required this.onAddAccount,
  });

  final AppState appState;
  final VoidCallback onAddAccount;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final l10n = AppLocalizations.of(context);
        final palette = MammothPalette.of(context);
        final accounts = appState.accounts;
        final activeId = appState.activeAccount?.id;
        final isSingleAccount = accounts.length <= 1;

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      l10n.accounts,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        onAddAccount();
                      },
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: Text(l10n.addAccount),
                    ),
                  ],
                ),
                const Divider(),
                if (accounts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      l10n.noAccountsConnected,
                      style: TextStyle(color: palette.textSecondary),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: accounts.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final account = accounts[index];
                        final selected = account.id == activeId;
                        final showInFeed = isSingleAccount
                            ? true
                            : account.showInMainFeed;
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              leading: AccountAvatar(
                                name: account.displayName.isNotEmpty
                                    ? account.displayName
                                    : account.username,
                                imageUrl: account.avatarUrl,
                                radius: 20,
                              ),
                              title: Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    margin: const EdgeInsets.only(right: 6),
                                    decoration: BoxDecoration(
                                      color: Color(account.ribbonColorValue),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  Flexible(
                                    child: HandleNameText(
                                      account.displayName.isNotEmpty
                                          ? account.displayName
                                          : account.username,
                                      emojis: account.emojis,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  _KindBadge(kind: account.kind),
                                ],
                              ),
                              subtitle: Text(
                                account.isReadOnly
                                    ? '${account.host} (${l10n.browseOnly})'
                                    : account.fullHandle,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: palette.textSecondary,
                                ),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (selected)
                                    Icon(
                                      Icons.check_circle_rounded,
                                      color: palette.accent,
                                      size: 20,
                                    ),
                                  IconButton(
                                    tooltip: l10n.removeAccount,
                                    icon: Icon(
                                      Icons.delete_outline_rounded,
                                      size: 19,
                                      color: palette.textSecondary,
                                    ),
                                    onPressed: () =>
                                        appState.removeAccount(account.id),
                                  ),
                                ],
                              ),
                              onTap: () async {
                                await appState.switchAccount(account.id);
                                if (context.mounted) {
                                  Navigator.of(context).pop();
                                }
                              },
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(56, 0, 4, 6),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      isSingleAccount
                                          ? l10n.showInMainFeedAlwaysOn
                                          : l10n.showInMainFeed,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: palette.textSecondary,
                                      ),
                                    ),
                                  ),
                                  Transform.scale(
                                    scale: 0.82,
                                    alignment: Alignment.centerRight,
                                    child: Switch(
                                      key: Key(
                                        'account_show_in_feed_${account.id}',
                                      ),
                                      value: showInFeed,
                                      onChanged: isSingleAccount
                                          ? null
                                          : (v) => appState
                                                .setAccountShowInMainFeed(
                                                  account.id,
                                                  v,
                                                ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _KindBadge extends StatelessWidget {
  const _KindBadge({required this.kind});

  final ServerKind kind;

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);
    final isAmic = kind == ServerKind.amic;
    final color = isAmic ? palette.star : palette.accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        isAmic ? 'Amic' : 'Mastodon',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
