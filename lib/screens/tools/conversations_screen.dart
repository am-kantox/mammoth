import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/e2ee_service.dart';
import '../../core/time_formatter.dart';
import '../../l10n/app_localizations.dart';
import '../../models/account.dart';
import '../../models/server_tools.dart';
import '../../services/mastodon_client.dart';
import '../../state/app_state.dart';
import '../../state/async_screen_state.dart';
import '../../theme/mammoth_theme.dart';
import '../../widgets/mobile_gestures.dart';
import '../../widgets/post_body.dart';
import '../compose_screen.dart';
import '../thread_screen.dart';

/// Direct Messages (Conversations) inbox with inline FEP-e2ee-dm decryption
/// and E2EE key management (generate, publish to profile, backup/restore).
class ConversationsScreen extends StatefulWidget {
  const ConversationsScreen({
    super.key,
    required this.appState,
    this.clientFactory,
  });

  final AppState appState;
  final MastodonClient Function(Account account)? clientFactory;

  @override
  State<ConversationsScreen> createState() => _ConversationsScreenState();
}

class _ConversationsScreenState extends State<ConversationsScreen>
    with AsyncScreenState<ConversationsScreen> {
  Account? _selectedAccount;
  List<DirectConversation> _conversations = const [];

  List<Account> get _mastodonAccounts => widget.appState.accounts
      .where((a) => a.kind == ServerKind.mastodon && !a.isReadOnly)
      .toList(growable: false);

  @override
  List<String> get trackedAccountIds =>
      _mastodonAccounts.map((a) => a.id).toList(growable: false);

  @override
  Future<void> loadData() => _load();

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
    _load();
  }

  MastodonClient _clientFor(Account account) {
    if (widget.clientFactory != null) return widget.clientFactory!(account);
    return widget.appState.createMastodonClientFor(account);
  }

  Future<void> _load() async {
    final account = _selectedAccount;
    if (account == null) {
      setState(() {
        _conversations = const [];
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
      final list = await client.fetchConversations();
      if (mounted) {
        setState(() {
          _conversations = list;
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

  Future<void> _openConversation(DirectConversation conv) async {
    final account = _selectedAccount;
    final status = conv.lastStatus;
    if (account == null || status == null) return;
    if (conv.unread) {
      final client = _clientFor(account);
      try {
        await client.markConversationRead(conv.id);
        if (mounted) {
          setState(() {
            _conversations = _conversations
                .map((c) => c.id == conv.id ? c.copyWith(unread: false) : c)
                .toList(growable: false);
          });
        }
      } catch (_) {
      } finally {
        client.close();
      }
    }
    if (!mounted) return;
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

  Future<void> _deleteConversation(DirectConversation conv) async {
    final account = _selectedAccount;
    if (account == null) return;
    final l10n = AppLocalizations.of(context);
    // Deleting a DM thread is irreversible — confirm first.
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.delete),
        content: const Text('Delete this conversation? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final client = _clientFor(account);
    try {
      await client.deleteConversation(conv.id);
      if (mounted) {
        setState(() {
          _conversations = _conversations
              .where((c) => c.id != conv.id)
              .toList(growable: false);
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not delete: $e')));
      }
    } finally {
      client.close();
    }
  }

  Future<void> _openKeysDialog() async {
    final account = _selectedAccount;
    if (account == null) return;
    final identity = await widget.appState.e2eeKeyStore.getOrCreateIdentity(
      account.id,
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _E2eeKeysDialog(
        appState: widget.appState,
        account: account,
        identity: identity,
        clientFactory: widget.clientFactory,
      ),
    );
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
      appBar: AppBar(
        title: Text(l10n.toolDirectMessages),
        actions: [
          if (_selectedAccount != null)
            IconButton(
              key: const Key('conversations_e2ee_keys_button'),
              tooltip: 'E2EE Keys',
              icon: const Icon(Icons.key_rounded),
              onPressed: _openKeysDialog,
            ),
        ],
      ),
      floatingActionButton: _selectedAccount != null
          ? FloatingActionButton(
              tooltip: 'New encrypted DM',
              onPressed: () async {
                final sent = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => ComposeScreen(
                      appState: widget.appState,
                      account: _selectedAccount,
                      initialEncryptDirect: true,
                      clientFactory: widget.clientFactory,
                    ),
                  ),
                );
                if (sent == true) _load();
              },
              child: const Icon(Icons.lock_rounded),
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
                                _load();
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
                        TextButton(onPressed: _load, child: Text(l10n.retry)),
                      ],
                    ),
                  ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _load,
                    child: _conversations.isEmpty && !loading
                        ? ListView(
                            children: [
                              const SizedBox(height: 80),
                              Center(
                                child: Text(
                                  l10n.noConversationsYet,
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.only(bottom: 84),
                            itemCount: _conversations.length,
                            separatorBuilder: (_, _) => const Divider(),
                            itemBuilder: (context, index) {
                              final conv = _conversations[index];
                              final names = conv.accounts
                                  .map((a) => a.effectiveName)
                                  .join(', ');
                              final last = conv.lastStatus;
                              return SwipeActionTile(
                                itemKey: ValueKey('conv_${conv.id}'),
                                borderRadius: 0,
                                endAction: SwipeActionConfig(
                                  icon: Icons.delete_outline_rounded,
                                  color: Colors.redAccent,
                                  label: l10n.delete,
                                ),
                                onEndAction: () => _deleteConversation(conv),
                                child: InkWell(
                                  onTap: () => _openConversation(conv),
                                  child: Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            if (conv.unread)
                                              Container(
                                                width: 8,
                                                height: 8,
                                                margin: const EdgeInsets.only(
                                                  right: 6,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: palette.accent,
                                                  shape: BoxShape.circle,
                                                ),
                                              ),
                                            Expanded(
                                              child: Text(
                                                names.isNotEmpty
                                                    ? names
                                                    : 'Direct message',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontWeight: conv.unread
                                                      ? FontWeight.w700
                                                      : FontWeight.w600,
                                                  fontSize: 14,
                                                ),
                                              ),
                                            ),
                                            if (last != null)
                                              Text(
                                                formatRelativeTime(
                                                  last.createdAt,
                                                ),
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  color: palette.textSecondary,
                                                ),
                                              ),
                                            IconButton(
                                              tooltip: l10n.delete,
                                              visualDensity:
                                                  VisualDensity.compact,
                                              icon: const Icon(
                                                Icons.delete_outline_rounded,
                                                size: 18,
                                              ),
                                              onPressed: () =>
                                                  _deleteConversation(conv),
                                            ),
                                          ],
                                        ),
                                        if (last != null) ...[
                                          const SizedBox(height: 6),
                                          PostBody(
                                            status: last,
                                            sanitizeLinks: widget
                                                .appState
                                                .settings
                                                .sanitizeLinks,
                                            onOpenUrl: _openUrl,
                                            fontSize: 13.5,
                                            e2eeKeyStore:
                                                widget.appState.e2eeKeyStore,
                                            viewerAccountId:
                                                _selectedAccount?.id,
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

class _E2eeKeysDialog extends StatefulWidget {
  const _E2eeKeysDialog({
    required this.appState,
    required this.account,
    required this.identity,
    this.clientFactory,
  });

  final AppState appState;
  final Account account;
  final E2eeIdentity identity;
  final MastodonClient Function(Account account)? clientFactory;

  @override
  State<_E2eeKeysDialog> createState() => _E2eeKeysDialogState();
}

class _E2eeKeysDialogState extends State<_E2eeKeysDialog> {
  late E2eeIdentity _identity;
  bool _publishing = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    _identity = widget.identity;
  }

  Future<void> _publishToProfile() async {
    setState(() {
      _publishing = true;
      _status = null;
    });
    final client = widget.clientFactory != null
        ? widget.clientFactory!(widget.account)
        : widget.appState.createMastodonClientFor(widget.account);
    try {
      await client.publishE2eePublicKey(_identity.publicKey);
      if (mounted) {
        setState(() => _status = 'Published Mammoth Key to profile fields.');
      }
    } catch (e) {
      if (mounted) setState(() => _status = 'Publish failed: $e');
    } finally {
      client.close();
      if (mounted) setState(() => _publishing = false);
    }
  }

  Future<void> _exportBackup() async {
    final pass = await _promptPassphrase(title: 'Export encrypted key backup');
    if (pass == null || pass.isEmpty || !mounted) return;
    final backup = await E2eeService.exportEncryptedBackup(
      _identity,
      passphrase: pass,
    );
    await Clipboard.setData(ClipboardData(text: backup));
    if (mounted) {
      setState(() => _status = 'Encrypted backup copied to clipboard.');
    }
  }

  Future<void> _importBackup() async {
    final result = await showDialog<({String backup, String passphrase})>(
      context: context,
      builder: (_) => const _ImportBackupDialog(),
    );
    if (result == null || !mounted) return;
    try {
      final imported = await E2eeService.importEncryptedBackup(
        result.backup,
        passphrase: result.passphrase,
      );
      await widget.appState.e2eeKeyStore.saveIdentity(
        widget.account.id,
        imported,
      );
      if (mounted) {
        setState(() {
          _identity = imported;
          _status =
              'Key imported successfully (ID: ${imported.publicKey.keyId}).';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _status = 'Import failed: $e');
    }
  }

  Future<String?> _promptPassphrase({required String title}) {
    return showDialog<String>(
      context: context,
      builder: (_) => _PassphraseDialog(title: title),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    final encoded = _identity.publicKey.encode();

    return AlertDialog(
      title: Text('E2EE Key · ${widget.account.host}'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.appState.e2eeKeyStore.loadFailed) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Colors.redAccent.withValues(alpha: 0.5),
                    ),
                  ),
                  child: const Text(
                    'Your stored E2EE keys could not be read and were reset. '
                    'Publish this new key and share your Safety Number again, '
                    'or restore a backup you exported earlier.',
                    style: TextStyle(fontSize: 12.5, color: Colors.redAccent),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Text(
                'Key ID: ${_identity.publicKey.keyId}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: palette.surfaceElevated,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: palette.border),
                ),
                child: SelectableText(
                  encoded,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11.5,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const Key('e2ee_publish_key_button'),
                    onPressed: _publishing ? null : _publishToProfile,
                    icon: const Icon(Icons.cloud_upload_outlined, size: 16),
                    label: const Text('Publish to profile'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: encoded));
                      setState(() => _status = 'Public key copied.');
                    },
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: Text(l10n.copy),
                  ),
                  OutlinedButton.icon(
                    onPressed: _exportBackup,
                    icon: const Icon(Icons.download_outlined, size: 16),
                    label: const Text('Backup'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _importBackup,
                    icon: const Icon(Icons.upload_outlined, size: 16),
                    label: const Text('Restore'),
                  ),
                ],
              ),
              if (_status != null) ...[
                const SizedBox(height: 10),
                Text(
                  _status!,
                  style: TextStyle(fontSize: 12.5, color: palette.accent),
                ),
              ],
            ],
          ),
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

class _PassphraseDialog extends StatefulWidget {
  const _PassphraseDialog({required this.title});
  final String title;

  @override
  State<_PassphraseDialog> createState() => _PassphraseDialogState();
}

class _PassphraseDialogState extends State<_PassphraseDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        obscureText: true,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Passphrase'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('OK'),
        ),
      ],
    );
  }
}

class _ImportBackupDialog extends StatefulWidget {
  const _ImportBackupDialog();

  @override
  State<_ImportBackupDialog> createState() => _ImportBackupDialogState();
}

class _ImportBackupDialogState extends State<_ImportBackupDialog> {
  final _backupController = TextEditingController();
  final _passController = TextEditingController();

  @override
  void dispose() {
    _backupController.dispose();
    _passController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: const Text('Restore encrypted key backup'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _backupController,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'MAMMOTH-KEY-BACKUP-v1:…',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _passController,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Passphrase'),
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
          onPressed: () => Navigator.of(context).pop((
            backup: _backupController.text.trim(),
            passphrase: _passController.text,
          )),
          child: const Text('Restore'),
        ),
      ],
    );
  }
}
