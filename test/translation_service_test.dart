import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/feed_thread_group.dart';
import 'package:mammoth/models/settings.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/services/mastodon_client.dart';
import 'package:mammoth/services/translation_service.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/feed_thread_card.dart';
import 'package:mammoth/widgets/translation_panel.dart';

Status _makeStatus({String id = 's1', String? language = 'en'}) => Status(
  id: id,
  uri: 'https://mastodon.social/@alice/$id',
  url: 'https://mastodon.social/@alice/$id',
  account: const StatusAccount(
    id: 'u1',
    username: 'alice',
    acct: 'alice@mastodon.social',
    displayName: 'Alice',
  ),
  contentHtml: '<p>Hello world from the Fediverse!</p>',
  createdAt: DateTime.utc(2026, 6, 1),
  language: language,
);

void main() {
  test('TranslationService translates local-first via LibreTranslate and caches by (status, lang)', () async {
    var calls = 0;
    final service = TranslationService(
      httpClientFactory: () => MockClient((request) async {
        calls++;
        expect(request.url.toString(), 'http://127.0.0.1:5000/translate');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final target = body['target'] as String;
        return http.Response(
          jsonEncode({
            'translatedText': target == 'de'
                ? 'Hallo Welt aus dem Fediverse!'
                : 'Hola món des del Fediverse!',
            'detectedLanguage': {'language': 'en'},
          }),
          200,
        );
      }),
    );

    final status = _makeStatus(language: 'en');
    const settings = SpartanSettings(
      translationMode: TranslationMode.localFirst,
      translationTargetLanguage: 'en',
      localTranslationEndpoint: 'http://127.0.0.1:5000',
    );

    // Translate into German even though original is English.
    final de = await service.translateStatus(
      status: status,
      targetLang: 'de',
      settings: settings,
    );
    expect(de?.translatedText, 'Hallo Welt aus dem Fediverse!');
    expect(de?.isLocal, isTrue);
    expect(calls, 1);

    // Second request for German hits cache (no extra HTTP call).
    final deCached = await service.translateStatus(
      status: status,
      targetLang: 'de',
      settings: settings,
    );
    expect(deCached?.translatedText, 'Hallo Welt aus dem Fediverse!');
    expect(calls, 1);

    // Translating same toot to Catalan hits local engine with target=ca.
    final ca = await service.translateStatus(
      status: status,
      targetLang: 'ca',
      settings: settings,
    );
    expect(ca?.translatedText, 'Hola món des del Fediverse!');
    expect(calls, 2);
  });

  test('TranslationService falls back to Mastodon instance API when local engine is unreachable in localFirst mode', () async {
    const account = Account(
      id: 'mastodon:me@mastodon.social',
      kind: ServerKind.mastodon,
      instanceUrl: 'https://mastodon.social',
      username: 'me',
      acct: 'me@mastodon.social',
      displayName: 'Me',
      accessToken: 'tok',
      isReadOnly: false,
    );

    final service = TranslationService(
      httpClientFactory: () =>
          MockClient((_) async => http.Response('Connection refused', 503)),
      mastodonClientFactory: (acct) => MastodonClient(
        instanceUrl: acct.instanceUrl,
        accessToken: acct.accessToken,
        httpClient: MockClient((request) async {
          expect(request.url.path, '/api/v1/statuses/s1/translate');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['lang'], 'es');
          return http.Response(
            jsonEncode({
              'content': '<p>¡Hola mundo desde el Fediverso!</p>',
              'detected_source_language': 'en',
              'provider': 'DeepL',
            }),
            200,
          );
        }),
      ),
    );

    final result = await service.translateStatus(
      status: _makeStatus(language: 'en'),
      targetLang: 'es',
      settings: const SpartanSettings(
        translationMode: TranslationMode.localFirst,
      ),
      account: account,
    );

    expect(result, isNotNull);
    expect(result!.isLocal, isFalse);
    expect(result.isHtml, isTrue);
    expect(result.provider, 'DeepL');
    expect(result.translatedText, contains('¡Hola mundo'));
  });

  testWidgets(
    'Translate button appears even on default-language toots and allows choosing any language',
    (tester) async {
      final status = _makeStatus(language: 'en');
      final group = buildFeedThreadGroups(
        statuses: [status],
        contextsByStatusId: const {},
      ).first;

      final service = TranslationService(
        httpClientFactory: () => MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final target = body['target'] as String;
          return http.Response(
            jsonEncode({'translatedText': 'Translated($target): Hello world!'}),
            200,
          );
        }),
      );

      const settings = SpartanSettings(
        translationMode: TranslationMode.localOnly,
        translationTargetLanguage: 'en',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (context) => FeedThreadCard(
                group: group,
                sanitizeLinks: true,
                onOpenThread: (_) {},
                translationService: service,
                onTranslate: (s) => service.translateStatus(
                  status: s,
                  targetLang: settings.translationTargetLanguage,
                  settings: settings,
                ),
                onTranslatePickLanguage: (s) async {
                  final picked = await showTranslationLanguagePicker(context);
                  if (picked != null) {
                    await service.translateStatus(
                      status: s,
                      targetLang: picked,
                      settings: settings,
                    );
                  }
                },
              ),
            ),
          ),
        ),
      );

      // Translate button is visible even when toot language == default language.
      final translateBtn = find.byKey(const Key('translate_button_s1'));
      expect(translateBtn, findsOneWidget);

      // Tap translate -> translates to default language (en).
      await tester.tap(translateBtn);
      await tester.pumpAndSettle();
      expect(find.text('Translated(en): Hello world!'), findsOneWidget);

      // Tap the target language header to switch to Russian.
      await tester.tap(find.text('Translated to English'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('translate_lang_ru')));
      await tester.pumpAndSettle();

      expect(find.text('Translated(ru): Hello world!'), findsOneWidget);

      // Tap Original to dismiss translation.
      await tester.tap(find.text('Original'));
      await tester.pumpAndSettle();
      expect(find.text('Translated(ru): Hello world!'), findsNothing);
    },
  );

  test('MastodonClient.translateStatus falls back to form-urlencoded and TranslationService falls back across accounts', () async {
    const primaryAccount = Account(
      id: 'mastodon:me@disabled.example',
      kind: ServerKind.mastodon,
      instanceUrl: 'https://disabled.example',
      username: 'me',
      acct: 'me@disabled.example',
      displayName: 'Me',
      accessToken: 'tok1',
      isReadOnly: false,
    );
    const secondaryAccount = Account(
      id: 'mastodon:me@mastodon.social',
      kind: ServerKind.mastodon,
      instanceUrl: 'https://mastodon.social',
      username: 'me',
      acct: 'me@mastodon.social',
      displayName: 'Me2',
      accessToken: 'tok2',
      isReadOnly: false,
    );

    var formRetryHit = false;
    final service = TranslationService(
      mastodonClientFactory: (acct) {
        if (acct.id == primaryAccount.id) {
          return MastodonClient(
            instanceUrl: acct.instanceUrl,
            accessToken: acct.accessToken,
            httpClient: MockClient(
              (_) async => http.Response('{"error":"Not enabled"}', 503),
            ),
          );
        }
        return MastodonClient(
          instanceUrl: acct.instanceUrl,
          accessToken: acct.accessToken,
          httpClient: MockClient((request) async {
            if (request.url.path == '/api/v2/search') {
              return http.Response(
                jsonEncode({
                  'accounts': [],
                  'hashtags': [],
                  'statuses': [
                    {
                      'id': 'remote_99',
                      'uri': 'https://mastodon.social/@alice/s1',
                      'url': 'https://mastodon.social/@alice/s1',
                      'created_at': '2026-06-01T00:00:00Z',
                      'content': '<p>Hello world from the Fediverse!</p>',
                      'account': {
                        'id': 'u1',
                        'username': 'alice',
                        'acct': 'alice@mastodon.social',
                        'display_name': 'Alice',
                      },
                    },
                  ],
                }),
                200,
              );
            }
            if (request.url.path == '/api/v1/statuses/remote_99/translate') {
              final ct = request.headers['content-type'] ?? '';
              if (ct.contains('application/json')) {
                return http.Response('{"error":"Unsupported"}', 422);
              }
              formRetryHit = true;
              expect(request.bodyFields['lang'], 'ru');
              return http.Response(
                jsonEncode({
                  'content': '<p>Привет мир из Федиверса!</p>',
                  'detected_source_language': 'en',
                  'provider': 'DeepL',
                }),
                200,
                headers: const {
                  'content-type': 'application/json; charset=utf-8',
                },
              );
            }
            return http.Response('{}', 404);
          }),
        );
      },
    );

    final result = await service.translateStatus(
      status: _makeStatus(language: 'en'),
      targetLang: 'ru',
      settings: const SpartanSettings(
        translationMode: TranslationMode.instance,
      ),
      account: primaryAccount,
      fallbackAccounts: const [primaryAccount, secondaryAccount],
    );

    expect(formRetryHit, isTrue);
    expect(result, isNotNull);
    expect(result!.translatedText, contains('Привет мир'));
    expect(result.provider, 'DeepL');
  });

  test('TranslationService bounds its cache instead of growing for the whole session', () async {
    var calls = 0;
    final service = TranslationService(
      httpClientFactory: () => MockClient((request) async {
        calls++;
        return http.Response(
          jsonEncode({'translatedText': 'translated $calls'}),
          200,
        );
      }),
    );

    const settings = SpartanSettings(
      translationMode: TranslationMode.localOnly,
      localTranslationEndpoint: 'http://127.0.0.1:5000',
    );

    // Translate more distinct statuses than the cache can hold.
    final total = TranslationService.maxCachedTranslations + 25;
    for (var i = 0; i < total; i++) {
      await service.translateStatus(
        status: _makeStatus(id: 'status_$i'),
        targetLang: 'de',
        settings: settings,
      );
    }
    expect(calls, total);

    // The oldest entries were evicted, so re-translating them hits the network
    // again rather than returning a stale cached value.
    final before = calls;
    await service.translateStatus(
      status: _makeStatus(id: 'status_0'),
      targetLang: 'de',
      settings: settings,
    );
    expect(calls, before + 1);

    // The most recent entry is still cached.
    final beforeRecent = calls;
    await service.translateStatus(
      status: _makeStatus(id: 'status_${total - 1}'),
      targetLang: 'de',
      settings: settings,
    );
    expect(calls, beforeRecent);
  });
}
