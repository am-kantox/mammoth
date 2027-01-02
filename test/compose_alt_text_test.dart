import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/screens/compose_screen.dart';
import 'package:mammoth/services/clipboard_image_service.dart';
import 'package:mammoth/services/mastodon_client.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';

const _testAccount = Account(
  id: 'mastodon:alice@mastodon.social',
  kind: ServerKind.mastodon,
  instanceUrl: 'https://mastodon.social',
  username: 'alice',
  acct: 'alice@mastodon.social',
  displayName: 'Alice',
  accessToken: 'tok',
);

/// Minimal 1x1 PNG bytes.
final _tinyPng = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // PNG sig
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, // IHDR
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, // IDAT
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, // IEND
  0x42, 0x60, 0x82,
]);

void main() {
  testWidgets(
    'ComposeScreen lets user enter ALT text for attached image and uploads it as description',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();
      await appState.addOrUpdateAccount(_testAccount);

      String? uploadedMultipartBody;
      Map<String, dynamic>? postedStatusBody;

      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v2/instance') {
          return http.Response(
            jsonEncode({
              'configuration': {
                'statuses': {'max_characters': 500},
              },
            }),
            200,
          );
        }
        if (request.url.path == '/api/v2/media') {
          uploadedMultipartBody = utf8.decode(
            request.bodyBytes,
            allowMalformed: true,
          );
          return http.Response(
            jsonEncode({
              'id': 'media_42',
              'type': 'image',
              'url': 'https://cdn.example/photo.png',
              'preview_url': 'https://cdn.example/photo_preview.png',
              'description': 'A snowy mountain at sunrise',
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/statuses' &&
            request.method == 'POST') {
          postedStatusBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'id': '999',
              'uri': 'https://mastodon.social/@alice/999',
              'url': 'https://mastodon.social/@alice/999',
              'created_at': '2027-01-02T12:00:00Z',
              'content': '<p>Look at this view</p>',
              'account': {
                'id': '1',
                'username': 'alice',
                'acct': 'alice@mastodon.social',
                'display_name': 'Alice',
              },
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: ComposeScreen(
            appState: appState,
            clientFactory: (acct) => MastodonClient(
              instanceUrl: acct.instanceUrl,
              accessToken: acct.accessToken,
              httpClient: mockHttp,
            ),
            readClipboardImage: () async =>
                ClipboardImage(bytes: _tinyPng, filename: 'mountain.png'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Attach image via clipboard paste.
      await tester.tap(find.byKey(const Key('compose_paste_image')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('compose_photo_0')), findsOneWidget);
      expect(find.text('+ ALT'), findsOneWidget);

      // Open ALT text editor sheet and enter description.
      await tester.tap(find.byKey(const Key('compose_photo_alt_0')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('compose_alt_text_input')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('compose_alt_text_input')),
        'A snowy mountain at sunrise',
      );
      await tester.tap(find.byKey(const Key('compose_alt_text_save')));
      await tester.pumpAndSettle();

      expect(find.text('ALT ✓'), findsOneWidget);
      expect(find.text('ALT: A snowy mountain at sunrise'), findsOneWidget);

      // Publish post and verify multipart upload carried the description.
      await tester.tap(find.byKey(const Key('compose_submit_button')));
      await tester.pumpAndSettle();

      expect(uploadedMultipartBody, isNotNull);
      expect(uploadedMultipartBody, contains('name="description"'));
      expect(uploadedMultipartBody, contains('A snowy mountain at sunrise'));
      expect(postedStatusBody?['media_ids'], ['media_42']);
    },
  );

  testWidgets(
    'ComposeScreen edit mode allows updating ALT text on existing attachments via media_attributes',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();
      await appState.addOrUpdateAccount(_testAccount);

      Map<String, dynamic>? putBody;

      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v2/instance') {
          return http.Response(
            jsonEncode({
              'configuration': {
                'statuses': {'max_characters': 500},
              },
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/statuses/s_1/source') {
          return http.Response(
            jsonEncode({
              'id': 's_1',
              'text': 'Original caption',
              'spoiler_text': '',
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/statuses/s_1' &&
            request.method == 'PUT') {
          putBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'id': 's_1',
              'uri': 'https://mastodon.social/@alice/s_1',
              'url': 'https://mastodon.social/@alice/s_1',
              'created_at': '2027-01-02T12:00:00Z',
              'content': '<p>Original caption</p>',
              'account': {
                'id': '1',
                'username': 'alice',
                'acct': 'alice@mastodon.social',
                'display_name': 'Alice',
              },
              'media_attachments': [
                {
                  'id': 'm_existing',
                  'type': 'image',
                  'url': 'https://cdn.example/cat.png',
                  'preview_url': '',
                  'description': 'Sleeping ginger cat on a keyboard',
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      });

      final editStatus = Status(
        id: 's_1',
        uri: 'https://mastodon.social/@alice/s_1',
        url: 'https://mastodon.social/@alice/s_1',
        account: const StatusAccount(
          id: '1',
          username: 'alice',
          acct: 'alice@mastodon.social',
          displayName: 'Alice',
        ),
        contentHtml: '<p>Original caption</p>',
        createdAt: DateTime.utc(2027, 1, 2, 12),
        mediaAttachments: const [
          MediaAttachment(
            id: 'm_existing',
            type: 'image',
            url: '',
            previewUrl: '',
            description: 'Old cat alt',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: ComposeScreen(
            appState: appState,
            editStatus: editStatus,
            clientFactory: (acct) => MastodonClient(
              instanceUrl: acct.instanceUrl,
              accessToken: acct.accessToken,
              httpClient: mockHttp,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ALT ✓'), findsOneWidget);
      await tester.tap(find.byKey(const Key('compose_existing_media_alt_0')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('compose_alt_text_input')),
        'Sleeping ginger cat on a keyboard',
      );
      await tester.tap(find.byKey(const Key('compose_alt_text_save')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(putBody?['media_ids'], ['m_existing']);
      expect(putBody?['media_attributes'], [
        {
          'id': 'm_existing',
          'description': 'Sleeping ginger cat on a keyboard',
        },
      ]);
    },
  );
}
