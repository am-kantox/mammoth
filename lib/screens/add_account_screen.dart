import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/account.dart';
import '../services/amic_client.dart';
import '../services/lemmy_client.dart';
import '../services/mastodon_client.dart';
import '../state/app_state.dart';
import '../theme/mammoth_theme.dart';

/// Connect a Mastodon-compatible account (mastodon.social, mastodon.ml,
/// infosec.exchange, or any custom host) or an Amic account (amic.oeditus.com).
class AddAccountScreen extends StatefulWidget {
  const AddAccountScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<AddAccountScreen> createState() => _AddAccountScreenState();
}

class _AddAccountScreenState extends State<AddAccountScreen> {
  ServerKind _kind = ServerKind.mastodon;
  final _hostController = TextEditingController(text: 'mastodon.social');
  final _tokenController = TextEditingController();
  final _oauthCodeController = TextEditingController();

  // Amic fields
  final _amicUsernameController = TextEditingController();
  final _amicPasswordController = TextEditingController();
  final _amicDisplayNameController = TextEditingController();
  final _amicInviteController = TextEditingController();
  bool _amicRegisterMode = false;

  // Lemmy fields
  final _lemmyUsernameController = TextEditingController();
  final _lemmyPasswordController = TextEditingController();
  final _lemmyTotpController = TextEditingController();

  MastodonOAuthApp? _pendingOAuthApp;
  String _pendingServerSoftware = '';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _hostController.dispose();
    _tokenController.dispose();
    _oauthCodeController.dispose();
    _amicUsernameController.dispose();
    _amicPasswordController.dispose();
    _amicDisplayNameController.dispose();
    _amicInviteController.dispose();
    _lemmyUsernameController.dispose();
    _lemmyPasswordController.dispose();
    _lemmyTotpController.dispose();
    super.dispose();
  }

  void _selectPreset(PresetInstance preset) {
    setState(() {
      _kind = preset.kind;
      _hostController.text = preset.host;
      _pendingOAuthApp = null;
      _error = null;
    });
  }

  Future<void> _startMastodonOAuth() async {
    final baseUrl = normalizeInstanceUrl(_hostController.text);
    if (baseUrl.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final client = MastodonClient(instanceUrl: baseUrl);
    try {
      final software = await client.detectServerSoftware();
      final app = await client.registerApp(
        scopes: software == 'pixelfed' ? MastodonClient.pixelfedScopes : null,
      );
      final authUri = client.buildAuthorizeUri(app);
      setState(() {
        _pendingOAuthApp = app;
        _pendingServerSoftware = software;
      });
      await launchUrl(authUri, mode: LaunchMode.externalApplication);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finishMastodonOAuth() async {
    final app = _pendingOAuthApp;
    final code = _oauthCodeController.text.trim();
    if (app == null || code.isEmpty) return;

    final baseUrl = normalizeInstanceUrl(_hostController.text);
    setState(() {
      _busy = true;
      _error = null;
    });
    final client = MastodonClient(instanceUrl: baseUrl);
    try {
      final token = await client.exchangeAuthorizationCode(
        app: app,
        code: code,
      );
      final authed = MastodonClient(instanceUrl: baseUrl, accessToken: token);
      try {
        final software = _pendingServerSoftware.isNotEmpty
            ? _pendingServerSoftware
            : await authed.detectServerSoftware();
        final account = await authed.verifyCredentials(
          clientId: app.clientId,
          clientSecret: app.clientSecret,
          software: software,
        );
        await widget.appState.addOrUpdateAccount(account);
        if (mounted) Navigator.of(context).pop(account);
      } finally {
        authed.close();
      }
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connectMastodonWithToken() async {
    final baseUrl = normalizeInstanceUrl(_hostController.text);
    final token = _tokenController.text.trim();
    if (baseUrl.isEmpty || token.isEmpty) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    final client = MastodonClient(instanceUrl: baseUrl, accessToken: token);
    try {
      final software = await client.detectServerSoftware();
      final account = await client.verifyCredentials(software: software);
      await widget.appState.addOrUpdateAccount(account);
      if (mounted) Navigator.of(context).pop(account);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addMastodonReadOnly() async {
    final baseUrl = normalizeInstanceUrl(_hostController.text);
    if (baseUrl.isEmpty) return;
    final host = Uri.parse(baseUrl).host;
    final client = MastodonClient(instanceUrl: baseUrl);
    String software = '';
    try {
      software = await client.detectServerSoftware();
    } finally {
      client.close();
    }
    final account = Account(
      id: 'mastodon:guest@$host',
      kind: ServerKind.mastodon,
      instanceUrl: baseUrl,
      username: 'guest',
      acct: host,
      displayName: host,
      isReadOnly: true,
      software: software,
    );
    await widget.appState.addOrUpdateAccount(account);
    if (mounted) Navigator.of(context).pop(account);
  }

  Future<void> _submitLemmyAuth() async {
    final baseUrl = normalizeInstanceUrl(_hostController.text);
    final username = _lemmyUsernameController.text.trim();
    final password = _lemmyPasswordController.text;
    if (baseUrl.isEmpty || username.isEmpty || password.isEmpty) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    final client = LemmyClient(instanceUrl: baseUrl);
    try {
      final account = await client.login(
        usernameOrEmail: username,
        password: password,
        totp2faToken: _lemmyTotpController.text.trim(),
      );
      await widget.appState.addOrUpdateAccount(account);
      if (mounted) Navigator.of(context).pop(account);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addLemmyReadOnly() async {
    final baseUrl = normalizeInstanceUrl(_hostController.text);
    if (baseUrl.isEmpty) return;
    final host = Uri.parse(baseUrl).host;
    final account = Account(
      id: 'lemmy:guest@$host',
      kind: ServerKind.lemmy,
      instanceUrl: baseUrl,
      username: 'guest',
      acct: host,
      displayName: host,
      isReadOnly: true,
      software: 'lemmy',
    );
    await widget.appState.addOrUpdateAccount(account);
    if (mounted) Navigator.of(context).pop(account);
  }

  Future<void> _submitAmicAuth() async {
    final baseUrl = normalizeInstanceUrl(_hostController.text);
    final username = _amicUsernameController.text.trim();
    final password = _amicPasswordController.text;
    if (baseUrl.isEmpty || username.isEmpty || password.isEmpty) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    final client = AmicClient(instanceUrl: baseUrl);
    try {
      final result = _amicRegisterMode
          ? await client.register(
              username: username,
              password: password,
              displayName: _amicDisplayNameController.text,
              inviteCode: _amicInviteController.text,
            )
          : await client.login(username: username, password: password);

      await widget.appState.addOrUpdateAccount(result.account);
      if (mounted) Navigator.of(context).pop(result.account);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add account')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Quick presets',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: MammothColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in kPresetInstances)
                ChoiceChip(
                  label: Text(preset.name),
                  selected:
                      _hostController.text.trim() == preset.host &&
                      _kind == preset.kind,
                  onSelected: (_) => _selectPreset(preset),
                ),
            ],
          ),
          const SizedBox(height: 16),
          SegmentedButton<ServerKind>(
            segments: const [
              ButtonSegment(
                value: ServerKind.mastodon,
                label: Text('Mastodon'),
                icon: Icon(Icons.public_rounded, size: 17),
              ),
              ButtonSegment(
                value: ServerKind.lemmy,
                label: Text('Lemmy'),
                icon: Icon(Icons.forum_outlined, size: 17),
              ),
              ButtonSegment(
                value: ServerKind.amic,
                label: Text('Amic'),
                icon: Icon(Icons.hub_rounded, size: 17),
              ),
            ],
            selected: {_kind},
            onSelectionChanged: (set) {
              setState(() {
                _kind = set.first;
                _error = null;
                if (_kind == ServerKind.amic &&
                    !_hostController.text.contains('amic')) {
                  _hostController.text = 'amic.oeditus.com';
                } else if (_kind == ServerKind.lemmy &&
                    !_hostController.text.contains('lemmy')) {
                  _hostController.text = 'lemmy.world';
                }
              });
            },
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _hostController,
            decoration: const InputDecoration(
              labelText: 'Instance host or URL',
              hintText: 'mastodon.social, pixelfed.social, lemmy.world',
            ),
            keyboardType: TextInputType.url,
          ),
          const SizedBox(height: 16),
          if (_error != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: Colors.redAccent.withValues(alpha: 0.5),
                ),
              ),
              child: Text(
                _error!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 13),
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (_kind == ServerKind.mastodon) ...[
            FilledButton.icon(
              onPressed: _busy ? null : _startMastodonOAuth,
              icon: const Icon(Icons.open_in_browser_rounded),
              label: const Text('Sign in with browser (OAuth2)'),
            ),
            if (_pendingOAuthApp != null) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _oauthCodeController,
                decoration: const InputDecoration(
                  labelText: 'Paste authorization code',
                  hintText: 'Code shown by your instance after approval',
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _busy ? null : _finishMastodonOAuth,
                child: const Text('Complete OAuth sign-in'),
              ),
            ],
            const SizedBox(height: 18),
            const Divider(),
            const SizedBox(height: 12),
            TextField(
              controller: _tokenController,
              decoration: const InputDecoration(
                labelText: 'Or paste Personal Access Token',
                hintText: 'Development -> New application -> Access token',
              ),
              obscureText: true,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : _connectMastodonWithToken,
                    child: const Text('Connect with token'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextButton(
                    onPressed: _busy ? null : _addMastodonReadOnly,
                    child: const Text('Browse public only'),
                  ),
                ),
              ],
            ),
          ] else if (_kind == ServerKind.lemmy) ...[
            TextField(
              key: const Key('lemmy_username_input'),
              controller: _lemmyUsernameController,
              decoration: const InputDecoration(labelText: 'Username or email'),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('lemmy_password_input'),
              controller: _lemmyPasswordController,
              decoration: const InputDecoration(labelText: 'Password'),
              obscureText: true,
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('lemmy_totp_input'),
              controller: _lemmyTotpController,
              decoration: const InputDecoration(
                labelText: '2FA TOTP code (optional)',
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const Key('lemmy_signin_button'),
                    onPressed: _busy ? null : _submitLemmyAuth,
                    icon: const Icon(Icons.login_rounded),
                    label: const Text('Sign in to Lemmy'),
                  ),
                ),
                const SizedBox(width: 10),
                TextButton(
                  key: const Key('lemmy_guest_button'),
                  onPressed: _busy ? null : _addLemmyReadOnly,
                  child: const Text('Browse public only'),
                ),
              ],
            ),
          ] else ...[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Register new Amic account'),
              value: _amicRegisterMode,
              onChanged: (v) => setState(() => _amicRegisterMode = v),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _amicUsernameController,
              decoration: const InputDecoration(labelText: 'Username'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _amicPasswordController,
              decoration: const InputDecoration(labelText: 'Password'),
              obscureText: true,
            ),
            if (_amicRegisterMode) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _amicDisplayNameController,
                decoration: const InputDecoration(
                  labelText: 'Display name (optional)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _amicInviteController,
                decoration: const InputDecoration(
                  labelText: 'Invite code (optional)',
                ),
              ),
            ],
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _busy ? null : _submitAmicAuth,
              icon: Icon(
                _amicRegisterMode
                    ? Icons.person_add_alt_1_rounded
                    : Icons.login_rounded,
              ),
              label: Text(
                _amicRegisterMode ? 'Register on Amic' : 'Sign in to Amic',
              ),
            ),
          ],
          if (_busy) ...[
            const SizedBox(height: 16),
            const Center(child: CircularProgressIndicator()),
          ],
        ],
      ),
    );
  }
}
