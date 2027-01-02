import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/e2ee_service.dart';
import '../core/html_text_parser.dart';
import '../core/link_sanitizer.dart';
import '../core/media_type_resolver.dart';
import '../l10n/app_localizations.dart';
import '../models/settings.dart';
import '../models/status.dart';
import '../services/e2ee_key_store.dart';
import '../services/translation_service.dart';
import '../theme/mammoth_theme.dart';
import 'cached_network_image_provider.dart';
import 'handle_name_text.dart';
import 'image_viewer_dialog.dart';
import 'mobile_gestures.dart';
import 'translation_panel.dart';

/// Propagates live post/handle display preferences (long-post collapse
/// thresholds and handle emoji mode) to every descendant widget.
class PostDisplaySettingsScope extends InheritedWidget {
  const PostDisplaySettingsScope({
    super.key,
    required this.longPostCharThreshold,
    required this.longPostPreviewParagraphs,
    this.handleEmojiMode = HandleEmojiMode.all,
    required super.child,
  });

  final int longPostCharThreshold;
  final int longPostPreviewParagraphs;
  final HandleEmojiMode handleEmojiMode;

  static PostDisplaySettingsScope? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<PostDisplaySettingsScope>();
  }

  @override
  bool updateShouldNotify(covariant PostDisplaySettingsScope oldWidget) {
    return oldWidget.longPostCharThreshold != longPostCharThreshold ||
        oldWidget.longPostPreviewParagraphs != longPostPreviewParagraphs ||
        oldWidget.handleEmojiMode != handleEmojiMode;
  }
}

/// Renders ActivityPub HTML body text, optional CW/spoiler toggle, E2EE
/// decryption (FEP-e2ee-dm), media attachments, and link preview cards.
class PostBody extends StatefulWidget {
  const PostBody({
    super.key,
    required this.status,
    required this.sanitizeLinks,
    this.onOpenUrl,
    this.fontSize = 14.5,
    this.translationService,
    this.onPickTranslationLanguage,
    this.e2eeKeyStore,
    this.viewerAccountId,
    this.collapseLongPost = true,
    this.longPostCharThreshold,
    this.longPostPreviewParagraphs,
  });

  final Status status;
  final bool sanitizeLinks;
  final void Function(String url)? onOpenUrl;
  final double fontSize;
  final TranslationService? translationService;
  final VoidCallback? onPickTranslationLanguage;
  final E2eeKeyStore? e2eeKeyStore;
  final String? viewerAccountId;

  /// When true, posts exceeding the configured character threshold are
  /// initially collapsed to their first paragraphs with an inline
  /// "▸ read more" toggle.
  final bool collapseLongPost;

  /// Optional override for the symbol threshold (defaults to
  /// [PostDisplaySettingsScope] or [kLongPostCharThreshold]).
  final int? longPostCharThreshold;

  /// Optional override for the preview paragraph count (defaults to
  /// [PostDisplaySettingsScope] or [kLongPostPreviewParagraphs]).
  final int? longPostPreviewParagraphs;

  @override
  State<PostBody> createState() => _PostBodyState();
}

class _PostBodyState extends State<PostBody> {
  bool _spoilerRevealed = false;
  bool _filterRevealed = false;
  bool _longPostExpanded = false;
  E2eeDecryptedMessage? _decrypted;
  bool _decryptAttempted = false;

  @override
  void initState() {
    super.initState();
    _maybeDecrypt();
  }

  @override
  void didUpdateWidget(covariant PostBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.status.id != widget.status.id) {
      _longPostExpanded = false;
    }
    if (oldWidget.status.id != widget.status.id ||
        oldWidget.status.contentHtml != widget.status.contentHtml ||
        oldWidget.e2eeKeyStore != widget.e2eeKeyStore) {
      _decrypted = null;
      _decryptAttempted = false;
      _maybeDecrypt();
    }
  }

  Future<void> _maybeDecrypt() async {
    if (!widget.status.contentHtml.contains(kE2eeEnvelopePrefix)) return;
    final plain = htmlToPlainText(widget.status.contentHtml);
    if (!E2eeService.containsEnvelope(plain)) return;
    final store = widget.e2eeKeyStore;
    if (store == null) {
      if (mounted) setState(() => _decryptAttempted = true);
      return;
    }
    final result = await store.tryDecrypt(
      plain,
      preferredAccountId: widget.viewerAccountId,
      senderHandle: widget.status.account.acct,
    );
    if (mounted) {
      setState(() {
        _decrypted = result;
        _decryptAttempted = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    final filterWarning = widget.status.filterWarningTitle;
    if (filterWarning != null && !_filterRevealed) {
      return Container(
        key: Key('post_filter_warning_${widget.status.id}'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: palette.surfaceElevated,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: palette.border),
        ),
        child: Row(
          children: [
            Icon(
              Icons.filter_alt_outlined,
              size: 16,
              color: palette.textSecondary,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Filtered: $filterWarning',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.textSecondary,
                ),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _filterRevealed = true),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text(l10n.showSpoiler),
            ),
          ],
        ),
      );
    }

    final hasSpoiler = widget.status.spoilerText.trim().isNotEmpty;

    final scope = PostDisplaySettingsScope.maybeOf(context);
    final effectiveCharThreshold =
        widget.longPostCharThreshold ??
        scope?.longPostCharThreshold ??
        kLongPostCharThreshold;
    final effectivePreviewParagraphs =
        widget.longPostPreviewParagraphs ??
        scope?.longPostPreviewParagraphs ??
        kLongPostPreviewParagraphs;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasSpoiler) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: palette.surfaceElevated,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: palette.border),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 16,
                  color: palette.star,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    widget.status.spoilerText,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: palette.textPrimary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      setState(() => _spoilerRevealed = !_spoilerRevealed),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: Text(
                    _spoilerRevealed ? l10n.hideSpoiler : l10n.showSpoiler,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
        ],
        if (!hasSpoiler || _spoilerRevealed) ...[
          if (widget.status.contentHtml.contains(kE2eeEnvelopePrefix) &&
              E2eeService.containsEnvelope(
                htmlToPlainText(widget.status.contentHtml),
              ))
            _buildE2eeBody(
              palette,
              l10n,
              charThreshold: effectiveCharThreshold,
              previewParagraphs: effectivePreviewParagraphs,
            )
          else
            _buildRichHtml(
              palette,
              l10n,
              charThreshold: effectiveCharThreshold,
              previewParagraphs: effectivePreviewParagraphs,
            ),
          if (widget.translationService != null)
            ListenableBuilder(
              listenable: widget.translationService!,
              builder: (context, _) {
                final trState = widget.translationService!.stateFor(
                  widget.status.id,
                );
                if (trState == null || !trState.hasOutput) {
                  return const SizedBox.shrink();
                }
                return PostTranslationPanel(
                  state: trState,
                  sanitizeLinks: widget.sanitizeLinks,
                  fontSize: widget.fontSize,
                  onOpenUrl: widget.onOpenUrl,
                  onChangeLanguage: widget.onPickTranslationLanguage ?? () {},
                  onDismiss: () => widget.translationService!.clearTranslation(
                    widget.status.id,
                  ),
                );
              },
            ),
          if (widget.status.mediaAttachments.isNotEmpty) ...[
            const SizedBox(height: 8),
            _MediaGrid(attachments: widget.status.mediaAttachments),
          ],
          if (widget.status.card != null) ...[
            const SizedBox(height: 10),
            _PreviewCardView(
              card: widget.status.card!,
              sanitizeLinks: widget.sanitizeLinks,
              onOpenUrl: widget.onOpenUrl,
            ),
          ],
          if (widget.status.quotedStatus != null) ...[
            const SizedBox(height: 10),
            _QuotedStatusCard(quoted: widget.status.quotedStatus!),
          ],
        ],
      ],
    );
  }

  Widget _buildE2eeBody(
    MammothPalette palette,
    AppLocalizations l10n, {
    required int charThreshold,
    required int previewParagraphs,
  }) {
    final decrypted = _decrypted;
    if (decrypted == null) {
      return Container(
        key: Key('post_e2ee_locked_${widget.status.id}'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: palette.surfaceElevated,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: palette.border),
        ),
        child: Row(
          children: [
            Icon(
              Icons.lock_outline_rounded,
              size: 16,
              color: palette.textSecondary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _decryptAttempted
                    ? 'End-to-end encrypted message (key unavailable on this device).'
                    : 'Decrypting message…',
                style: TextStyle(fontSize: 13, color: palette.textSecondary),
              ),
            ),
          ],
        ),
      );
    }

    final sigColor = decrypted.signatureVerified == false
        ? Colors.redAccent
        : palette.accent;
    final sigLabel = decrypted.signatureVerified == true
        ? 'E2EE · Verified'
        : (decrypted.signatureVerified == false
              ? 'E2EE · Invalid signature'
              : 'E2EE Encrypted');

    return Column(
      key: Key('post_e2ee_decrypted_${widget.status.id}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: sigColor.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: sigColor.withValues(alpha: 0.4)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_rounded, size: 13, color: sigColor),
              const SizedBox(width: 4),
              Text(
                sigLabel,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: sigColor,
                ),
              ),
            ],
          ),
        ),
        if (decrypted.plaintext.isNotEmpty) ...[
          Builder(
            builder: (context) {
              final truncated = (widget.collapseLongPost && !_longPostExpanded)
                  ? truncatePlainTextForPreview(
                      text: decrypted.plaintext,
                      charThreshold: charThreshold,
                      maxParagraphs: previewParagraphs,
                    )
                  : (text: decrypted.plaintext, isTruncated: false);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(
                    truncated.text,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: widget.fontSize,
                      height: 1.38,
                    ),
                  ),
                  if (truncated.isTruncated)
                    _buildReadMoreToggle(palette, l10n),
                ],
              );
            },
          ),
        ],
        if (decrypted.inlineMedia.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final media in decrypted.inlineMedia)
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image.memory(
                        media.bytes,
                        fit: BoxFit.cover,
                        width: 240,
                        errorBuilder: (_, _, _) => Container(
                          padding: const EdgeInsets.all(10),
                          color: palette.surfaceElevated,
                          child: Text(
                            'Encrypted attachment (${media.mimeType}, ${media.bytes.length} B)',
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      if (media.alt.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            media.alt,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: palette.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildRichHtml(
    MammothPalette palette,
    AppLocalizations l10n, {
    required int charThreshold,
    required int previewParagraphs,
  }) {
    final baseStyle = TextStyle(
      color: palette.textPrimary,
      fontSize: widget.fontSize,
      height: 1.38,
    );
    final linkStyle = baseStyle.copyWith(
      color: palette.accent,
      decoration: TextDecoration.underline,
      decorationColor: palette.accent.withValues(alpha: 0.5),
    );

    final fullSpans = parseActivityPubHtml(
      html: widget.status.contentHtml,
      baseStyle: baseStyle,
      linkStyle: linkStyle,
      sanitizeLinks: widget.sanitizeLinks,
      onLinkTap: widget.onOpenUrl,
    );

    if (!widget.collapseLongPost || _longPostExpanded) {
      return Text.rich(TextSpan(children: fullSpans));
    }

    final preview = truncateSpansForPreview(
      spans: fullSpans,
      baseStyle: baseStyle,
      charThreshold: charThreshold,
      maxParagraphs: previewParagraphs,
    );

    if (!preview.isTruncated) {
      return Text.rich(TextSpan(children: fullSpans));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(TextSpan(children: preview.spans)),
        _buildReadMoreToggle(palette, l10n),
      ],
    );
  }

  Widget _buildReadMoreToggle(MammothPalette palette, AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Semantics(
        button: true,
        label: l10n.readMore,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: InkWell(
            key: Key('post_read_more_${widget.status.id}'),
            borderRadius: BorderRadius.circular(4),
            onTap: () => setState(() => _longPostExpanded = true),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
              child: Text(
                '▸ ${l10n.readMore}',
                style: TextStyle(
                  color: palette.accent,
                  fontSize: widget.fontSize - 0.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Network image with an explicit "⌛ Loading…" placeholder while downloading
/// or decoding, and a clear fallback if loading fails.
class NetworkImageWithPlaceholder extends StatelessWidget {
  const NetworkImageWithPlaceholder({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.hideOnError = false,
    this.aspectRatio,
    this.height,
    this.loadingText,
    this.errorText,
    this.onError,
  });

  final String url;
  final BoxFit fit;
  final bool hideOnError;
  final double? aspectRatio;
  final double? height;
  final String? loadingText;
  final String? errorText;
  final VoidCallback? onError;

  Widget _wrapNominalSize(Widget child) {
    if (aspectRatio != null) {
      return AspectRatio(aspectRatio: aspectRatio!, child: child);
    }
    if (height != null) {
      return SizedBox(height: height, width: double.infinity, child: child);
    }
    return child;
  }

  Widget _buildLoadingPlaceholder(BuildContext context, {double? progress}) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    final baseLoading = loadingText ?? l10n.imageLoading;
    final label = progress != null
        ? '$baseLoading ${(progress * 100).round()}%'
        : baseLoading;
    return _wrapNominalSize(
      Container(
        color: palette.surfaceElevated,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: palette.textSecondary,
              ),
            ),
            if (progress != null) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: 96,
                child: LinearProgressIndicator(
                  value: progress.clamp(0.0, 1.0),
                  minHeight: 3,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildErrorPlaceholder(BuildContext context) {
    if (hideOnError) return const SizedBox.shrink();
    final palette = MammothPalette.of(context);
    return Container(
      width: double.infinity,
      color: palette.surfaceElevated,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.broken_image_outlined,
            color: palette.textSecondary,
            size: 16,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              errorText ?? AppLocalizations.of(context).imageUnavailable,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: palette.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (url.trim().isEmpty) {
      return _buildLoadingPlaceholder(context);
    }
    final ImageProvider provider = kIsWeb
        ? NetworkImage(url)
        : CachedNetworkImageProvider(url);
    return Image(
      image: provider,
      fit: fit,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) {
          return _wrapNominalSize(child);
        }
        return _buildLoadingPlaceholder(context);
      },
      loadingBuilder: (context, child, loadingProgress) {
        if (loadingProgress == null) return child;
        final total = loadingProgress.expectedTotalBytes;
        final progress = (total != null && total > 0)
            ? loadingProgress.cumulativeBytesLoaded / total
            : null;
        return _buildLoadingPlaceholder(context, progress: progress);
      },
      errorBuilder: (context, _, _) {
        if (onError != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => onError?.call());
        }
        return _buildErrorPlaceholder(context);
      },
    );
  }
}

/// Displays an accessible bottom sheet containing an image's full ALT description.
Future<void> showAltTextDialog(BuildContext context, String description) {
  final l10n = AppLocalizations.of(context);
  final palette = MammothPalette.of(context);
  return showMammothBottomSheet<void>(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.imageDescriptionAlt,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: SingleChildScrollView(
                child: SelectableText(
                  description,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: palette.textPrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: () async {
                    MammothHaptics.light();
                    await Clipboard.setData(ClipboardData(text: description));
                    if (sheetContext.mounted) {
                      Navigator.of(sheetContext).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(l10n.altTextCopied)),
                      );
                    }
                  },
                  icon: const Icon(Icons.copy_outlined, size: 16),
                  label: Text(l10n.copy),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  child: Text(l10n.close),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _MediaGridTile extends StatefulWidget {
  const _MediaGridTile({
    required this.visible,
    required this.index,
    required this.aspectRatio,
  });

  final List<MediaAttachment> visible;
  final int index;
  final double aspectRatio;

  @override
  State<_MediaGridTile> createState() => _MediaGridTileState();
}

class _MediaGridTileState extends State<_MediaGridTile> {
  bool _failed = false;
  MediaKind? _probedKind;
  bool _probeRequested = false;

  MediaAttachment get _item => widget.visible[widget.index];

  MediaKind get _effectiveKind =>
      _probedKind ?? MediaTypeResolver.classifyAttachmentSync(_item);

  @override
  void didUpdateWidget(covariant _MediaGridTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible[oldWidget.index].previewUrl != _item.previewUrl ||
        oldWidget.visible[oldWidget.index].url != _item.url ||
        oldWidget.visible[oldWidget.index].type != _item.type) {
      _failed = false;
      _probedKind = null;
      _probeRequested = false;
    }
  }

  Future<void> _probeOnImageError() async {
    if (_probeRequested || _item.url.trim().isEmpty) return;
    _probeRequested = true;
    final resolved = await MediaTypeResolver.instance.resolveAttachment(
      _item,
      forceProbe: true,
    );
    if (!mounted) return;
    if (resolved.isPlayable) {
      setState(() {
        _probedKind = resolved;
        _failed = false;
      });
    }
  }

  Widget _buildAltBadge(BuildContext context, String altText) {
    return Semantics(
      button: true,
      label: 'Show image description',
      child: Tooltip(
        message: 'Show ALT text',
        child: Material(
          color: Colors.black.withValues(alpha: 0.78),
          borderRadius: BorderRadius.circular(4),
          child: InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: () => showAltTextDialog(context, altText),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              child: Text(
                'ALT',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  letterSpacing: 0.4,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMediaTypeBadge(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: Colors.white,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  void _openViewer(BuildContext context) {
    showImageViewer(
      context,
      attachments: widget.visible,
      initialIndex: widget.index,
    );
  }

  Widget _buildAudioTile(BuildContext context, String altText) {
    final palette = MammothPalette.of(context);
    final l10n = AppLocalizations.of(context);
    final item = _item;
    final hasArt = MediaTypeResolver.hasImagePreview(item);
    final title = altText.isNotEmpty
        ? altText
        : MediaTypeResolver.displayLabel(item.url, fallback: 'AUDIO');

    return Semantics(
      button: true,
      label: l10n.playAudio,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Material(
          color: palette.surfaceElevated,
          child: InkWell(
            key: Key('audio_attachment_tile_${item.id}'),
            onTap: () => _openViewer(context),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                border: Border.all(color: palette.border),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  if (hasArt)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: NetworkImageWithPlaceholder(
                          url: item.previewUrl,
                          fit: BoxFit.cover,
                          hideOnError: true,
                        ),
                      ),
                    )
                  else
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: palette.accent.withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.audiotrack_rounded,
                        color: palette.accent,
                        size: 22,
                      ),
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            _buildMediaTypeBadge('AUDIO'),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: palette.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          l10n.playAudio,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: palette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: palette.accent,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVideoTile(BuildContext context, MediaKind kind, String altText) {
    final l10n = AppLocalizations.of(context);
    final item = _item;
    final badgeText = kind == MediaKind.gifv ? 'GIF' : 'VIDEO';
    final canShowPoster = !_failed && MediaTypeResolver.hasImagePreview(item);

    return Stack(
      children: [
        Semantics(
          button: true,
          label: altText.isNotEmpty
              ? '${l10n.playVideo}: $altText'
              : l10n.playVideo,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              key: Key('video_attachment_tile_${item.id}'),
              behavior: HitTestBehavior.opaque,
              onTap: () => _openViewer(context),
              child: canShowPoster
                  ? NetworkImageWithPlaceholder(
                      url: item.previewUrl,
                      fit: BoxFit.cover,
                      aspectRatio: widget.aspectRatio,
                      onError: () {
                        if (mounted && !_failed) {
                          setState(() => _failed = true);
                        }
                      },
                    )
                  : AspectRatio(
                      aspectRatio: widget.aspectRatio,
                      child: Container(
                        color: const Color(0xFF14181E),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(height: 34),
                            Text(
                              MediaTypeResolver.displayLabel(
                                item.url,
                                fallback: badgeText,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: Center(
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.35),
                    width: 1.5,
                  ),
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 32,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 6,
          top: 6,
          child: IgnorePointer(child: _buildMediaTypeBadge(badgeText)),
        ),
        if (altText.isNotEmpty)
          Positioned(
            left: 6,
            bottom: 6,
            child: _buildAltBadge(context, altText),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final altText = item.description?.trim() ?? '';
    final kind = _effectiveKind;

    if (kind.isAudio) {
      return _buildAudioTile(context, altText);
    }
    if (kind.isVideo) {
      return _buildVideoTile(context, kind, altText);
    }

    if (_failed) {
      final palette = MammothPalette.of(context);
      return Container(
        width: double.infinity,
        color: palette.surfaceElevated,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            Icon(
              Icons.broken_image_outlined,
              color: palette.textSecondary,
              size: 16,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                AppLocalizations.of(context).imageUnavailable,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: palette.textSecondary),
              ),
            ),
            if (altText.isNotEmpty) ...[
              const SizedBox(width: 6),
              _buildAltBadge(context, altText),
            ],
          ],
        ),
      );
    }

    return Stack(
      children: [
        Semantics(
          button: true,
          label: altText.isNotEmpty
              ? 'Enlarge image: $altText'
              : 'Enlarge image',
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _openViewer(context),
              child: NetworkImageWithPlaceholder(
                url: item.previewUrl,
                fit: BoxFit.cover,
                aspectRatio: widget.aspectRatio,
                onError: () {
                  if (mounted && !_failed) {
                    setState(() => _failed = true);
                    _probeOnImageError();
                  }
                },
              ),
            ),
          ),
        ),
        if (altText.isNotEmpty)
          Positioned(
            left: 6,
            bottom: 6,
            child: _buildAltBadge(context, altText),
          ),
      ],
    );
  }
}

class _MediaGrid extends StatelessWidget {
  const _MediaGrid({required this.attachments});

  final List<MediaAttachment> attachments;

  Widget _buildTile(
    BuildContext context,
    List<MediaAttachment> visible,
    int index,
    double aspectRatio,
  ) {
    return _MediaGridTile(
      visible: visible,
      index: index,
      aspectRatio: aspectRatio,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (attachments.isEmpty) return const SizedBox.shrink();
    if (attachments.length > 4) {
      return _MediaCarousel(attachments: attachments);
    }
    final visible = attachments;

    Widget grid;
    if (visible.length == 1) {
      grid = _buildTile(context, visible, 0, 16 / 9);
    } else if (visible.length == 2) {
      grid = Row(
        children: [
          Expanded(child: _buildTile(context, visible, 0, 4 / 3)),
          const SizedBox(width: 4),
          Expanded(child: _buildTile(context, visible, 1, 4 / 3)),
        ],
      );
    } else {
      grid = Column(
        children: [
          Row(
            children: [
              Expanded(child: _buildTile(context, visible, 0, 4 / 3)),
              const SizedBox(width: 4),
              Expanded(child: _buildTile(context, visible, 1, 4 / 3)),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(child: _buildTile(context, visible, 2, 4 / 3)),
              if (visible.length > 3) ...[
                const SizedBox(width: 4),
                Expanded(child: _buildTile(context, visible, 3, 4 / 3)),
              ],
            ],
          ),
        ],
      );
    }

    return ClipRRect(borderRadius: BorderRadius.circular(10), child: grid);
  }
}

/// Swipeable photo carousel for multi-photo posts (e.g. Pixelfed albums with
/// 5–20 attachments), with page counter, prev/next buttons, and dot indicators.
class _MediaCarousel extends StatefulWidget {
  const _MediaCarousel({required this.attachments});

  final List<MediaAttachment> attachments;

  @override
  State<_MediaCarousel> createState() => _MediaCarouselState();
}

class _MediaCarouselState extends State<_MediaCarousel> {
  final PageController _pageController = PageController();
  int _currentIndex = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goTo(int index) {
    if (index < 0 || index >= widget.attachments.length) return;
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);
    final total = widget.attachments.length;
    return Column(
      key: const Key('media_carousel'),
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: Stack(
              children: [
                PageView.builder(
                  controller: _pageController,
                  itemCount: total,
                  onPageChanged: (i) => setState(() => _currentIndex = i),
                  itemBuilder: (context, index) => _MediaGridTile(
                    visible: widget.attachments,
                    index: index,
                    aspectRatio: 4 / 3,
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    key: const Key('media_carousel_counter'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${_currentIndex + 1} / $total',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (_currentIndex > 0)
                  Positioned(
                    left: 6,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: Material(
                        color: Colors.black.withValues(alpha: 0.55),
                        shape: const CircleBorder(),
                        child: IconButton(
                          key: const Key('media_carousel_prev'),
                          iconSize: 20,
                          visualDensity: VisualDensity.compact,
                          color: Colors.white,
                          onPressed: () => _goTo(_currentIndex - 1),
                          icon: const Icon(Icons.chevron_left_rounded),
                        ),
                      ),
                    ),
                  ),
                if (_currentIndex < total - 1)
                  Positioned(
                    right: 6,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: Material(
                        color: Colors.black.withValues(alpha: 0.55),
                        shape: const CircleBorder(),
                        child: IconButton(
                          key: const Key('media_carousel_next'),
                          iconSize: 20,
                          visualDensity: VisualDensity.compact,
                          color: Colors.white,
                          onPressed: () => _goTo(_currentIndex + 1),
                          icon: const Icon(Icons.chevron_right_rounded),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < total && i < 12; i++)
              Container(
                width: i == _currentIndex ? 7 : 5,
                height: i == _currentIndex ? 7 : 5,
                margin: const EdgeInsets.symmetric(horizontal: 2.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == _currentIndex
                      ? palette.accent
                      : palette.textSecondary.withValues(alpha: 0.35),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _PreviewCardView extends StatelessWidget {
  const _PreviewCardView({
    required this.card,
    required this.sanitizeLinks,
    this.onOpenUrl,
  });

  final PreviewCard card;
  final bool sanitizeLinks;
  final void Function(String url)? onOpenUrl;

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);
    final targetUrl = sanitizeLinks
        ? LinkSanitizer.sanitizeUrl(card.url)
        : card.url;
    final directMediaKind = MediaTypeResolver.classifyUrl(targetUrl);
    final isDirectPlayable = directMediaKind?.isPlayable ?? false;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onLongPress: targetUrl.isEmpty
          ? null
          : () async {
              MammothHaptics.medium();
              await Clipboard.setData(ClipboardData(text: targetUrl));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      AppLocalizations.of(context).copiedToClipboard,
                    ),
                  ),
                );
              }
            },
      onTap: isDirectPlayable
          ? () => showImageViewer(
              context,
              attachments: [
                MediaAttachment(
                  id: 'card_${targetUrl.hashCode}',
                  type: directMediaKind!.isAudio ? 'audio' : 'video',
                  url: targetUrl,
                  previewUrl: card.imageUrl,
                  description: card.title,
                ),
              ],
            )
          : (onOpenUrl == null ? null : () => onOpenUrl!(targetUrl)),
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: palette.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (card.imageUrl.isNotEmpty)
              NetworkImageWithPlaceholder(
                url: card.imageUrl,
                fit: BoxFit.cover,
                aspectRatio: 16 / 9,
                hideOnError: true,
              )
            else if (card.providerName.isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 14,
                ),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF283A4A), Color(0xFF1E2A35)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      card.providerName,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.white70,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF5DA9CC).withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        card.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    card.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: palette.textPrimary,
                    ),
                  ),
                  if (card.description.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      card.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: palette.textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    card.displayHost,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Avatar circle with graceful fallback to author initials when offline/no image.
class AccountAvatar extends StatelessWidget {
  const AccountAvatar({
    super.key,
    required this.name,
    this.imageUrl = '',
    this.radius = 18,
  });

  final String name;
  final String imageUrl;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final initial = trimmed.isNotEmpty
        ? trimmed.characters.first.toUpperCase()
        : '?';
    final bg = _colorForName(trimmed);

    final ImageProvider? avatarImage = imageUrl.isNotEmpty
        ? ResizeImage.resizeIfNeeded(
            (radius * 4).round().clamp(48, 256),
            null,
            kIsWeb
                ? NetworkImage(imageUrl)
                : CachedNetworkImageProvider(imageUrl, isAvatar: true),
          )
        : null;

    return CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      foregroundImage: avatarImage,
      child: Text(
        initial,
        style: TextStyle(
          fontSize: radius * 0.82,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }

  static Color _colorForName(String seed) {
    const palette = [
      Color(0xFF3E6B5E),
      Color(0xFF4D5E82),
      Color(0xFF7B5349),
      Color(0xFF6B5380),
      Color(0xFF4E6F78),
      Color(0xFF7E6641),
    ];
    var hash = 0;
    for (final unit in seed.codeUnits) {
      hash = (hash * 31 + unit) & 0x7FFFFFFF;
    }
    return palette[hash % palette.length];
  }
}

class _QuotedStatusCard extends StatelessWidget {
  const _QuotedStatusCard({required this.quoted});

  final Status quoted;

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);
    final snippet = htmlToPlainText(quoted.contentHtml).trim();
    return Container(
      key: Key('quoted_status_card_${quoted.id}'),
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
                size: 15,
                color: palette.textSecondary,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: HandleNameText(
                  quoted.account.effectiveName,
                  emojis: quoted.account.emojis,
                  suffix: ' ${quoted.account.handle}',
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
            const SizedBox(height: 5),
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
