import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/e2ee_service.dart';
import '../core/exif_stripper.dart';
import '../core/html_text_parser.dart';
import '../core/link_sanitizer.dart';
import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../models/settings.dart';
import '../models/status.dart';
import '../services/clipboard_image_service.dart';
import '../services/e2ee_key_store.dart';
import '../services/lemmy_client.dart';
import '../services/mastodon_client.dart';
import '../state/app_state.dart';
import '../theme/mammoth_theme.dart';
import '../widgets/cached_network_image_provider.dart';
import '../widgets/mobile_gestures.dart';
import '../widgets/post_body.dart';

/// Represents an active `@mention` token at the cursor when at least 2
/// nickname characters have been typed after `@`.
class MentionQueryMatch {
  const MentionQueryMatch({
    required this.start,
    required this.end,
    required this.query,
  });

  /// Index of the `@` character in the text.
  final int start;

  /// End offset (typically the cursor position).
  final int end;

  /// Characters typed after `@` (guaranteed length >= 2).
  final String query;
}

/// Extracts an active `@mention` token at [cursorOffset] if and only if:
/// 1. The `@` is at the start of text or preceded by whitespace / `(` / `[`,
/// 2. At least 2 valid handle characters follow `@` up to [cursorOffset],
/// 3. There is no whitespace between `@` and [cursorOffset].
///
/// Returns `null` for `@` (0 chars) and `@m` (1 char); returns a match for
/// `@mu` (2+ chars).
MentionQueryMatch? extractMentionQueryAtCursor(String text, int cursorOffset) {
  if (cursorOffset < 3 || cursorOffset > text.length) return null;
  final before = text.substring(0, cursorOffset);
  final match = RegExp(
    r'(?:^|[\s(\[])@([A-Za-z0-9_.-]{2,}(?:@[A-Za-z0-9_.-]*)?)$',
  ).firstMatch(before);
  if (match == null) return null;
  final query = match.group(1)!;
  final atIndex = before.length - query.length - 1;
  return MentionQueryMatch(start: atIndex, end: cursorOffset, query: query);
}

class _PendingPhoto {
  _PendingPhoto({
    required this.filename,
    required this.originalBytes,
    required this.processedBytes,
  });

  final String filename;
  final Uint8List originalBytes;
  final Uint8List processedBytes;
  String description = '';

  int get bytesStripped => originalBytes.length - processedBytes.length;
}

/// Prefilled text and cursor position when replying to a post.
class ReplyPrefill {
  const ReplyPrefill({required this.text, required this.cursorOffset});

  final String text;
  final int cursorOffset;
}

String _canonicalHandleKey(String raw, String? defaultHost) {
  var s = raw.trim();
  while (s.startsWith('@')) {
    s = s.substring(1);
  }
  s = s.toLowerCase();
  if (s.isEmpty) return '';
  if (!s.contains('@') && defaultHost != null && defaultHost.isNotEmpty) {
    return '$s@${defaultHost.toLowerCase()}';
  }
  return s;
}

/// Builds the initial reply text and cursor offset:
///
/// ```
/// @reply_to_person
///
/// |   <-- cursor here
///
/// @also_in_conversation1 @also_in_conversation2
/// ```
///
/// Places the direct author on top, other conversation participants below with
/// blank lines around the cursor, and excludes [replyingAccount] and duplicates.
ReplyPrefill buildReplyPrefill({
  required Status replyTo,
  Account? replyingAccount,
  List<Status> conversationStatuses = const [],
}) {
  final defaultHost = replyingAccount?.host;
  final directHandle = replyTo.account.handle;
  final seen = <String>{};

  void markSeen(String raw) {
    final key = _canonicalHandleKey(raw, defaultHost);
    if (key.isNotEmpty) seen.add(key);
  }

  markSeen(replyTo.account.acct);
  if (replyingAccount != null) {
    markSeen(replyingAccount.acct);
    markSeen(replyingAccount.username);
  }

  final others = <String>[];
  void addParticipant(String raw) {
    var clean = raw.trim();
    while (clean.startsWith('@')) {
      clean = clean.substring(1);
    }
    if (clean.isEmpty) return;
    final key = _canonicalHandleKey(clean, defaultHost);
    if (key.isEmpty || !seen.add(key)) return;
    others.add('@$clean');
  }

  if (replyTo.mentions.isNotEmpty) {
    for (final mention in replyTo.mentions) {
      addParticipant(mention.acct);
    }
  } else {
    final plain = htmlToPlainText(replyTo.contentHtml);
    final mentionRegex = RegExp(
      r'(?:^|(?<=[\s(\[.,;:!?]))@([A-Za-z0-9_]+(?:@[A-Za-z0-9.-]+\.[A-Za-z]{2,})?)',
    );
    for (final match in mentionRegex.allMatches(plain)) {
      final acct = match.group(1);
      if (acct != null) addParticipant(acct);
    }
  }

  for (final status in conversationStatuses) {
    addParticipant(status.account.acct);
    for (final mention in status.mentions) {
      addParticipant(mention.acct);
    }
  }

  final prefix = '$directHandle\n\n';
  final cursorOffset = prefix.length;
  if (others.isEmpty) {
    return ReplyPrefill(text: prefix, cursorOffset: cursorOffset);
  }
  return ReplyPrefill(
    text: '$prefix\n\n${others.join(' ')}',
    cursorOffset: cursorOffset,
  );
}

/// Composer supporting Mastodon posts/replies (with photo upload & EXIF stripping)
/// and Amic public ActivityPub Notes, with live outgoing link sanitization.
class ComposeScreen extends StatefulWidget {
  const ComposeScreen({
    super.key,
    required this.appState,
    this.account,
    this.replyTo,
    this.conversationStatuses = const [],
    this.quoteStatus,
    this.editStatus,
    this.readClipboardImage,
    this.clientFactory,
    this.lemmyClientFactory,
    this.initialDirectRecipient,
    this.initialEncryptDirect = false,
  });

  final AppState appState;

  /// Account to publish from (defaults to `appState.activeAccount`).
  final Account? account;
  final Status? replyTo;

  /// Optional additional statuses in the same conversation (e.g. thread
  /// ancestors) so all conversation participants are included in reply prefill.
  final List<Status> conversationStatuses;

  /// When non-null, composes a quote post referencing this status.
  final Status? quoteStatus;

  /// When non-null, edits this existing Mastodon status (`PUT /api/v1/statuses/:id`)
  /// and pops with the updated [Status].
  final Status? editStatus;

  /// Optional override for reading an image from the clipboard (useful in tests).
  final Future<ClipboardImage?> Function()? readClipboardImage;

  /// Optional MastodonClient factory override (useful in tests).
  final MastodonClient Function(Account account)? clientFactory;

  /// Optional LemmyClient factory override (useful in tests).
  final LemmyClient Function(Account account)? lemmyClientFactory;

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
  final _lemmyTitleController = TextEditingController();
  final _lemmyUrlController = TextEditingController();
  Account? _selectedAccount;
  bool _userPickedAccount = false;
  List<LemmyCommunity> _lemmyCommunities = const [];
  int? _selectedLemmyCommunityId;
  bool _loadingLemmyCommunities = false;
  final List<_PendingPhoto> _photos = [];
  final List<MediaAttachment> _existingMedia = [];
  final Map<String, String> _existingMediaAlts = {};
  final Set<String> _editedExistingMediaAltIds = {};
  late String _visibility;
  bool _showCw = false;
  bool _encryptDirect = false;
  DateTime? _scheduledAt;
  bool _loadingSource = false;
  bool _userEditedText = false;
  bool _sending = false;
  String? _error;

  // `@mention` autocomplete state (activates strictly after 2+ chars after `@`).
  Timer? _mentionDebounce;
  int _mentionSearchGen = 0;
  MentionQueryMatch? _activeMention;
  bool _loadingMentions = false;
  List<StatusAccount> _mentionSuggestions = const [];

  // Server-reported character limit for the active Mastodon-family account.
  int? _maxCharacters;
  int _maxCharsGen = 0;

  bool get _isEditing => widget.editStatus != null;
  bool get _isQuoting => widget.quoteStatus != null;

  @override
  void initState() {
    super.initState();
    _selectedAccount = widget.account ?? widget.appState.activeAccount;
    final edit = widget.editStatus;
    if (edit != null) {
      _visibility = normalizePostVisibility(edit.visibility);
      _showCw = edit.spoilerText.trim().isNotEmpty;
      _spoilerController.text = edit.spoilerText;
      _existingMedia.addAll(edit.mediaAttachments);
      for (final m in edit.mediaAttachments) {
        _existingMediaAlts[m.id] = m.description?.trim() ?? '';
      }
      _textController = TextEditingController(
        text: htmlToPlainText(edit.contentHtml),
      );
      _loadEditSource(edit);
    } else {
      _encryptDirect = widget.initialEncryptDirect;
      _visibility = (widget.initialDirectRecipient != null || _encryptDirect)
          ? 'direct'
          : normalizePostVisibility(
              widget.appState.settings.lastPostVisibility,
            );
      if (widget.replyTo != null &&
          _effectiveAccount?.kind != ServerKind.lemmy) {
        final prefill = buildReplyPrefill(
          replyTo: widget.replyTo!,
          replyingAccount: _effectiveAccount,
          conversationStatuses: widget.conversationStatuses,
        );
        _textController = TextEditingController.fromValue(
          TextEditingValue(
            text: prefill.text,
            selection: TextSelection.collapsed(offset: prefill.cursorOffset),
          ),
        );
      } else {
        final initial = widget.initialDirectRecipient != null
            ? '${widget.initialDirectRecipient!.startsWith('@') ? widget.initialDirectRecipient! : '@${widget.initialDirectRecipient!}'} '
            : '';
        _textController = TextEditingController(text: initial);
      }
      if (_effectiveAccount?.kind == ServerKind.lemmy &&
          widget.replyTo == null) {
        _loadLemmyCommunities();
      }
    }
    _loadMaxCharacters(_effectiveAccount);
  }

  Future<void> _loadMaxCharacters(Account? account) async {
    final gen = ++_maxCharsGen;
    if (account == null || account.kind != ServerKind.mastodon) {
      if (_maxCharacters != null && mounted) {
        setState(() => _maxCharacters = null);
      } else {
        _maxCharacters = null;
      }
      return;
    }
    final cached = MastodonClient.cachedMaxStatusCharacters(
      account.instanceUrl,
    );
    final initial = cached ?? MastodonClient.defaultMaxStatusCharacters;
    if (_maxCharacters != initial) {
      if (mounted) {
        setState(() => _maxCharacters = initial);
      } else {
        _maxCharacters = initial;
      }
    }
    if (cached != null) return;

    final client = widget.clientFactory != null
        ? widget.clientFactory!(account)
        : widget.appState.createMastodonClientFor(account);
    try {
      final fetched = await client.fetchMaxStatusCharacters();
      if (!mounted || gen != _maxCharsGen) return;
      if (fetched != null && fetched != _maxCharacters) {
        setState(() => _maxCharacters = fetched);
      }
    } catch (_) {
      // Keep default limit if the server is unreachable.
    } finally {
      client.close();
    }
  }

  LemmyClient _createLemmyClient(Account account) {
    if (widget.lemmyClientFactory != null) {
      return widget.lemmyClientFactory!(account);
    }
    return widget.appState.createLemmyClientFor(account);
  }

  Future<void> _loadLemmyCommunities() async {
    final account = _effectiveAccount;
    if (account == null || account.kind != ServerKind.lemmy) return;
    setState(() => _loadingLemmyCommunities = true);
    final client = _createLemmyClient(account);
    try {
      final list = await client.fetchCommunities();
      if (mounted) {
        setState(() {
          _lemmyCommunities = list;
          if (list.isNotEmpty) {
            _selectedLemmyCommunityId ??= list.first.id;
          }
          _loadingLemmyCommunities = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingLemmyCommunities = false);
    } finally {
      client.close();
    }
  }

  Future<void> _loadEditSource(Status edit) async {
    final account = _effectiveAccount;
    if (account == null ||
        account.isReadOnly ||
        account.kind != ServerKind.mastodon) {
      return;
    }
    setState(() => _loadingSource = true);
    final client = widget.clientFactory != null
        ? widget.clientFactory!(account)
        : widget.appState.createMastodonClientFor(account);
    try {
      final source = await client.fetchStatusSource(edit.id);
      if (!mounted || _userEditedText) return;
      setState(() {
        if (source.text.isNotEmpty) {
          _textController.text = source.text;
          _textController.selection = TextSelection.collapsed(
            offset: source.text.length,
          );
        }
        _spoilerController.text = source.spoilerText;
        _showCw = source.spoilerText.trim().isNotEmpty;
      });
    } catch (_) {
      // Keep the HTML-to-plain-text fallback if the server omits /source.
    } finally {
      client.close();
      if (mounted) setState(() => _loadingSource = false);
    }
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
    _lemmyTitleController.dispose();
    _lemmyUrlController.dispose();
    _mentionDebounce?.cancel();
    super.dispose();
  }

  void _handleTextChanged() {
    _userEditedText = true;
    final account = _effectiveAccount;
    if (account == null || account.kind != ServerKind.mastodon) {
      if (_mentionSuggestions.isNotEmpty || _activeMention != null) {
        _mentionDebounce?.cancel();
        _activeMention = null;
        _mentionSuggestions = const [];
        _loadingMentions = false;
      }
      setState(() {});
      return;
    }

    final selection = _textController.selection;
    final cursor = selection.isValid && selection.isCollapsed
        ? selection.baseOffset
        : _textController.text.length;
    final match = extractMentionQueryAtCursor(_textController.text, cursor);

    if (match == null) {
      _mentionDebounce?.cancel();
      _mentionSearchGen++;
      setState(() {
        _activeMention = null;
        _mentionSuggestions = const [];
        _loadingMentions = false;
      });
      return;
    }

    final sameQuery = _activeMention?.query == match.query;
    setState(() => _activeMention = match);
    if (sameQuery && (_loadingMentions || _mentionSuggestions.isNotEmpty)) {
      return;
    }

    _mentionDebounce?.cancel();
    final gen = ++_mentionSearchGen;
    _mentionDebounce = Timer(const Duration(milliseconds: 180), () async {
      if (!mounted || gen != _mentionSearchGen) return;
      setState(() => _loadingMentions = true);
      final client = widget.clientFactory != null
          ? widget.clientFactory!(account)
          : widget.appState.createMastodonClientFor(account);
      try {
        final res = await client.search(
          match.query,
          type: 'accounts',
          resolve: false,
          limit: 8,
        );
        if (!mounted || gen != _mentionSearchGen) return;
        final lowerQ = match.query.toLowerCase();
        final sorted = List<StatusAccount>.from(res.accounts)
          ..sort((a, b) {
            final aStarts =
                a.username.toLowerCase().startsWith(lowerQ) ||
                a.acct.toLowerCase().startsWith(lowerQ);
            final bStarts =
                b.username.toLowerCase().startsWith(lowerQ) ||
                b.acct.toLowerCase().startsWith(lowerQ);
            if (aStarts != bStarts) return aStarts ? -1 : 1;
            return a.acct.toLowerCase().compareTo(b.acct.toLowerCase());
          });
        setState(() {
          _mentionSuggestions = sorted;
          _loadingMentions = false;
        });
      } catch (_) {
        if (mounted && gen == _mentionSearchGen) {
          setState(() {
            _mentionSuggestions = const [];
            _loadingMentions = false;
          });
        }
      } finally {
        client.close();
      }
    });
  }

  void _insertMentionSuggestion(StatusAccount acct) {
    final match = _activeMention;
    if (match == null) return;
    _mentionDebounce?.cancel();
    _mentionSearchGen++;

    final text = _textController.text;
    final start = match.start.clamp(0, text.length);
    final end = match.end.clamp(start, text.length);
    final inserted = '${acct.handle} ';
    var updated = text.replaceRange(start, end, inserted);
    var nextOffset = start + inserted.length;
    final maxChars = _maxCharacters;
    if (maxChars != null) {
      final cwLen = _showCw ? _spoilerController.text.characters.length : 0;
      final allowedBody = (maxChars - cwLen).clamp(0, maxChars);
      if (updated.characters.length > allowedBody) {
        updated = updated.characters.take(allowedBody).toString();
        nextOffset = nextOffset.clamp(0, updated.length);
      }
    }

    _textController.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: nextOffset),
    );
    setState(() {
      _activeMention = null;
      _mentionSuggestions = const [];
      _loadingMentions = false;
    });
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

  @override
  void didUpdateWidget(covariant ComposeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.account?.id != widget.account?.id ||
        oldWidget.replyTo?.id != widget.replyTo?.id) {
      _userPickedAccount = false;
      _selectedAccount = widget.account ?? widget.appState.activeAccount;
      _loadMaxCharacters(_effectiveAccount);
    }
  }

  Account? get _effectiveAccount => _userPickedAccount
      ? (_selectedAccount ?? widget.account ?? widget.appState.activeAccount)
      : (widget.account ?? widget.appState.activeAccount);

  List<Account> get _selectableAccounts {
    final writable = widget.appState.accounts
        .where((a) => !a.isReadOnly)
        .toList();
    final current = _effectiveAccount;
    if (current != null && !writable.any((a) => a.id == current.id)) {
      writable.insert(0, current);
    }
    return writable;
  }

  void _onSelectAccount(Account next) {
    if (_effectiveAccount?.id == next.id) return;
    _mentionDebounce?.cancel();
    _mentionSearchGen++;
    setState(() {
      _selectedAccount = next;
      _userPickedAccount = true;
      _activeMention = null;
      _mentionSuggestions = const [];
      _loadingMentions = false;
      _error = null;
      if (widget.replyTo != null &&
          !_userEditedText &&
          next.kind != ServerKind.lemmy) {
        final prefill = buildReplyPrefill(
          replyTo: widget.replyTo!,
          replyingAccount: next,
          conversationStatuses: widget.conversationStatuses,
        );
        _textController.value = TextEditingValue(
          text: prefill.text,
          selection: TextSelection.collapsed(offset: prefill.cursorOffset),
        );
      }
    });
    if (next.kind == ServerKind.lemmy && widget.replyTo == null) {
      _lemmyCommunities = const [];
      _selectedLemmyCommunityId = null;
      _loadLemmyCommunities();
    }
    _loadMaxCharacters(next);
  }

  Future<void> _editPhotoAltText(int index) async {
    if (index < 0 || index >= _photos.length) return;
    final photo = _photos[index];
    MammothHaptics.selection();
    final updated = await showMammothBottomSheet<String>(
      context: context,
      builder: (_) => _AltTextEditorSheet(
        initialText: photo.description,
        filename: photo.filename,
        previewBytes: photo.processedBytes,
      ),
    );
    if (updated != null && mounted && index < _photos.length) {
      setState(() {
        _photos[index].description = updated.trim();
      });
    }
  }

  Future<void> _editExistingMediaAltText(int index) async {
    if (index < 0 || index >= _existingMedia.length) return;
    final media = _existingMedia[index];
    final currentAlt =
        _existingMediaAlts[media.id] ?? media.description?.trim() ?? '';
    MammothHaptics.selection();
    final updated = await showMammothBottomSheet<String>(
      context: context,
      builder: (_) => _AltTextEditorSheet(
        initialText: currentAlt,
        filename: 'Attachment ${index + 1}',
        previewUrl: media.previewUrl.isNotEmpty ? media.previewUrl : media.url,
      ),
    );
    if (updated != null && mounted && index < _existingMedia.length) {
      setState(() {
        _existingMediaAlts[media.id] = updated.trim();
        _editedExistingMediaAltIds.add(media.id);
      });
    }
  }

  Future<void> _publish() async {
    final account = _effectiveAccount;
    final rawText = _textController.text.trim();
    final hasMedia = _photos.isNotEmpty || _existingMedia.isNotEmpty;
    final isLemmyNewPost =
        account?.kind == ServerKind.lemmy && widget.replyTo == null;
    if (!isLemmyNewPost && rawText.isEmpty && !hasMedia) return;

    if (account == null || account.isReadOnly) {
      setState(
        () => _error =
            'Sign in to a Mastodon, Lemmy, or Amic account to publish.',
      );
      return;
    }

    if (isLemmyNewPost) {
      if (_lemmyTitleController.text.trim().isEmpty) {
        setState(() => _error = 'Enter a post title for Lemmy.');
        return;
      }
      if (_selectedLemmyCommunityId == null) {
        setState(() => _error = 'Select a Lemmy community.');
        return;
      }
    }

    if (account.isPixelfed &&
        widget.replyTo == null &&
        !_isEditing &&
        !hasMedia) {
      setState(
        () => _error = 'Pixelfed posts require at least one photo attachment.',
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
      } else if (account.kind == ServerKind.lemmy) {
        final client = _createLemmyClient(account);
        try {
          if (widget.replyTo != null) {
            var postId = parseLemmyPostId(widget.replyTo!.id);
            if (postId == null) {
              for (final s in widget.conversationStatuses) {
                postId = parseLemmyPostId(s.id);
                if (postId != null) break;
              }
            }
            if (postId == null) {
              throw LemmyApiException(400, 'Could not determine Lemmy post ID');
            }
            final parentCommentId = parseLemmyCommentId(widget.replyTo!.id);
            await client.createComment(
              postId: postId,
              content: rawText,
              parentId: parentCommentId,
              sanitizeLinks: sanitize,
            );
          } else {
            await client.createPost(
              communityId: _selectedLemmyCommunityId!,
              name: _lemmyTitleController.text.trim(),
              body: rawText.isNotEmpty ? rawText : null,
              url: _lemmyUrlController.text.trim().isNotEmpty
                  ? _lemmyUrlController.text.trim()
                  : null,
              sanitizeLinks: sanitize,
            );
          }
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
            final cleanBody = rawText.replaceAll(mentionRegex, '').trim();
            final envelope = await E2eeService.encryptMessage(
              plaintext: cleanBody,
              sender: myIdentity,
              recipients: recipientKeys,
            );
            payloadText = '${mentions.join(' ')}\n$envelope';
          }

          final mediaIds = <String>[
            for (final existing in _existingMedia) existing.id,
          ];
          for (final photo in _photos) {
            final desc = photo.description.trim();
            final uploaded = await client.uploadMedia(
              bytes: photo.originalBytes,
              filename: photo.filename,
              description: desc.isNotEmpty ? desc : null,
              stripExif: widget.appState.settings.stripExif,
            );
            mediaIds.add(uploaded.id);
          }
          if (_isEditing) {
            final mediaAttributes = <Map<String, String>>[
              for (final existing in _existingMedia)
                if (_editedExistingMediaAltIds.contains(existing.id))
                  {
                    'id': existing.id,
                    'description': _existingMediaAlts[existing.id] ?? '',
                  },
            ];
            final updated = await client.editStatus(
              statusId: widget.editStatus!.id,
              text: payloadText,
              sanitizeLinks: sanitize,
              spoilerText: _showCw ? _spoilerController.text : '',
              mediaIds: mediaIds,
              mediaAttributes: mediaAttributes,
            );
            if (mounted) Navigator.of(context).pop(updated);
            return;
          }
          await widget.appState.setLastPostVisibility(_visibility);
          final switchedAccount =
              widget.account != null && account.id != widget.account!.id;
          // When the user switched the posting account, the reply/quote target
          // status ID belongs to the *original* account's server. Resolve it
          // by URI on the new server; if that fails we still send, but the
          // user is told, because the server may reject an unknown ID.
          final unresolvedTargets = <String>[];
          var effectiveReplyToId = widget.replyTo?.id;
          if (switchedAccount && widget.replyTo != null) {
            final replyUri = widget.replyTo!.uri.isNotEmpty
                ? widget.replyTo!.uri
                : widget.replyTo!.url;
            if (replyUri.isNotEmpty) {
              try {
                final resolved = await client.resolveStatusUrl(replyUri);
                if (resolved != null) {
                  effectiveReplyToId = resolved.id;
                } else {
                  unresolvedTargets.add('reply target');
                }
              } catch (_) {
                unresolvedTargets.add('reply target');
              }
            }
          }
          final quoted = widget.quoteStatus;
          var effectiveQuoteId = quoted?.id;
          if (switchedAccount && quoted != null) {
            final quoteUri = quoted.uri.isNotEmpty ? quoted.uri : quoted.url;
            if (quoteUri.isNotEmpty) {
              try {
                final resolved = await client.resolveStatusUrl(quoteUri);
                if (resolved != null) {
                  effectiveQuoteId = resolved.id;
                } else {
                  unresolvedTargets.add('quoted post');
                }
              } catch (_) {
                unresolvedTargets.add('quoted post');
              }
            }
          }
          if (quoted != null &&
              !quoted.supportsNativeQuote &&
              quoted.url.isNotEmpty &&
              !payloadText.contains(quoted.url)) {
            payloadText = '$payloadText\n\n${quoted.url}';
          }
          await client.postStatus(
            text: payloadText,
            sanitizeLinks: sanitize && !_encryptDirect,
            inReplyToId: effectiveReplyToId,
            quotedStatusId: effectiveQuoteId,
            spoilerText: _showCw ? _spoilerController.text : null,
            visibility: _visibility,
            mediaIds: mediaIds,
            scheduledAt: _scheduledAt,
          );
          if (unresolvedTargets.isNotEmpty && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Sent, but the ${unresolvedTargets.join(' and ')} could not '
                  'be resolved on ${account.host}.',
                ),
              ),
            );
          }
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
    final isLemmy = account?.kind == ServerKind.lemmy;
    final isSimpleToolbar = isAmic || isLemmy;
    final sanitize = widget.appState.settings.sanitizeLinks;
    final raw = _textController.text;
    final sanitized = sanitize ? LinkSanitizer.sanitizeText(raw) : raw;
    final linksWillBeCleaned = sanitize && sanitized != raw;

    final maxChars = _maxCharacters;
    final bodyChars = raw.characters.length;
    final cwChars = (_showCw && !isSimpleToolbar)
        ? _spoilerController.text.characters.length
        : 0;
    final totalChars = bodyChars + cwChars;
    final allowedBodyChars = maxChars != null
        ? (maxChars - cwChars).clamp(0, maxChars)
        : null;
    final allowedCwChars = maxChars != null
        ? (maxChars - bodyChars).clamp(0, maxChars)
        : null;
    final overLimit = maxChars != null && totalChars > maxChars;

    // Disable Publish when there is nothing to send, instead of silently
    // doing nothing on tap. A Lemmy top-level post can be title-only.
    final hasContent =
        raw.trim().isNotEmpty ||
        _photos.isNotEmpty ||
        _existingMedia.isNotEmpty ||
        (isLemmy &&
            widget.replyTo == null &&
            _lemmyTitleController.text.trim().isNotEmpty);
    final canPublish = !_sending && hasContent && !overLimit;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing
              ? AppLocalizations.of(context).editPost
              : (_isQuoting
                    ? AppLocalizations.of(context).quotePost
                    : (widget.replyTo != null
                          ? 'Reply to ${widget.replyTo!.account.effectiveName}'
                          : (isAmic ? 'New Amic Note' : 'New Post'))),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              key: const Key('compose_submit_button'),
              onPressed: canPublish ? _publish : null,
              child: _sending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      _isEditing
                          ? AppLocalizations.of(context).save
                          : (_scheduledAt != null ? 'Schedule' : 'Publish'),
                    ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (_loadingSource) ...[
            const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: 10),
          ],
          if (account != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _isEditing
                  ? Row(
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
                          'Editing as ${account.fullHandle}',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: MammothPalette.of(context).textSecondary,
                          ),
                        ),
                      ],
                    )
                  : InkWell(
                      key: const Key('compose_account_dropdown'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: _selectableAccounts.length < 2
                          ? null
                          : () {
                              MammothHaptics.selection();
                              final l10n = AppLocalizations.of(context);
                              final palette = MammothPalette.of(context);
                              showMammothBottomSheet<Account>(
                                context: context,
                                builder: (sheetCtx) => SafeArea(
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: 12),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                            16,
                                            0,
                                            16,
                                            8,
                                          ),
                                          child: Text(
                                            l10n.chooseAccount,
                                            style: const TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        for (final acct in _selectableAccounts)
                                          ListTile(
                                            key: Key(
                                              'compose_account_option_${acct.id}',
                                            ),
                                            leading: Container(
                                              width: 10,
                                              height: 10,
                                              decoration: BoxDecoration(
                                                color: Color(
                                                  acct.ribbonColorValue,
                                                ),
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                            title: Text(
                                              acct.fullHandle,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight:
                                                    acct.id == account.id
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                              ),
                                            ),
                                            trailing: acct.id == account.id
                                                ? Icon(
                                                    Icons.check_rounded,
                                                    size: 18,
                                                    color: palette.accent,
                                                  )
                                                : null,
                                            onTap: () =>
                                                Navigator.of(sheetCtx)
                                                    .pop(acct),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ).then((picked) {
                                if (picked != null && mounted) {
                                  MammothHaptics.selection();
                                  _onSelectAccount(picked);
                                }
                              });
                            },
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: _isQuoting
                              ? 'Quoting as'
                              : (widget.replyTo != null
                                    ? 'Replying as'
                                    : 'Posting as'),
                          isDense: true,
                          suffixIcon: _selectableAccounts.length > 1
                              ? const Icon(Icons.keyboard_arrow_down_rounded)
                              : null,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              margin: const EdgeInsets.only(right: 8),
                              decoration: BoxDecoration(
                                color: Color(account.ribbonColorValue),
                                shape: BoxShape.circle,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                account.fullHandle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
          if (_error != null) ...[
            Text(_error!, style: const TextStyle(color: Colors.redAccent)),
            const SizedBox(height: 10),
          ],
          if (isLemmy && widget.replyTo == null) ...[
            if (_loadingLemmyCommunities)
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            if (_lemmyCommunities.isNotEmpty) ...[
              DropdownButtonFormField<int>(
                key: const Key('compose_lemmy_community'),
                initialValue: _selectedLemmyCommunityId,
                decoration: const InputDecoration(
                  labelText: 'Community',
                  isDense: true,
                ),
                items: [
                  for (final c in _lemmyCommunities)
                    DropdownMenuItem(value: c.id, child: Text(c.fullHandle)),
                ],
                onChanged: (v) => setState(() => _selectedLemmyCommunityId = v),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              key: const Key('compose_lemmy_title'),
              controller: _lemmyTitleController,
              decoration: const InputDecoration(labelText: 'Post title'),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('compose_lemmy_url'),
              controller: _lemmyUrlController,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Link URL (optional)',
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (_showCw && !isSimpleToolbar) ...[
            TextField(
              key: const Key('compose_cw_field'),
              controller: _spoilerController,
              inputFormatters: [
                if (allowedCwChars != null)
                  LengthLimitingTextInputFormatter(
                    allowedCwChars,
                    maxLengthEnforcement: MaxLengthEnforcement.enforced,
                  ),
              ],
              onChanged: (_) => setState(() => _userEditedText = true),
              decoration: const InputDecoration(labelText: 'Content warning'),
            ),
            const SizedBox(height: 10),
          ],
          TextField(
            key: const Key('compose_text_field'),
            controller: _textController,
            autofocus: widget.replyTo != null || _isQuoting,
            maxLines: 8,
            minLines: 5,
            inputFormatters: [
              if (allowedBodyChars != null)
                LengthLimitingTextInputFormatter(
                  allowedBodyChars,
                  maxLengthEnforcement: MaxLengthEnforcement.enforced,
                ),
            ],
            onChanged: (_) => _handleTextChanged(),
            decoration: const InputDecoration(hintText: 'Write your post…'),
          ),
          if (maxChars != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  '$totalChars/$maxChars',
                  key: const Key('compose_char_counter'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: totalChars >= maxChars
                        ? FontWeight.w700
                        : FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: totalChars >= maxChars
                        ? Colors.redAccent
                        : (maxChars - totalChars <= 20
                              ? MammothColors.star
                              : MammothPalette.of(context).textSecondary),
                  ),
                ),
              ),
            ),
          if (_activeMention != null &&
              (_loadingMentions || _mentionSuggestions.isNotEmpty))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Material(
                key: const Key('compose_mention_suggestions'),
                color: MammothPalette.of(context).surfaceElevated,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(color: MammothPalette.of(context).border),
                ),
                child: _loadingMentions && _mentionSuggestions.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(10),
                        child: LinearProgressIndicator(minHeight: 2),
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final acct in _mentionSuggestions)
                            ListTile(
                              key: Key('mention_suggestion_${acct.id}'),
                              dense: true,
                              leading: AccountAvatar(
                                name: acct.effectiveName,
                                imageUrl: acct.avatarUrl,
                                radius: 15,
                              ),
                              title: Text(
                                acct.effectiveName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                acct.handle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: MammothPalette.of(context)
                                      .textSecondary,
                                ),
                              ),
                              onTap: () => _insertMentionSuggestion(acct),
                            ),
                        ],
                      ),
              ),
            ),
          if (widget.quoteStatus != null) ...[
            const SizedBox(height: 10),
            _QuotedStatusPreview(status: widget.quoteStatus!),
          ],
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
          if (_existingMedia.isNotEmpty || _photos.isNotEmpty) ...[
            const SizedBox(height: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < _existingMedia.length; i++)
                  _ComposeMediaTile(
                    key: Key('compose_existing_media_$i'),
                    altButtonKey: Key('compose_existing_media_alt_$i'),
                    removeButtonKey: Key('compose_existing_media_remove_$i'),
                    title:
                        (_existingMediaAlts[_existingMedia[i].id] ??
                                _existingMedia[i].description?.trim() ??
                                '')
                            .isNotEmpty
                        ? (_existingMediaAlts[_existingMedia[i].id] ??
                              _existingMedia[i].description!.trim())
                        : 'Attachment ${i + 1}',
                    altText:
                        _existingMediaAlts[_existingMedia[i].id] ??
                        _existingMedia[i].description?.trim() ??
                        '',
                    previewUrl: _existingMedia[i].previewUrl.isNotEmpty
                        ? _existingMedia[i].previewUrl
                        : _existingMedia[i].url,
                    onEditAlt: () => _editExistingMediaAltText(i),
                    onRemove: () => setState(() {
                      final removed = _existingMedia.removeAt(i);
                      _existingMediaAlts.remove(removed.id);
                      _editedExistingMediaAltIds.remove(removed.id);
                    }),
                  ),
                for (var i = 0; i < _photos.length; i++)
                  _ComposeMediaTile(
                    key: Key('compose_photo_$i'),
                    altButtonKey: Key('compose_photo_alt_$i'),
                    removeButtonKey: Key('compose_photo_remove_$i'),
                    title: widget.appState.settings.stripExif
                        ? '${_photos[i].filename} (${_photos[i].bytesStripped > 0 ? "-${_photos[i].bytesStripped}B EXIF" : "EXIF clean"})'
                        : _photos[i].filename,
                    altText: _photos[i].description,
                    previewBytes: _photos[i].processedBytes,
                    onEditAlt: () => _editPhotoAltText(i),
                    onRemove: () => setState(() => _photos.removeAt(i)),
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
          if (!isSimpleToolbar)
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
                if (!_isEditing)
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
                if (!_isEditing && _visibility == 'direct')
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
                if (!_isEditing)
                  _VisibilityPicker(
                    value: _visibility,
                    onSelected: _selectVisibility,
                  ),
              ],
            ),
          if (account != null &&
              account.isPixelfed &&
              widget.replyTo == null &&
              !_isEditing &&
              _photos.isEmpty &&
              _existingMedia.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                key: const Key('compose_pixelfed_photo_hint'),
                children: [
                  Icon(
                    Icons.photo_camera_outlined,
                    size: 15,
                    color: MammothPalette.of(context).textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Pixelfed posts require at least one photo attachment.',
                      style: TextStyle(
                        fontSize: 12,
                        color: MammothPalette.of(context).textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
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

class _QuotedStatusPreview extends StatelessWidget {
  const _QuotedStatusPreview({required this.status});

  final Status status;

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);
    final snippet = htmlToPlainText(status.contentHtml).trim();
    return Container(
      key: Key('compose_quote_preview_${status.id}'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: palette.surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.format_quote_rounded,
                size: 16,
                color: palette.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${status.account.effectiveName} ${status.account.handle}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: palette.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          if (snippet.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              snippet,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                color: palette.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ComposeMediaTile extends StatelessWidget {
  const _ComposeMediaTile({
    super.key,
    required this.altButtonKey,
    required this.removeButtonKey,
    required this.title,
    required this.altText,
    required this.onEditAlt,
    required this.onRemove,
    this.previewBytes,
    this.previewUrl = '',
  });

  final Key altButtonKey;
  final Key removeButtonKey;
  final String title;
  final String altText;
  final VoidCallback onEditAlt;
  final VoidCallback onRemove;
  final Uint8List? previewBytes;
  final String previewUrl;

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);
    final l10n = AppLocalizations.of(context);
    final hasAlt = altText.trim().isNotEmpty;

    Widget thumb;
    if (previewBytes != null && previewBytes!.isNotEmpty) {
      thumb = Image.memory(
        previewBytes!,
        width: 44,
        height: 44,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) =>
            Icon(Icons.image_outlined, size: 22, color: palette.textSecondary),
      );
    } else if (previewUrl.trim().isNotEmpty) {
      final ImageProvider provider = ResizeImage.resizeIfNeeded(
        128,
        null,
        kIsWeb
            ? NetworkImage(previewUrl)
            : CachedNetworkImageProvider(previewUrl),
      );
      thumb = Image(
        image: provider,
        width: 44,
        height: 44,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) =>
            Icon(Icons.image_outlined, size: 22, color: palette.textSecondary),
      );
    } else {
      thumb = Icon(
        Icons.image_outlined,
        size: 22,
        color: palette.textSecondary,
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: palette.surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onEditAlt,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  width: 44,
                  height: 44,
                  color: palette.surface,
                  alignment: Alignment.center,
                  child: thumb,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: palette.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasAlt ? 'ALT: ${altText.trim()}' : l10n.addAltText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: hasAlt ? palette.accent : palette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Tooltip(
                message: hasAlt ? l10n.editAltText : l10n.addAltText,
                child: OutlinedButton(
                  key: altButtonKey,
                  onPressed: onEditAlt,
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    minimumSize: const Size(0, 30),
                    side: BorderSide(
                      color: hasAlt ? palette.accent : palette.border,
                    ),
                    foregroundColor: hasAlt
                        ? palette.accent
                        : palette.textPrimary,
                  ),
                  child: Text(
                    hasAlt ? 'ALT ✓' : '+ ALT',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              IconButton(
                key: removeButtonKey,
                icon: const Icon(Icons.close_rounded, size: 18),
                visualDensity: VisualDensity.compact,
                tooltip: l10n.close,
                onPressed: onRemove,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AltTextEditorSheet extends StatefulWidget {
  const _AltTextEditorSheet({
    required this.initialText,
    required this.filename,
    this.previewBytes,
    this.previewUrl = '',
  });

  final String initialText;
  final String filename;
  final Uint8List? previewBytes;
  final String previewUrl;

  @override
  State<_AltTextEditorSheet> createState() => _AltTextEditorSheetState();
}

class _AltTextEditorSheetState extends State<_AltTextEditorSheet> {
  static const int _maxAltLength = 1500;
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 0, 18, 16 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (widget.previewBytes != null &&
                      widget.previewBytes!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(
                          widget.previewBytes!,
                          width: 48,
                          height: 48,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                    )
                  else if (widget.previewUrl.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image(
                          image: ResizeImage.resizeIfNeeded(
                            128,
                            null,
                            kIsWeb
                                ? NetworkImage(widget.previewUrl)
                                : CachedNetworkImageProvider(widget.previewUrl),
                          ),
                          width: 48,
                          height: 48,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.imageDescriptionAlt,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          widget.filename,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('compose_alt_text_input'),
                controller: _controller,
                autofocus: true,
                minLines: 3,
                maxLines: 6,
                maxLength: _maxAltLength,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: l10n.altTextHint,
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  if (_controller.text.isNotEmpty)
                    TextButton(
                      key: const Key('compose_alt_text_clear'),
                      onPressed: () {
                        setState(() => _controller.clear());
                      },
                      child: Text(l10n.clear),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(l10n.cancel),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const Key('compose_alt_text_save'),
                    onPressed: () =>
                        Navigator.of(context).pop(_controller.text),
                    child: Text(l10n.save),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
