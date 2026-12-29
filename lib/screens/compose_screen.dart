import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/e2ee_service.dart';
import '../core/exif_stripper.dart';
import '../core/link_sanitizer.dart';
import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../models/settings.dart';
import '../models/status.dart';
import '../services/clipboard_image_service.dart';
import '../services/e2ee_key_store.dart';
import '../services/mastodon_client.dart';
import '../state/app_state.dart';
import '../theme/mammoth_theme.dart';

class _PendingPhoto {
  _PendingPhoto({
    required this.filename,
    required this.originalBytes,
    required this.processedBytes,
  });

  final String filename;
  final Uint8List originalBytes;
  final Uint8List processedBytes;

  int get bytesStripped => originalBytes.length - processedBytes.length;
}

/// Composer supporting Mastodon posts/replies (with photo upload & EXIF stripping)
/// and Amic public ActivityPub Notes, with live outgoing link sanitization.
class ComposeScreen extends StatefulWidget {
  const ComposeScreen({
    super.key,
    required this.appState,
    this.account,
    this.replyTo,
    this.readClipboardImage,
    this.clientFactory,
    this.initialDirectRecipient,
    this.initialEncryptDirect = false,
  });

  final AppState appState;

  /// Account to publish from (defaults to `appState.activeAccount`).
  final Account? account;
  final Status? replyTo;

  /// Optional override for reading an image from the clipboard (useful in tests).
  final Future<ClipboardImage?> Function()? readClipboardImage;

  /// Optional MastodonClient factory override (useful in tests).
  final MastodonClient Function(Account account)? clientFactory;

  /// Optional `@user@host` to prefill for a direct message.
  final String? initialDirectRecipient;

  /// Whether to start with E2EE enabled (implies `visibility == 'direct'`).
  final bool initialEncryptDirect;

  @override
  State<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends State<ComposeScreen> {
  late final TextEditingController _textController;
  final _spoilerController = TextEditingController();
  final List<_PendingPhoto> _photos = [];
  late String _visibility;
  bool _showCw = false;
  bool _encryptDirect = false;
  DateTime? _scheduledAt;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _encryptDirect = widget.initialEncryptDirect;
    _visibility = (widget.initialDirectRecipient != null || _encryptDirect)
        ? 'direct'
        : normalizePostVisibility(widget.appState.settings.lastPostVisibility);
    final initial = widget.replyTo != null
        ? '${widget.replyTo!.account.handle} '
        : (widget.initialDirectRecipient != null
              ? '${widget.initialDirectRecipient!.startsWith('@') ? widget.initialDirectRecipient! : '@${widget.initialDirectRecipient!}'} '
              : '');
    _textController = TextEditingController(text: initial);
  }

  void _selectVisibility(String value) {
    final normalized = normalizePostVisibility(value);
    if (_visibility == normalized) return;
    setState(() {
      _visibility = normalized;
      if (normalized != 'direct') _encryptDirect = false;
    });
    widget.appState.setLastPostVisibility(normalized);
  }

  @override
  void dispose() {
    _textController.dispose();
    _spoilerController.dispose();
    super.dispose();
  }

  void _attachPhotoBytes({required String filename, required Uint8List bytes}) {
    final stripExif = widget.appState.settings.stripExif;
    final processed = stripExif ? ExifStripper.strip(bytes) : bytes;

    setState(() {
      _photos.add(
        _PendingPhoto(
          filename: filename,
          originalBytes: bytes,
          processedBytes: processed,
        ),
      );
    });
  }

  Future<void> _pickPhoto() async {
    final files = await FilePicker.pickFiles(type: FileType.image);
    if (files.isEmpty) return;
    final file = files.first;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty || !mounted) return;
    _attachPhotoBytes(filename: file.name, bytes: bytes);
  }

  Future<void> _pastePhotoFromClipboard() async {
    final reader = widget.readClipboardImage ?? ClipboardImageService.readImage;
    final image = await reader();
    if (!mounted) return;
    if (image == null || image.bytes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No image found in clipboard.')),
      );
      return;
    }
    _attachPhotoBytes(filename: image.filename, bytes: image.bytes);
  }

  Future<void> _pickSchedule() async {
    final now = DateTime.now();
    final initial = _scheduledAt ?? now.add(const Duration(hours: 1));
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
    final picked = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (picked.isBefore(DateTime.now().add(const Duration(minutes: 6)))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Scheduled time must be at least 6 minutes ahead.'),
        ),
      );
      return;
    }
    setState(() => _scheduledAt = picked);
  }

  Account? get _effectiveAccount =>
      widget.account ?? widget.appState.activeAccount;

  Future<void> _publish() async {
    final account = _effectiveAccount;
    final rawText = _textController.text.trim();
    if (rawText.isEmpty) return;

    if (account == null || account.isReadOnly) {
      setState(
        () => _error = 'Sign in to a Mastodon or Amic account to publish.',
      );
      return;
    }

    setState(() {
      _sending = true;
      _error = null;
    });

    try {
      final sanitize = widget.appState.settings.sanitizeLinks;
      if (account.kind == ServerKind.amic) {
        final client = widget.appState.createAmicClientFor(account);
        try {
          await client.publishNote(content: rawText, sanitizeLinks: sanitize);
        } finally {
          client.close();
        }
      } else {
        final client = widget.clientFactory != null
            ? widget.clientFactory!(account)
            : widget.appState.createMastodonClientFor(account);
        try {
          var payloadText = rawText;
          if (_visibility == 'direct' && _encryptDirect) {
            final mentionRegex = RegExp(
              r'@([A-Za-z0-9_.-]+(?:@[A-Za-z0-9_.-]+)?)',
            );
            final mentions = mentionRegex
                .allMatches(rawText)
                .map((m) => m.group(0)!)
                .toSet()
                .toList();
            if (mentions.isEmpty) {
              throw E2eeException(
                'Mention at least one @recipient to send an encrypted direct message.',
              );
            }

            final recipientKeys = <E2eePublicKey>[];
            final missing = <String>[];
            for (final mention in mentions) {
              final rawHandle = mention.substring(1);
              final canonical = rawHandle.contains('@')
                  ? rawHandle.toLowerCase()
                  : '$rawHandle@${account.host}'.toLowerCase();
              var pubKey = await widget.appState.e2eeKeyStore
                  .parsedPinnedPeerKey(canonical);
              if (pubKey == null) {
                try {
                  final profile = await client.lookupAccount(canonical);
                  pubKey = await E2eeKeyStore.extractPublicKeyFromProfile(
                    profile,
                  );
                  if (pubKey != null) {
                    await widget.appState.e2eeKeyStore.observePeerKey(
                      canonical,
                      pubKey,
                    );
                  }
                } catch (_) {}
              }
              if (pubKey == null) {
                missing.add(mention);
              } else {
                recipientKeys.add(pubKey);
              }
            }
            if (missing.isNotEmpty) {
              throw E2eeException(
                'No published Mammoth E2EE key found for: ${missing.join(", ")}',
              );
            }

            final myIdentity = await widget.appState.e2eeKeyStore
                .getOrCreateIdentity(account.id);
            final cleanBody = rawText
                .replaceAll(mentionRegex, '')
                .trim();
            final envelope = await E2eeService.encryptMessage(
              plaintext: cleanBody,
              sender: myIdentity,
              recipients: recipientKeys,
            );
            payloadText = '${mentions.join(' ')}\n$envelope';
          }

          final mediaIds = <String>[];
          for (final photo in _photos) {
            final uploaded = await client.uploadMedia(
              bytes: photo.originalBytes,
              filename: photo.filename,
              stripExif: widget.appState.settings.stripExif,
            );
            mediaIds.add(uploaded.id);
          }
          await widget.appState.setLastPostVisibility(_visibility);
          await client.postStatus(
            text: payloadText,
            sanitizeLinks: sanitize && !_encryptDirect,
            inReplyToId: widget.replyTo?.id,
            spoilerText: _showCw ? _spoilerController.text : null,
            visibility: _visibility,
            mediaIds: mediaIds,
            scheduledAt: _scheduledAt,
          );
        } finally {
          client.close();
        }
      }

      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = _effectiveAccount;
    final isAmic = account?.kind == ServerKind.amic;
    final sanitize = widget.appState.settings.sanitizeLinks;
    final raw = _textController.text;
    final sanitized = sanitize ? LinkSanitizer.sanitizeText(raw) : raw;
    final linksWillBeCleaned = sanitize && sanitized != raw;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.replyTo != null
              ? 'Reply to ${widget.replyTo!.account.effectiveName}'
              : (isAmic ? 'New Amic Note' : 'New Post'),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: _sending ? null : _publish,
              child: _sending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(_scheduledAt != null ? 'Schedule' : 'Publish'),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (account != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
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
                  Text(
                    '${widget.replyTo != null ? "Replying" : "Posting"} as ${account.fullHandle}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: MammothPalette.of(context).textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          if (_error != null) ...[
            Text(_error!, style: const TextStyle(color: Colors.redAccent)),
            const SizedBox(height: 10),
          ],
          if (_showCw && !isAmic) ...[
            TextField(
              controller: _spoilerController,
              decoration: const InputDecoration(labelText: 'Content warning'),
            ),
            const SizedBox(height: 10),
          ],
          TextField(
            controller: _textController,
            maxLines: 8,
            minLines: 5,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(hintText: 'Write your post…'),
          ),
          if (linksWillBeCleaned) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: MammothPalette.of(context).accent
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: MammothPalette.of(context).accent
                      .withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.cleaning_services_rounded,
                    size: 16,
                    color: MammothPalette.of(context).accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Tracking parameters will be stripped before publishing.',
                      style: TextStyle(
                        fontSize: 12,
                        color: MammothPalette.of(context).accent
                            .withValues(alpha: 0.95),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_photos.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < _photos.length; i++)
                  Chip(
                    avatar: const Icon(Icons.image_outlined, size: 16),
                    label: Text(
                      widget.appState.settings.stripExif
                          ? '${_photos[i].filename} (${_photos[i].bytesStripped > 0 ? "-${_photos[i].bytesStripped}B EXIF" : "EXIF clean"})'
                          : _photos[i].filename,
                    ),
                    onDeleted: () => setState(() => _photos.removeAt(i)),
                  ),
              ],
            ),
          ],
          if (_scheduledAt != null && !isAmic) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: InputChip(
                avatar: const Icon(Icons.schedule_rounded, size: 16),
                label: Text(
                  'Scheduled: ${_scheduledAt!.toLocal().toString().substring(0, 16)}',
                ),
                onDeleted: () => setState(() => _scheduledAt = null),
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (!isAmic)
            Row(
              children: [
                IconButton(
                  tooltip: widget.appState.settings.stripExif
                      ? 'Attach photo (EXIF will be stripped)'
                      : 'Attach photo',
                  onPressed: _pickPhoto,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                ),
                IconButton(
                  key: const Key('compose_paste_image'),
                  tooltip: widget.appState.settings.stripExif
                      ? 'Paste image from clipboard (EXIF will be stripped)'
                      : 'Paste image from clipboard',
                  onPressed: _pastePhotoFromClipboard,
                  icon: const Icon(Icons.content_paste_rounded),
                ),
                IconButton(
                  tooltip: 'Content warning',
                  onPressed: () => setState(() => _showCw = !_showCw),
                  icon: Icon(
                    Icons.warning_amber_rounded,
                    color: _showCw ? MammothColors.star : null,
                  ),
                ),
                IconButton(
                  key: const Key('compose_schedule_button'),
                  tooltip: 'Schedule post',
                  onPressed: _pickSchedule,
                  icon: Icon(
                    Icons.schedule_rounded,
                    color: _scheduledAt != null
                        ? MammothPalette.of(context).accent
                        : null,
                  ),
                ),
                if (_visibility == 'direct')
                  IconButton(
                    key: const Key('compose_e2ee_toggle'),
                    tooltip: _encryptDirect
                        ? 'End-to-end encryption enabled (FEP-e2ee-dm)'
                        : 'Enable end-to-end encryption',
                    onPressed: () =>
                        setState(() => _encryptDirect = !_encryptDirect),
                    icon: Icon(
                      _encryptDirect
                          ? Icons.lock_rounded
                          : Icons.lock_open_rounded,
                      color: _encryptDirect
                          ? MammothPalette.of(context).accent
                          : null,
                    ),
                  ),
                const Spacer(),
                _VisibilityPicker(
                  value: _visibility,
                  onSelected: _selectVisibility,
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _VisibilityOption {
  const _VisibilityOption({
    required this.value,
    required this.label,
    required this.description,
    required this.icon,
  });

  final String value;
  final String label;
  final String description;
  final IconData icon;
}

class _VisibilityPicker extends StatelessWidget {
  const _VisibilityPicker({required this.value, required this.onSelected});

  final String value;
  final ValueChanged<String> onSelected;

  List<_VisibilityOption> _options(AppLocalizations l10n) => [
    _VisibilityOption(
      value: 'public',
      label: l10n.visibilityPublic,
      description: l10n.visibilityPublicDesc,
      icon: Icons.public_rounded,
    ),
    _VisibilityOption(
      value: 'unlisted',
      label: l10n.visibilityUnlisted,
      description: l10n.visibilityUnlistedDesc,
      icon: Icons.lock_open_rounded,
    ),
    _VisibilityOption(
      value: 'private',
      label: l10n.visibilityFollowers,
      description: l10n.visibilityFollowersDesc,
      icon: Icons.group_rounded,
    ),
    _VisibilityOption(
      value: 'direct',
      label: l10n.visibilityDirect,
      description: l10n.visibilityDirectDesc,
      icon: Icons.alternate_email_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);
    final l10n = AppLocalizations.of(context);
    final options = _options(l10n);
    final current = options.firstWhere(
      (o) => o.value == value,
      orElse: () => options.first,
    );

    return PopupMenuButton<String>(
      key: const Key('compose_visibility_picker'),
      initialValue: current.value,
      onSelected: onSelected,
      position: PopupMenuPosition.under,
      offset: const Offset(0, 6),
      elevation: 8,
      color: palette.surfaceElevated,
      surfaceTintColor: Colors.transparent,
      constraints: const BoxConstraints(minWidth: 252, maxWidth: 296),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: palette.border),
      ),
      tooltip: current.label,
      itemBuilder: (context) => [
        for (final opt in options)
          PopupMenuItem<String>(
            key: Key('compose_visibility_option_${opt.value}'),
            value: opt.value,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: _VisibilityMenuTile(
              option: opt,
              selected: opt.value == current.value,
              palette: palette,
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: palette.surfaceElevated,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: palette.accent.withValues(alpha: 0.42)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(current.icon, size: 16, color: palette.accent),
            const SizedBox(width: 6),
            Text(
              current.label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: palette.textPrimary,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: palette.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

class _VisibilityMenuTile extends StatelessWidget {
  const _VisibilityMenuTile({
    required this.option,
    required this.selected,
    required this.palette,
  });

  final _VisibilityOption option;
  final bool selected;
  final MammothPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: selected
            ? palette.accent.withValues(alpha: 0.13)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: selected
                  ? palette.accent.withValues(alpha: 0.2)
                  : palette.surface,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: selected
                    ? palette.accent.withValues(alpha: 0.4)
                    : palette.border,
              ),
            ),
            child: Icon(
              option.icon,
              size: 17,
              color: selected ? palette.accent : palette.textSecondary,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  option.label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected ? palette.accent : palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  option.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.25,
                    color: palette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (selected) ...[
            const SizedBox(width: 6),
            Icon(Icons.check_rounded, size: 18, color: palette.accent),
          ],
        ],
      ),
    );
  }
}
