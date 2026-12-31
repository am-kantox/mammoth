import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import 'package:mammoth/core/media_type_resolver.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/services/lemmy_client.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/image_viewer_dialog.dart';
import 'package:mammoth/widgets/media_player_view.dart';
import 'package:mammoth/widgets/post_body.dart';

class _FakeVideoPlayerController extends ValueNotifier<VideoPlayerValue>
    implements VideoPlayerController {
  _FakeVideoPlayerController({
    Duration duration = const Duration(seconds: 95),
    Size size = const Size(1280, 720),
    this.failInitialize = false,
  }) : _initDuration = duration,
       _initSize = size,
       super(const VideoPlayerValue.uninitialized());

  final Duration _initDuration;
  final Size _initSize;
  final bool failInitialize;
  bool disposed = false;
  bool looping = false;
  double volume = 1.0;

  @override
  Future<void> initialize() async {
    if (failInitialize) {
      throw StateError('Simulated codec failure');
    }
    value = VideoPlayerValue(
      duration: _initDuration,
      size: _initSize,
      isInitialized: true,
      isPlaying: false,
      isLooping: looping,
      volume: volume,
    );
  }

  @override
  Future<void> play() async {
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    value = value.copyWith(position: position);
  }

  @override
  Future<void> setLooping(bool isLooping) async {
    looping = isLooping;
    value = value.copyWith(isLooping: isLooping);
  }

  @override
  Future<void> setVolume(double v) async {
    volume = v;
    value = value.copyWith(volume: v);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    super.dispose();
  }

  @override
  int get playerId => -1;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Status _statusWithMedia(List<MediaAttachment> media) => Status(
  id: 's_media',
  uri: 'https://example.social/s_media',
  url: 'https://example.social/s_media',
  createdAt: DateTime.utc(2026, 12, 31),
  account: const StatusAccount(
    id: 'u1',
    username: 'alice',
    acct: 'alice@example.social',
    displayName: 'Alice',
  ),
  contentHtml: '<p>Media post</p>',
  mediaAttachments: media,
);

void main() {
  group('MediaTypeResolver', () {
    test(
      'classifyMimeType handles video, audio, image, and playlist MIME types',
      () {
        expect(
          MediaTypeResolver.classifyMimeType('video/mp4; codecs="avc1"'),
          MediaKind.video,
        );
        expect(
          MediaTypeResolver.classifyMimeType('video/webm'),
          MediaKind.video,
        );
        expect(
          MediaTypeResolver.classifyMimeType('audio/mpeg'),
          MediaKind.audio,
        );
        expect(
          MediaTypeResolver.classifyMimeType('audio/ogg; codecs=opus'),
          MediaKind.audio,
        );
        expect(
          MediaTypeResolver.classifyMimeType('application/ogg'),
          MediaKind.audio,
        );
        expect(
          MediaTypeResolver.classifyMimeType('application/vnd.apple.mpegurl'),
          MediaKind.video,
        );
        expect(
          MediaTypeResolver.classifyMimeType('image/webp'),
          MediaKind.image,
        );
        expect(MediaTypeResolver.classifyMimeType('text/html'), isNull);
      },
    );

    test('classifyUrl recognizes video, audio, and image extensions', () {
      expect(
        MediaTypeResolver.classifyUrl('https://cdn.example/clip.mp4?token=1'),
        MediaKind.video,
      );
      expect(
        MediaTypeResolver.classifyUrl('https://cdn.example/movie.WEBM#t=10'),
        MediaKind.video,
      );
      expect(
        MediaTypeResolver.classifyUrl('https://cdn.example/song.mp3'),
        MediaKind.audio,
      );
      expect(
        MediaTypeResolver.classifyUrl('https://cdn.example/track.flac'),
        MediaKind.audio,
      );
      expect(
        MediaTypeResolver.classifyUrl('https://cdn.example/voice.opus'),
        MediaKind.audio,
      );
      expect(
        MediaTypeResolver.classifyUrl('https://cdn.example/photo.jpg?w=800'),
        MediaKind.image,
      );
      expect(
        MediaTypeResolver.classifyUrl('https://cdn.example/media/12345'),
        isNull,
      );
    });

    test(
      'classifyAttachmentSync honors declared type and catches mislabeled URLs',
      () {
        expect(
          MediaTypeResolver.classifyAttachmentSync(
            const MediaAttachment(
              id: '1',
              type: 'video',
              url: 'https://cdn.example/media/999',
            ),
          ),
          MediaKind.video,
        );
        expect(
          MediaTypeResolver.classifyAttachmentSync(
            const MediaAttachment(
              id: '2',
              type: 'gifv',
              url: 'https://cdn.example/loop.mp4',
            ),
          ),
          MediaKind.gifv,
        );
        expect(
          MediaTypeResolver.classifyAttachmentSync(
            const MediaAttachment(
              id: '3',
              type: 'image',
              url: 'https://cdn.example/mislabeled.mp4',
            ),
          ),
          MediaKind.video,
        );
        expect(
          MediaTypeResolver.classifyAttachmentSync(
            const MediaAttachment(
              id: '4',
              type: 'image',
              url: 'https://cdn.example/mislabeled.mp3',
            ),
          ),
          MediaKind.audio,
        );
      },
    );

    test(
      'resolveUrl probes HEAD Content-Type and falls back to Range GET on 405',
      () async {
        var headCount = 0;
        var rangeGetCount = 0;

        final client = MockClient((request) async {
          if (request.url.path == '/video-no-ext') {
            headCount++;
            return http.Response(
              '',
              200,
              headers: {'content-type': 'video/mp4'},
            );
          }
          if (request.url.path == '/audio-no-head') {
            if (request.method == 'HEAD') {
              return http.Response('', 405);
            }
            rangeGetCount++;
            expect(request.headers['Range'], 'bytes=0-0');
            return http.Response(
              '',
              206,
              headers: {'content-type': 'audio/mpeg'},
            );
          }
          return http.Response('', 404);
        });

        final resolver = MediaTypeResolver(client: client, maxCacheEntries: 2);
        addTearDown(resolver.dispose);

        expect(
          await resolver.resolveUrl('https://media.example/video-no-ext'),
          MediaKind.video,
        );
        // Cached on second call: no additional HEAD request.
        expect(
          await resolver.resolveUrl('https://media.example/video-no-ext'),
          MediaKind.video,
        );
        expect(headCount, 1);

        expect(
          await resolver.resolveUrl('https://media.example/audio-no-head'),
          MediaKind.audio,
        );
        expect(rangeGetCount, 1);

        // Eviction when maxCacheEntries is exceeded.
        await resolver.resolveUrl('https://media.example/third');
        expect(
          resolver.cachedKind('https://media.example/video-no-ext'),
          isNull,
        );
      },
    );

    test('formatMediaDuration formats seconds, minutes, and hours', () {
      expect(formatMediaDuration(const Duration(seconds: 5)), '0:05');
      expect(
        formatMediaDuration(const Duration(minutes: 3, seconds: 42)),
        '3:42',
      );
      expect(
        formatMediaDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
    });
  });

  group('Lemmy media classification', () {
    test('statusFromLemmyPostView classifies video and audio post URLs', () {
      final videoStatus = statusFromLemmyPostView({
        'post': {
          'id': 42,
          'name': 'Demo clip',
          'url': 'https://cdn.example/demo.mp4',
          'thumbnail_url': 'https://cdn.example/thumb.jpg',
          'ap_id': 'https://lemmy.world/post/42',
          'published': '2026-12-31T10:00:00Z',
        },
        'creator': {'id': 1, 'name': 'alice'},
        'community': {'name': 'videos'},
        'counts': {'comments': 0, 'score': 1},
      });
      expect(videoStatus.mediaAttachments, hasLength(1));
      expect(videoStatus.mediaAttachments.first.type, 'video');
      expect(
        videoStatus.mediaAttachments.first.url,
        'https://cdn.example/demo.mp4',
      );
      expect(
        videoStatus.mediaAttachments.first.previewUrl,
        'https://cdn.example/thumb.jpg',
      );

      final audioStatus = statusFromLemmyPostView({
        'post': {
          'id': 43,
          'name': 'Podcast episode',
          'url': 'https://cdn.example/ep1.mp3',
          'ap_id': 'https://lemmy.world/post/43',
          'published': '2026-12-31T10:00:00Z',
        },
        'creator': {'id': 1, 'name': 'alice'},
        'community': {'name': 'music'},
        'counts': {'comments': 0, 'score': 1},
      });
      expect(audioStatus.mediaAttachments, hasLength(1));
      expect(audioStatus.mediaAttachments.first.type, 'audio');
      expect(
        audioStatus.mediaAttachments.first.url,
        'https://cdn.example/ep1.mp3',
      );
      expect(audioStatus.mediaAttachments.first.previewUrl, isEmpty);
    });
  });

  group('Feed & viewer media playback widgets', () {
    testWidgets(
      'PostBody renders VIDEO, GIF, and AUDIO badges without image errors',
      (tester) async {
        final status = _statusWithMedia(const [
          MediaAttachment(
            id: 'v1',
            type: 'video',
            url: 'https://cdn.example/clip.mp4',
            previewUrl: '',
          ),
          MediaAttachment(
            id: 'g1',
            type: 'gifv',
            url: 'https://cdn.example/loop.mp4',
            previewUrl: '',
          ),
          MediaAttachment(
            id: 'a1',
            type: 'audio',
            url: 'https://cdn.example/track.mp3',
            previewUrl: '',
            description: 'Ambient track',
          ),
        ]);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildMammothTheme(brightness: Brightness.dark),
            home: Scaffold(
              body: SingleChildScrollView(
                child: PostBody(status: status, sanitizeLinks: true),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('video_attachment_tile_v1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('video_attachment_tile_g1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('audio_attachment_tile_a1')),
          findsOneWidget,
        );
        expect(find.text('VIDEO'), findsOneWidget);
        expect(find.text('GIF'), findsOneWidget);
        expect(find.text('AUDIO'), findsOneWidget);
        expect(find.text('Image unavailable'), findsNothing);
      },
    );

    testWidgets(
      'showImageViewer probes MIME type for extensionless URL and opens audio player',
      (tester) async {
        final fakeController = _FakeVideoPlayerController(
          duration: const Duration(minutes: 2, seconds: 15),
        );
        final client = MockClient((request) async {
          return http.Response(
            '',
            200,
            headers: {'content-type': 'audio/mpeg'},
          );
        });
        final resolver = MediaTypeResolver(client: client);
        addTearDown(resolver.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildMammothTheme(brightness: Brightness.dark),
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showImageViewer(
                    context,
                    attachments: const [
                      MediaAttachment(
                        id: 'extless',
                        type: 'image',
                        url: 'https://cdn.example/stream/9876',
                        previewUrl: '',
                      ),
                    ],
                    mediaResolver: resolver,
                    controllerFactory: (_) => fakeController,
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('audio_player_card')), findsOneWidget);
        expect(find.text('AUDIO'), findsOneWidget);
        expect(find.text('2:15'), findsOneWidget);
        expect(find.text('Image unavailable'), findsNothing);
        expect(fakeController.value.isPlaying, isTrue);

        // Toggle pause and mute.
        await tester.tap(find.byKey(const Key('media_play_pause_button')));
        await tester.pump();
        expect(fakeController.value.isPlaying, isFalse);

        await tester.tap(find.byKey(const Key('media_mute_button')));
        await tester.pump();
        expect(fakeController.volume, 0.0);

        // Closing disposes the controller cleanly.
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
        expect(fakeController.disposed, isTrue);
      },
    );

    testWidgets(
      'MediaPlayerView shows external-player fallback when initialization fails',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildMammothTheme(brightness: Brightness.dark),
            home: Scaffold(
              body: MediaPlayerView(
                url: 'https://cdn.example/movie.mp4',
                kind: MediaKind.video,
                controllerFactory: (_) =>
                    _FakeVideoPlayerController(failInitialize: true),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('media_player_fallback')), findsOneWidget);
        expect(
          find.byKey(const Key('media_open_external_button')),
          findsOneWidget,
        );
        expect(find.text('Open in external player'), findsOneWidget);
      },
    );
  });
}
