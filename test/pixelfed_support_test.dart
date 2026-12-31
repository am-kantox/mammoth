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
import 'package:mammoth/services/mastodon_client.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/post_body.dart';

void main() {
  test('Pixelfed preset is registered and Account.software round-trips', () {
    expect(kPresetInstances.any((p) => p.host == 'pixelfed.social'), isTrue);

    const acct = Account(
      id: 'mastodon:alice@pixelfed.social',
      kind: ServerKind.mastodon,
      instanceUrl: 'https://pixelfed.social',
      username: 'alice',
      acct: 'alice@pixelfed.social',
      displayName: 'Alice',
      accessToken: 'tok',
      software: 'pixelfed',
    );
    expect(acct.isPixelfed, isTrue);

    final restored = Account.fromJson(acct.toJson());
    expect(restored.software, 'pixelfed');
    expect(restored.isPixelfed, isTrue);
  });

  test('MastodonClient.detectServerSoftware identifies Pixelfed and other Fediverse servers', () async {
    Future<String> detect(String version) async {
      final client = MastodonClient(
        instanceUrl: 'https://pixelfed.social',
        httpClient: MockClient(
          (_) async => http.Response(jsonEncode({'version': version}), 200),
        ),
      );
      try {
        return await client.detectServerSoftware();
      } finally {
        client.close();
      }
    }

    expect(
      await detect('3.5.3 (compatible; Pixelfed 0.16.0-beta.2)'),
      'pixelfed',
    );
    expect(
      await detect('0.17.0 (compatible; GoToSocial 0.17.0)'),
      'gotosocial',
    );
    expect(await detect('2.7.2 (compatible; Akkoma 3.13.0)'), 'akkoma');
    expect(await detect('4.5.0'), 'mastodon');
  });

  test('MastodonClient.registerApp falls back to Pixelfed scopes when push scope is rejected', () async {
    final requestedScopes = <String>[];
    String? tokenScope;

    final client = MastodonClient(
      instanceUrl: 'https://pixelfed.social',
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/v1/apps') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final scope = body['scopes'] as String;
          requestedScopes.add(scope);
          if (scope.contains('push')) {
            return http.Response('{"error":"Invalid scope"}', 422);
          }
          return http.Response(
            jsonEncode({'client_id': 'cid_1', 'client_secret': 'csec_1'}),
            200,
          );
        }
        if (request.url.path == '/oauth/token') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          tokenScope = body['scope'] as String?;
          return http.Response(jsonEncode({'access_token': 'pf_tok'}), 200);
        }
        return http.Response('{}', 404);
      }),
    );

    final app = await client.registerApp();
    expect(requestedScopes, [
      MastodonClient.defaultScopes,
      MastodonClient.pixelfedScopes,
    ]);
    expect(app.scopes, MastodonClient.pixelfedScopes);

    final authUri = client.buildAuthorizeUri(app);
    expect(authUri.queryParameters['scope'], MastodonClient.pixelfedScopes);

    final tok = await client.exchangeAuthorizationCode(app: app, code: 'abc');
    expect(tok, 'pf_tok');
    expect(tokenScope, MastodonClient.pixelfedScopes);
    client.close();
  });

  test('MastodonClient.uploadMedia falls back from /api/v2/media to /api/v1/media for Pixelfed', () async {
    final paths = <String>[];
    final client = MastodonClient(
      instanceUrl: 'https://pixelfed.social',
      accessToken: 'tok',
      httpClient: MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path == '/api/v2/media') {
          return http.Response('{"error":"Not found"}', 404);
        }
        if (request.url.path == '/api/v1/media') {
          return http.Response(
            jsonEncode({
              'id': 'm_pf_1',
              'type': 'image',
              'url': 'https://pixelfed.social/storage/m/1.jpg',
              'preview_url': 'https://pixelfed.social/storage/m/1_thumb.jpg',
              'description': 'Sunset',
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );

    final uploaded = await client.uploadMedia(
      bytes: Uint8List.fromList([1, 2, 3, 4]),
      filename: 'sunset.jpg',
      description: 'Sunset',
      stripExif: false,
    );
    expect(paths, ['/api/v2/media', '/api/v1/media']);
    expect(uploaded.id, 'm_pf_1');
    expect(uploaded.description, 'Sunset');
    client.close();
  });

  testWidgets('ComposeScreen requires a photo for top-level Pixelfed posts', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final appState = AppState();
    await appState.init();

    const pixelfedAccount = Account(
      id: 'mastodon:alice@pixelfed.social',
      kind: ServerKind.mastodon,
      instanceUrl: 'https://pixelfed.social',
      username: 'alice',
      acct: 'alice@pixelfed.social',
      displayName: 'Alice',
      accessToken: 'tok',
      software: 'pixelfed',
    );
    await appState.addOrUpdateAccount(pixelfedAccount);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMammothTheme(brightness: Brightness.dark),
        home: ComposeScreen(appState: appState, account: pixelfedAccount),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('compose_pixelfed_photo_hint')),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField).first, 'Text only caption');
    await tester.tap(find.byType(FilledButton).first);
    await tester.pumpAndSettle();

    expect(
      find.text('Pixelfed posts require at least one photo attachment.'),
      findsWidgets,
    );
  });

  testWidgets('PostBody renders swipeable MediaCarousel for 5+ photo albums', (
    tester,
  ) async {
    final status = Status(
      id: 'pf_1',
      uri: 'https://pixelfed.social/p/alice/1',
      url: 'https://pixelfed.social/p/alice/1',
      account: const StatusAccount(
        id: 'u1',
        username: 'alice',
        acct: 'alice@pixelfed.social',
        displayName: 'Alice',
      ),
      contentHtml: '<p>Weekend trip album!</p>',
      createdAt: DateTime.utc(2026, 6, 1),
      mediaAttachments: [
        for (var i = 1; i <= 6; i++)
          MediaAttachment(
            id: 'img_$i',
            type: 'image',
            url: 'https://pixelfed.social/media/$i.jpg',
            previewUrl: '',
            description: 'Photo #$i',
          ),
      ],
    );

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
    await tester.pump();

    expect(find.byKey(const Key('media_carousel')), findsOneWidget);
    expect(find.text('1 / 6'), findsOneWidget);

    await tester.tap(find.byKey(const Key('media_carousel_next')));
    await tester.pumpAndSettle();
    expect(find.text('2 / 6'), findsOneWidget);
  });
}
