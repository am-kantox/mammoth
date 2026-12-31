import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../core/media_type_resolver.dart';
import '../l10n/app_localizations.dart';
import 'post_body.dart';

/// Factory signature for creating a [VideoPlayerController] (overridable in tests).
typedef MediaControllerFactory = VideoPlayerController Function(Uri uri);

/// Formats a [Duration] as `m:ss` or `h:mm:ss`.
String formatMediaDuration(Duration duration) {
  final totalSeconds = duration.inSeconds.clamp(0, 359999);
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    final mm = minutes.toString().padLeft(2, '0');
    return '$hours:$mm:$ss';
  }
  return '$minutes:$ss';
}

/// Inline player for network video, GIFV, and audio attachments.
///
/// Uses `video_player` (ExoPlayer on Android, AVPlayer on iOS/macOS, HTML5
/// `<video>` on Web) for both video and audio streams, and falls back to an
/// external-player card on unsupported desktop targets (e.g. Linux) or when a
/// stream fails to decode.
class MediaPlayerView extends StatefulWidget {
  const MediaPlayerView({
    super.key,
    required this.url,
    required this.kind,
    this.previewUrl = '',
    this.description,
    this.autoPlay = true,
    this.controllerFactory,
  });

  final String url;
  final MediaKind kind;
  final String previewUrl;
  final String? description;
  final bool autoPlay;
  final MediaControllerFactory? controllerFactory;

  @override
  State<MediaPlayerView> createState() => _MediaPlayerViewState();
}

class _MediaPlayerViewState extends State<MediaPlayerView> {
  VideoPlayerController? _controller;
  bool _initializing = true;
  bool _muted = false;
  String? _errorMessage;

  bool get _isPlatformSupported {
    if (widget.controllerFactory != null) return true;
    if (kIsWeb) return true;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  @override
  void initState() {
    super.initState();
    _muted = widget.kind == MediaKind.gifv;
    _initController();
  }

  @override
  void didUpdateWidget(covariant MediaPlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.kind != widget.kind) {
      _disposeController();
      _muted = widget.kind == MediaKind.gifv;
      _initController();
    }
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  void _disposeController() {
    final c = _controller;
    _controller = null;
    if (c != null) {
      c.removeListener(_onControllerChanged);
      c.dispose();
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final c = _controller;
    if (c != null && c.value.hasError && _errorMessage == null) {
      setState(() {
        _errorMessage = c.value.errorDescription ?? 'Playback error';
        _initializing = false;
      });
      return;
    }
    setState(() {});
  }

  Future<void> _initController() async {
    final trimmed = widget.url.trim();
    final uri = Uri.tryParse(trimmed);
    if (trimmed.isEmpty || uri == null) {
      setState(() {
        _initializing = false;
        _errorMessage = 'Invalid media URL';
      });
      return;
    }

    if (!_isPlatformSupported) {
      setState(() {
        _initializing = false;
        _errorMessage = 'unsupported_platform';
      });
      return;
    }

    setState(() {
      _initializing = true;
      _errorMessage = null;
    });

    VideoPlayerController? controller;
    try {
      controller = widget.controllerFactory != null
          ? widget.controllerFactory!(uri)
          : VideoPlayerController.networkUrl(uri);
      _controller = controller;
      controller.addListener(_onControllerChanged);
      await controller.initialize();
      if (!mounted || _controller != controller) {
        controller.removeListener(_onControllerChanged);
        await controller.dispose();
        return;
      }
      await controller.setLooping(widget.kind == MediaKind.gifv);
      await controller.setVolume(_muted ? 0.0 : 1.0);
      if (widget.autoPlay) {
        await controller.play();
      }
      if (mounted && _controller == controller) {
        setState(() => _initializing = false);
      }
    } catch (e) {
      if (controller != null && _controller == controller) {
        _disposeController();
      }
      if (mounted) {
        setState(() {
          _initializing = false;
          _errorMessage = e.toString();
        });
      }
    }
  }

  Future<void> _togglePlayPause() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final value = c.value;
    if (value.isPlaying) {
      await c.pause();
    } else {
      if (value.duration > Duration.zero &&
          value.position >=
              value.duration - const Duration(milliseconds: 250)) {
        await c.seekTo(Duration.zero);
      }
      await c.play();
    }
  }

  Future<void> _toggleMute() async {
    final c = _controller;
    final nextMuted = !_muted;
    setState(() => _muted = nextMuted);
    if (c != null && c.value.isInitialized) {
      await c.setVolume(nextMuted ? 0.0 : 1.0);
    }
  }

  Future<void> _openExternally() async {
    final uri = Uri.tryParse(widget.url.trim());
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  bool get _hasUsablePreview {
    final p = widget.previewUrl.trim();
    if (p.isEmpty) return false;
    final k = MediaTypeResolver.classifyUrl(p);
    if (k != null && k.isPlayable) return false;
    return p != widget.url.trim();
  }

  Widget _buildFallbackCard(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isAudio = widget.kind.isAudio;
    final label = MediaTypeResolver.displayLabel(
      widget.url,
      fallback: isAudio ? 'AUDIO' : 'VIDEO',
    );
    final message = isAudio ? l10n.audioUnavailable : l10n.videoUnavailable;

    return Container(
      key: const Key('media_player_fallback'),
      constraints: const BoxConstraints(maxWidth: 420),
      margin: const EdgeInsets.symmetric(horizontal: 20),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1E24),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_hasUsablePreview) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200),
                child: NetworkImageWithPlaceholder(
                  url: widget.previewUrl,
                  fit: BoxFit.contain,
                  hideOnError: true,
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          Icon(
            isAudio ? Icons.audiotrack_rounded : Icons.videocam_rounded,
            size: 44,
            color: Colors.white70,
          ),
          const SizedBox(height: 10),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 12.5),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              FilledButton.icon(
                key: const Key('media_open_external_button'),
                onPressed: _openExternally,
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: Text(l10n.openInExternalPlayer),
              ),
              if (_isPlatformSupported)
                OutlinedButton.icon(
                  onPressed: _initController,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.28),
                    ),
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(l10n.retry),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildControlBar(BuildContext context, VideoPlayerController c) {
    final l10n = AppLocalizations.of(context);
    final value = c.value;
    final duration = value.duration;
    final position = value.position;
    final durationMs = duration.inMilliseconds.toDouble();
    final positionMs = durationMs > 0
        ? position.inMilliseconds.toDouble().clamp(0.0, durationMs)
        : 0.0;
    final isEnded =
        !value.isPlaying &&
        duration > Duration.zero &&
        position >= duration - const Duration(milliseconds: 250);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        children: [
          IconButton(
            key: const Key('media_play_pause_button'),
            tooltip: value.isPlaying
                ? l10n.pause
                : (isEnded ? l10n.replay : l10n.play),
            onPressed: _togglePlayPause,
            color: Colors.white,
            icon: Icon(
              value.isPlaying
                  ? Icons.pause_rounded
                  : (isEnded ? Icons.replay_rounded : Icons.play_arrow_rounded),
            ),
          ),
          Text(
            formatMediaDuration(position),
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 11.5,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                activeTrackColor: Colors.white,
                inactiveTrackColor: Colors.white24,
                thumbColor: Colors.white,
              ),
              child: Slider(
                value: positionMs,
                min: 0,
                max: durationMs > 0 ? durationMs : 1,
                onChanged: durationMs > 0
                    ? (ms) => c.seekTo(Duration(milliseconds: ms.round()))
                    : null,
              ),
            ),
          ),
          Text(
            formatMediaDuration(duration),
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 11.5,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          IconButton(
            key: const Key('media_mute_button'),
            tooltip: _muted ? l10n.unmute : l10n.mute,
            onPressed: _toggleMute,
            color: Colors.white,
            icon: Icon(
              _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
              size: 20,
            ),
          ),
          IconButton(
            key: const Key('media_external_icon_button'),
            tooltip: l10n.openInExternalPlayer,
            onPressed: _openExternally,
            color: Colors.white70,
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
          ),
        ],
      ),
    );
  }

  Widget _buildAudioPlayer(BuildContext context, VideoPlayerController? c) {
    final label = MediaTypeResolver.displayLabel(widget.url, fallback: 'AUDIO');
    return Container(
      key: const Key('audio_player_card'),
      constraints: const BoxConstraints(maxWidth: 460),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1E24),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_hasUsablePreview) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: NetworkImageWithPlaceholder(
                  url: widget.previewUrl,
                  fit: BoxFit.contain,
                  hideOnError: true,
                ),
              ),
            ),
            const SizedBox(height: 16),
          ] else ...[
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.music_note_rounded,
                size: 38,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 14),
          ],
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Text(
              'AUDIO',
              style: TextStyle(
                color: Colors.white,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          if (_initializing || c == null || !c.value.isInitialized)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: CircularProgressIndicator(color: Colors.white),
            )
          else
            _buildControlBar(context, c),
        ],
      ),
    );
  }

  Widget _buildVideoPlayer(BuildContext context, VideoPlayerController? c) {
    final maxWidth = MediaQuery.sizeOf(context).width;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.78;

    if (_initializing || c == null || !c.value.isInitialized) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (_hasUsablePreview)
              Opacity(
                opacity: 0.45,
                child: NetworkImageWithPlaceholder(
                  url: widget.previewUrl,
                  fit: BoxFit.contain,
                  hideOnError: true,
                ),
              ),
            const CircularProgressIndicator(color: Colors.white),
          ],
        ),
      );
    }

    final rawRatio = c.value.aspectRatio;
    final aspectRatio = (rawRatio.isFinite && rawRatio > 0.1 && rawRatio < 10)
        ? rawRatio
        : (16 / 9);

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: GestureDetector(
              onTap: _togglePlayPause,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AspectRatio(aspectRatio: aspectRatio, child: VideoPlayer(c)),
                  if (!c.value.isPlaying)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.6),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        size: 40,
                        color: Colors.white,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _buildControlBar(context, c),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_errorMessage != null) {
      return _buildFallbackCard(context);
    }
    if (widget.kind.isAudio) {
      return _buildAudioPlayer(context, _controller);
    }
    return _buildVideoPlayer(context, _controller);
  }
}
