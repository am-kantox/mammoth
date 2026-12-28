import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/exif_stripper.dart';
import '../core/link_sanitizer.dart';
import '../models/account.dart';
import '../models/status.dart';
import '../services/clipboard_image_service.dart';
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
  });

  final AppState appState;

  /// Account to publish from (defaults to `appState.activeAccount`).
  final Account? account;
  final Status? replyTo;

  /// Optional override for reading an image from the clipboard (useful in tests).
  final Future<ClipboardImage?> Function()? readClipboardImage;

  @override
  State<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends State<ComposeScreen> {
  late final TextEditingController _textController;
  final _spoilerController = TextEditingController();
  final List<_PendingPhoto> _photos = [];
  String _visibility = 'public';
  bool _showCw = false;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initial = widget.replyTo != null
        ? '${widget.replyTo!.account.handle} '
        : '';
    _textController = TextEditingController(text: initial);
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
        final client = widget.appState.createMastodonClientFor(account);
        try {
          final mediaIds = <String>[];
          for (final photo in _photos) {
            final uploaded = await client.uploadMedia(
              bytes: photo.originalBytes,
              filename: photo.filename,
              stripExif: widget.appState.settings.stripExif,
            );
            mediaIds.add(uploaded.id);
          }
          await client.postStatus(
            text: rawText,
            sanitizeLinks: sanitize,
            inReplyToId: widget.replyTo?.id,
            spoilerText: _showCw ? _spoilerController.text : null,
            visibility: _visibility,
            mediaIds: mediaIds,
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
                  : const Text('Publish'),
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
                const Spacer(),
                DropdownButton<String>(
                  value: _visibility,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: 'public', child: Text('Public')),
                    DropdownMenuItem(
                      value: 'unlisted',
                      child: Text('Unlisted'),
                    ),
                    DropdownMenuItem(
                      value: 'private',
                      child: Text('Followers'),
                    ),
                    DropdownMenuItem(value: 'direct', child: Text('Direct')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _visibility = v);
                  },
                ),
              ],
            ),
        ],
      ),
    );
  }
}
