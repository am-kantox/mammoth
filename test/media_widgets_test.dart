import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mammoth/models/status.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/post_body.dart';

Status _statusWithMedia(List<MediaAttachment> media) => Status(
  id: 's1',
  uri: 'https://example.social/s1',
  url: 'https://example.social/s1',
  createdAt: DateTime.utc(2026, 1, 1),
  account: const StatusAccount(
    id: 'u1',
    username: 'alice',
    acct: 'alice@example.social',
    displayName: 'Alice',
  ),
  contentHtml: '<p>Check out this image</p>',
  mediaAttachments: media,
);

void main() {
  testWidgets(
    'NetworkImageWithPlaceholder shows explicit Loading text while not yet loaded',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: const Scaffold(
            body: SizedBox(
              width: 300,
              height: 200,
              child: NetworkImageWithPlaceholder(url: ''),
            ),
          ),
        ),
      );

      expect(find.text('⌛ Loading…'), findsOneWidget);
    },
  );

  testWidgets('Clicking ALT badge opens accessible ALT text dialog', (
    tester,
  ) async {
    final status = _statusWithMedia(const [
      MediaAttachment(
        id: 'm1',
        type: 'image',
        url: '',
        previewUrl: '',
        description: 'A woolly mammoth standing on a snowy ridge at sunrise.',
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMammothTheme(brightness: Brightness.dark),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: PostBody(status: status, sanitizeLinks: true),
          ),
        ),
      ),
    );

    expect(find.text('ALT'), findsOneWidget);
    await tester.tap(find.text('ALT'));
    await tester.pumpAndSettle();

    expect(find.text('Image description (ALT)'), findsOneWidget);
    expect(
      find.text('A woolly mammoth standing on a snowy ridge at sunrise.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Image description (ALT)'), findsNothing);
  });

  testWidgets(
    'Tapping image opens enlarged InteractiveViewer lightbox and shows ALT text',
    (tester) async {
      final status = _statusWithMedia(const [
        MediaAttachment(
          id: 'm1',
          type: 'image',
          url: '',
          previewUrl: '',
          description: 'Glacier panorama under northern lights.',
        ),
        MediaAttachment(
          id: 'm2',
          type: 'image',
          url: '',
          previewUrl: '',
          description: 'Second photo caption.',
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: PostBody(status: status, sanitizeLinks: true),
            ),
          ),
        ),
      );

      // Tap center of first image tile (not the bottom-left ALT button).
      await tester.tap(find.byType(NetworkImageWithPlaceholder).first);
      await tester.pumpAndSettle();

      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);
      expect(
        find.text('Glacier panorama under northern lights.'),
        findsOneWidget,
      );

      // Toggle ALT bar off and back on.
      await tester.tap(find.text('Hide ALT'));
      await tester.pumpAndSettle();
      expect(
        find.text('Glacier panorama under northern lights.'),
        findsNothing,
      );

      await tester.tap(find.text('Show ALT'));
      await tester.pumpAndSettle();
      expect(
        find.text('Glacier panorama under northern lights.'),
        findsOneWidget,
      );

      // Navigate to second image.
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.text('Second photo caption.'), findsOneWidget);

      // Close lightbox.
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);
    },
  );

  testWidgets(
    'Failed images shrink placeholder to minimal height (and 0 height when hideOnError)',
    (tester) async {
      final status = _statusWithMedia(const [
        MediaAttachment(
          id: 'm_broken',
          type: 'image',
          url: 'https://invalid.example/broken.jpg',
          previewUrl: 'https://invalid.example/broken.jpg',
          description: 'A broken image with ALT text.',
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PostBody(status: status, sanitizeLinks: true),
                  const NetworkImageWithPlaceholder(
                    key: Key('hidden_on_error_img'),
                    url: 'https://invalid.example/card.jpg',
                    aspectRatio: 16 / 9,
                    hideOnError: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // In Flutter's test HTTP environment, async disk cache probe runs on the
      // dart:io pool before the mocked HTTP 400 response triggers errorBuilder.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Image unavailable'), findsOneWidget);
      // Previously 360 / (16/9) = 202.5px tall; now compact minimal height.
      final errorRowBox = tester.getSize(
        find
            .ancestor(
              of: find.text('Image unavailable'),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(errorRowBox.height, lessThan(48));

      // ALT badge remains accessible even when the image failed to load.
      expect(find.text('ALT'), findsOneWidget);

      // hideOnError collapses completely to 0 height (no 16:9 blank gap).
      final hiddenSize = tester.getSize(
        find.byKey(const Key('hidden_on_error_img')),
      );
      expect(hiddenSize.height, equals(0));
    },
  );
}
