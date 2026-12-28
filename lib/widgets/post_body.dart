import 'package:material_ui/material_ui.dart';

import '../core/html_text_parser.dart';
import '../core/link_sanitizer.dart';
import '../models/status.dart';
import '../theme/mammoth_theme.dart';

/// Renders ActivityPub HTML body text, optional CW/spoiler toggle, media
/// attachments, and link preview cards with link sanitization.
class PostBody extends StatefulWidget {
  const PostBody({
    super.key,
    required this.status,
    required this.sanitizeLinks,
    this.onOpenUrl,
    this.fontSize = 14.5,
  });

  final Status status;
  final bool sanitizeLinks;
  final void Function(String url)? onOpenUrl;
  final double fontSize;

  @override
  State<PostBody> createState() => _PostBodyState();
}

class _PostBodyState extends State<PostBody> {
  bool _spoilerRevealed = false;

  @override
  Widget build(BuildContext context) {
    final hasSpoiler = widget.status.spoilerText.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasSpoiler) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: MammothColors.surfaceElevated,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: MammothColors.border),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  size: 16,
                  color: MammothColors.star,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    widget.status.spoilerText,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: MammothColors.textPrimary,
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
                  child: Text(_spoilerRevealed ? 'Hide' : 'Show'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
        ],
        if (!hasSpoiler || _spoilerRevealed) ...[
          _buildRichHtml(),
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

  Widget _buildRichHtml() {
    final baseStyle = TextStyle(
      color: MammothColors.textPrimary,
      fontSize: widget.fontSize,
      height: 1.38,
    );
    final linkStyle = baseStyle.copyWith(
      color: MammothColors.link,
      decoration: TextDecoration.underline,
      decorationColor: MammothColors.link.withValues(alpha: 0.5),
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

class _MediaGrid extends StatelessWidget {
  const _MediaGrid({required this.attachments});

  final List<MediaAttachment> attachments;

  @override
  Widget build(BuildContext context) {
    final visible = attachments.take(4).toList();
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: visible.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: visible.length == 1 ? 1 : 2,
          crossAxisSpacing: 4,
          mainAxisSpacing: 4,
          childAspectRatio: visible.length == 1 ? 16 / 9 : 4 / 3,
        ),
        itemBuilder: (context, index) {
          final item = visible[index];
          return Stack(
            fit: StackFit.expand,
            children: [
              Image.network(
                item.previewUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(
                  color: MammothColors.surfaceElevated,
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.broken_image_outlined,
                    color: MammothColors.textSecondary,
                  ),
                ),
              ),
              if (item.description != null && item.description!.isNotEmpty)
                Positioned(
                  left: 6,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'ALT',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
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
    final targetUrl = sanitizeLinks
        ? LinkSanitizer.sanitizeUrl(card.url)
        : card.url;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onOpenUrl == null ? null : () => onOpenUrl!(targetUrl),
      child: Container(
        decoration: BoxDecoration(
          color: MammothColors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: MammothColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (card.imageUrl.isNotEmpty)
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Image.network(
                  card.imageUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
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
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: MammothColors.textPrimary,
                    ),
                  ),
                  if (card.description.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      card.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: MammothColors.textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    card.displayHost,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: MammothColors.textSecondary,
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
