import 'package:material_ui/material_ui.dart';

import '../models/account.dart';
import '../state/app_state.dart';
import '../theme/mammoth_theme.dart';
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
    final palette = MammothPalette.of(context);
    final accounts = appState.accounts;
    final activeId = appState.activeAccount?.id;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'Accounts',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    onAddAccount();
                  },
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add account'),
                ),
              ],
            ),
            const Divider(),
            if (accounts.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  'No accounts connected yet. Connect Mastodon.social, Mastodon.ml, Infosec.exchange, or Amic.',
                  style: TextStyle(color: MammothColors.textSecondary),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: accounts.length,
                  itemBuilder: (context, index) {
                    final account = accounts[index];
                    final selected = account.id == activeId;
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      leading: AccountAvatar(
                        name: account.displayName.isNotEmpty
                            ? account.displayName
                            : account.username,
                        imageUrl: account.avatarUrl,
                        radius: 20,
                      ),
                      title: Row(
                        children: [
                          Flexible(
                            child: Text(
                              account.displayName.isNotEmpty
                                  ? account.displayName
                                  : account.username,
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
                            ? '${account.host} (browse only)'
                            : account.fullHandle,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: MammothColors.textSecondary,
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
                            tooltip: 'Remove account',
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 19,
                              color: MammothColors.textSecondary,
                            ),
                            onPressed: () => appState.removeAccount(account.id),
                          ),
                        ],
                      ),
                      onTap: () async {
                        await appState.switchAccount(account.id);
                        if (context.mounted) Navigator.of(context).pop();
                      },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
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
