import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/media_type_resolver.dart';
import '../l10n/app_localizations.dart';
import '../models/status.dart';
import 'media_player_view.dart';
import 'mobile_gestures.dart';
import 'post_body.dart';

/// Opens a full-screen lightbox for one or more [MediaAttachment]s, rendering
/// zoomable images or inline video/audio players depending on the attachment's
/// resolved media/MIME type, and displaying ALT-text when present.
Future<void> showImageViewer(
  BuildContext context, {
  required List<MediaAttachment> attachments,
  int initialIndex = 0,
  MediaTypeResolver? mediaResolver,
  MediaControllerFactory? controllerFactory,
}) {
  if (attachments.isEmpty) return Future.value();
  final safeIndex = initialIndex.clamp(0, attachments.length - 1);
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.92),
    useSafeArea: false,
    builder: (_) => _ImageViewerDialog(
      attachments: attachments,
      initialIndex: safeIndex,
      mediaResolver: mediaResolver ?? MediaTypeResolver.instance,
      controllerFactory: controllerFactory,
    ),
  );
}

class _ImageViewerDialog extends StatefulWidget {
  const _ImageViewerDialog({
    required this.attachments,
    required this.initialIndex,
    required this.mediaResolver,
    this.controllerFactory,
  });

  final List<MediaAttachment> attachments;
  final int initialIndex;
  final MediaTypeResolver mediaResolver;
  final MediaControllerFactory? controllerFactory;

  @override
  State<_ImageViewerDialog> createState() => _ImageViewerDialogState();
}

class _ImageViewerDialogState extends State<_ImageViewerDialog> {
  late final PageController _pageController;
  late int _currentIndex;
  bool _showAlt = true;
  bool _isZoomed = false;
  double _dragOffsetY = 0.0;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  MediaAttachment get _currentAttachment => widget.attachments[_currentIndex];

  void _goTo(int index) {
    final target = index.clamp(0, widget.attachments.length - 1);
    if (target == _currentIndex) return;
    _pageController.animateToPage(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final count = widget.attachments.length;
    final altText = _currentAttachment.description?.trim() ?? '';

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(),
        if (count > 1)
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              _goTo(_currentIndex - 1),
        if (count > 1)
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              _goTo(_currentIndex + 1),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black.withValues(
            alpha: (1.0 - (_dragOffsetY.abs() / 360.0)).clamp(0.25, 1.0) * 0.4,
          ),
          body: SafeArea(
            child: Stack(
              children: [
                GestureDetector(
                  key: const Key('image_viewer_swipe_dismiss'),
                  onVerticalDragUpdate: _isZoomed
                      ? null
                      : (details) {
                          setState(() {
                            _dragOffsetY += details.delta.dy;
                          });
                        },
                  onVerticalDragEnd: _isZoomed
                      ? null
                      : (details) {
                          final velocity =
                              details.primaryVelocity?.abs() ?? 0.0;
                          if (_dragOffsetY.abs() > 110 || velocity > 750) {
                            MammothHaptics.light();
                            Navigator.of(context).pop();
                          } else {
                            setState(() => _dragOffsetY = 0.0);
                          }
                        },
                  onVerticalDragCancel: () {
                    if (_dragOffsetY != 0.0) {
                      setState(() => _dragOffsetY = 0.0);
                    }
                  },
                  child: AnimatedContainer(
                    duration: _dragOffsetY == 0.0
                        ? const Duration(milliseconds: 180)
                        : Duration.zero,
                    curve: Curves.easeOutCubic,
                    transform: Matrix4.translationValues(0, _dragOffsetY, 0),
                    child: PageView.builder(
                      controller: _pageController,
                      physics: _isZoomed
                          ? const NeverScrollableScrollPhysics()
                          : const PageScrollPhysics(),
                      itemCount: count,
                      onPageChanged: (index) => setState(() {
                        _currentIndex = index;
                        _isZoomed = false;
                        _dragOffsetY = 0.0;
                      }),
                      itemBuilder: (context, index) {
                        final item = widget.attachments[index];
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => Navigator.of(context).pop(),
                          child: Center(
                            child: GestureDetector(
                              // Prevent tapping the media itself from closing.
                              onTap: () {},
                              child: _MediaViewerPage(
                                attachment: item,
                                mediaResolver: widget.mediaResolver,
                                controllerFactory: widget.controllerFactory,
                                onZoomChanged: (zoomed) {
                                  if (_isZoomed != zoomed) {
                                    setState(() => _isZoomed = zoomed);
                                  }
                                },
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                // Top bar: page indicator + ALT toggle + Close button.
                Positioned(
                  top: 8,
                  left: 12,
                  right: 12,
                  child: Row(
                    children: [
                      if (count > 1)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(
                            '${_currentIndex + 1} / $count',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      const Spacer(),
                      if (altText.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: TextButton(
                            onPressed: () =>
                                setState(() => _showAlt = !_showAlt),
                            style: TextButton.styleFrom(
                              backgroundColor: Colors.black.withValues(
                                alpha: 0.65,
                              ),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                            ),
                            child: Text(_showAlt ? l10n.hideAlt : l10n.showAlt),
                          ),
                        ),
                      IconButton(
                        tooltip: l10n.close,
                        onPressed: () => Navigator.of(context).pop(),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black.withValues(alpha: 0.65),
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                // Left/Right desktop navigation arrows for multi-media posts.
                if (count > 1 && _currentIndex > 0)
                  Positioned(
                    left: 12,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: IconButton(
                        tooltip: l10n.previousImage,
                        onPressed: () => _goTo(_currentIndex - 1),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black.withValues(alpha: 0.65),
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(Icons.chevron_left),
                      ),
                    ),
                  ),
                if (count > 1 && _currentIndex < count - 1)
                  Positioned(
                    right: 12,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: IconButton(
                        tooltip: l10n.nextImage,
                        onPressed: () => _goTo(_currentIndex + 1),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black.withValues(alpha: 0.65),
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ),
                  ),
                // Bottom ALT-text caption bar (when presented).
                if (altText.isNotEmpty && _showAlt)
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 12,
                    child: Container(
                      constraints: const BoxConstraints(maxHeight: 160),
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.16),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'ALT',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: SingleChildScrollView(
                              child: SelectableText(
                                altText,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13.5,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MediaViewerPage extends StatefulWidget {
  const _MediaViewerPage({
    required this.attachment,
    required this.mediaResolver,
    this.controllerFactory,
    this.onZoomChanged,
  });

  final MediaAttachment attachment;
  final MediaTypeResolver mediaResolver;
  final MediaControllerFactory? controllerFactory;
  final ValueChanged<bool>? onZoomChanged;

  @override
  State<_MediaViewerPage> createState() => _MediaViewerPageState();
}

class _MediaViewerPageState extends State<_MediaViewerPage>
    with SingleTickerProviderStateMixin {
  late MediaKind _kind;
  bool _probing = false;
  bool _probedAfterError = false;
  final TransformationController _transformController =
      TransformationController();
  late final AnimationController _zoomAnimController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  Animation<Matrix4>? _zoomAnimation;
  Offset _doubleTapPosition = Offset.zero;

  @override
  void initState() {
    super.initState();
    _initKind();
    _transformController.addListener(_onTransformChanged);
    _zoomAnimController.addListener(() {
      if (_zoomAnimation != null) {
        _transformController.value = _zoomAnimation!.value;
      }
    });
  }

  @override
  void dispose() {
    _transformController.removeListener(_onTransformChanged);
    _transformController.dispose();
    _zoomAnimController.dispose();
    super.dispose();
  }

  void _onTransformChanged() {
    final scale = _transformController.value.getMaxScaleOnAxis();
    widget.onZoomChanged?.call(scale > 1.05);
  }

  void _handleDoubleTap() {
    MammothHaptics.selection();
    final currentScale = _transformController.value.getMaxScaleOnAxis();
    final Matrix4 endMatrix;
    if (currentScale > 1.05) {
      endMatrix = Matrix4.identity();
    } else {
      const targetScale = 2.5;
      final dx = -_doubleTapPosition.dx * (targetScale - 1.0);
      final dy = -_doubleTapPosition.dy * (targetScale - 1.0);
      endMatrix = Matrix4.identity()
        ..translateByDouble(dx, dy, 0.0, 1.0)
        ..scaleByDouble(targetScale, targetScale, 1.0, 1.0);
    }
    _zoomAnimation =
        Matrix4Tween(begin: _transformController.value, end: endMatrix).animate(
          CurvedAnimation(
            parent: _zoomAnimController,
            curve: Curves.easeOutCubic,
          ),
        );
    _zoomAnimController.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant _MediaViewerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attachment.url != widget.attachment.url ||
        oldWidget.attachment.type != widget.attachment.type) {
      _probedAfterError = false;
      _initKind();
    }
  }

  void _initKind() {
    _kind = MediaTypeResolver.classifyAttachmentSync(widget.attachment);
    if (!_kind.isPlayable &&
        MediaTypeResolver.needsMimeProbe(widget.attachment)) {
      final cached = widget.mediaResolver.cachedKind(widget.attachment.url);
      if (cached != null && cached != MediaKind.unknown) {
        _kind = cached;
        _probing = false;
      } else {
        _probing = true;
        _probeMime(forceProbe: false);
      }
    } else {
      _probing = false;
    }
  }

  Future<void> _probeMime({required bool forceProbe}) async {
    final resolved = await widget.mediaResolver.resolveAttachment(
      widget.attachment,
      forceProbe: forceProbe,
    );
    if (!mounted) return;
    setState(() {
      _probing = false;
      if (resolved != MediaKind.unknown) {
        _kind = resolved;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.attachment;
    final fullUrl = item.url.trim().isNotEmpty ? item.url : item.previewUrl;

    if (_probing) {
      return const CircularProgressIndicator(color: Colors.white);
    }

    if (_kind.isPlayable) {
      return MediaPlayerView(
        url: fullUrl,
        kind: _kind,
        previewUrl: item.previewUrl,
        description: item.description,
        controllerFactory: widget.controllerFactory,
      );
    }

    return GestureDetector(
      key: const Key('image_viewer_double_tap_zoom'),
      onDoubleTapDown: (details) => _doubleTapPosition = details.localPosition,
      onDoubleTap: _handleDoubleTap,
      child: InteractiveViewer(
        transformationController: _transformController,
        minScale: 1.0,
        maxScale: 4.5,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width,
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: NetworkImageWithPlaceholder(
            url: fullUrl,
            fit: BoxFit.contain,
            onError: () {
              if (!_probedAfterError && item.url.trim().isNotEmpty) {
                _probedAfterError = true;
                _probeMime(forceProbe: true);
              }
            },
          ),
        ),
      ),
    );
  }
}
