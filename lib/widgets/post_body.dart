import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/html_text_parser.dart';
import '../core/link_sanitizer.dart';
import '../l10n/app_localizations.dart';
import '../models/status.dart';
import '../services/translation_service.dart';
import '../theme/mammoth_theme.dart';
import 'image_viewer_dialog.dart';
import 'translation_panel.dart';

/// Renders ActivityPub HTML body text, optional CW/spoiler toggle, media
/// attachments, and link preview cards with link sanitization.
class PostBody extends StatefulWidget {
  const PostBody({
    super.key,
    required this.status,
    required this.sanitizeLinks,
    this.onOpenUrl,
    this.fontSize = 14.5,
    this.translationService,
    this.onPickTranslationLanguage,
  });

  final Status status;
  final bool sanitizeLinks;
  final void Function(String url)? onOpenUrl;
  final double fontSize;
  final TranslationService? translationService;
  final VoidCallback? onPickTranslationLanguage;

  @override
  State<PostBody> createState() => _PostBodyState();
}

class _PostBodyState extends State<PostBody> {
  bool _spoilerRevealed = false;
  bool _filterRevealed = false;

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
          _buildRichHtml(palette),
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
        ],
      ],
    );
  }

  Widget _buildRichHtml(MammothPalette palette) {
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

    final spans = parseActivityPubHtml(
      html: widget.status.contentHtml,
      baseStyle: baseStyle,
      linkStyle: linkStyle,
      sanitizeLinks: widget.sanitizeLinks,
      onLinkTap: widget.onOpenUrl,
    );

    return Text.rich(TextSpan(children: spans));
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
    return Image.network(
      url,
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

/// Displays an accessible dialog containing an image's full ALT description.
Future<void> showAltTextDialog(BuildContext context, String description) {
  final l10n = AppLocalizations.of(context);
  final palette = MammothPalette.of(context);
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.imageDescriptionAlt),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 360),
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
      actions: [
        TextButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: description));
            if (dialogContext.mounted) {
              Navigator.of(dialogContext).pop();
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(l10n.altTextCopied)));
            }
          },
          icon: const Icon(Icons.copy_outlined, size: 16),
          label: Text(l10n.copy),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(l10n.close),
        ),
      ],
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

  @override
  void didUpdateWidget(covariant _MediaGridTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible[oldWidget.index].previewUrl !=
        widget.visible[widget.index].previewUrl) {
      _failed = false;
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

  @override
  Widget build(BuildContext context) {
    final item = widget.visible[widget.index];
    final altText = item.description?.trim() ?? '';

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
              onTap: () => showImageViewer(
                context,
                attachments: widget.visible,
                initialIndex: widget.index,
              ),
              child: NetworkImageWithPlaceholder(
                url: item.previewUrl,
                fit: BoxFit.cover,
                aspectRatio: widget.aspectRatio,
                onError: () {
                  if (mounted && !_failed) {
                    setState(() => _failed = true);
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
    final visible = attachments.take(4).toList();
    if (visible.isEmpty) return const SizedBox.shrink();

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

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onOpenUrl == null ? null : () => onOpenUrl!(targetUrl),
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

    return CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      foregroundImage: imageUrl.isNotEmpty ? NetworkImage(imageUrl) : null,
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
