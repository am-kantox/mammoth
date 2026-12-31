import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mammoth/models/account.dart';
import 'package:mammoth/screens/compose_screen.dart';
import 'package:mammoth/services/mastodon_client.dart';
import 'package:mammoth/theme/mammoth_theme.dart';

import 'helpers/fixtures.dart';

void main() {
  setUp(() {
    MastodonClient.clearMaxStatusCharactersCache();
  });

  group('MastodonClient.fetchMaxStatusCharacters', () {
    test('reads configuration.statuses.max_characters from /api/v2/instance and caches it', () async {
      var hits = 0;
      final client = MastodonClient(
        instanceUrl: 'https://v2.example',
        httpClient: MockClient((req) async {
          hits++;
          if (req.url.path == '/api/v2/instance') {
            return http.Response(
              jsonEncode({
                'configuration': {
                  'statuses': {'max_characters': 1000},
                },
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );
      addTearDown(client.close);

      expect(await client.fetchMaxStatusCharacters(), 1000);
      expect(await client.fetchMaxStatusCharacters(), 1000);
      expect(hits, 1);
    });

    test(
      'falls back to /api/v1/instance max_toot_chars when v2 returns 404',
      () async {
        final client = MastodonClient(
          instanceUrl: 'https://v1.example',
          httpClient: MockClient((req) async {
            if (req.url.path == '/api/v2/instance') {
              return http.Response('Not Found', 404);
            }
            if (req.url.path == '/api/v1/instance') {
              return http.Response(jsonEncode({'max_toot_chars': 5000}), 200);
            }
            return http.Response('{}', 404);
          }),
        );
        addTearDown(client.close);

        expect(await client.fetchMaxStatusCharacters(), 5000);
      },
    );

    test('returns null when both endpoints fail', () async {
      final client = MastodonClient(
        instanceUrl: 'https://offline.example',
        httpClient: MockClient((_) async => http.Response('err', 500)),
      );
      addTearDown(client.close);

      expect(await client.fetchMaxStatusCharacters(), isNull);
    });
  });

  group('ComposeScreen character counter and limit enforcement', () {
    testWidgets(
      'fetches server limit, shows live counter, and blocks typing past the limit',
      (tester) async {
        const account = Account(
          id: 'acct_1',
          kind: ServerKind.mastodon,
          instanceUrl: 'https://short.example',
          username: 'alice',
          displayName: 'Alice',
          acct: 'alice@short.example',
          accessToken: 'tok',
        );
        final appState = await testAppState(accounts: const [account]);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildMammothTheme(brightness: Brightness.dark),
            home: ComposeScreen(
              appState: appState,
              account: account,
              clientFactory: (acc) => MastodonClient(
                instanceUrl: acc.instanceUrl,
                accessToken: acc.accessToken,
                httpClient: MockClient((req) async {
                  if (req.url.path == '/api/v2/instance') {
                    return http.Response(
                      jsonEncode({
                        'configuration': {
                          'statuses': {'max_characters': 12},
                        },
                      }),
                      200,
                    );
                  }
                  return http.Response('{}', 404);
                }),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('compose_char_counter')), findsOneWidget);
        expect(find.text('0/12'), findsOneWidget);

        final textFieldFinder = find.byKey(const Key('compose_text_field'));
        await tester.enterText(textFieldFinder, 'Hello');
        await tester.pump();
        expect(find.text('5/12'), findsOneWidget);

        // Attempt to enter 20 characters; formatter must cap at 12.
        await tester.enterText(textFieldFinder, '12345678901234567890');
        await tester.pump();

        final tf = tester.widget<TextField>(textFieldFinder);
        expect(tf.controller!.text, '123456789012');
        expect(find.text('12/12'), findsOneWidget);
      },
    );

    testWidgets(
      'updates character limit when switching accounts via Posting as dropdown',
      (tester) async {
        const accA = Account(
          id: 'acct_a',
          kind: ServerKind.mastodon,
          instanceUrl: 'https://a.example',
          username: 'alice',
          displayName: 'Alice',
          acct: 'alice@a.example',
          accessToken: 'tok_a',
        );
        const accB = Account(
          id: 'acct_b',
          kind: ServerKind.mastodon,
          instanceUrl: 'https://b.example',
          username: 'bob',
          displayName: 'Bob',
          acct: 'bob@b.example',
          accessToken: 'tok_b',
        );
        final appState = await testAppState(accounts: const [accA, accB]);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildMammothTheme(brightness: Brightness.dark),
            home: ComposeScreen(
              appState: appState,
              account: accA,
              clientFactory: (acc) => MastodonClient(
                instanceUrl: acc.instanceUrl,
                accessToken: acc.accessToken,
                httpClient: MockClient((req) async {
                  if (req.url.path == '/api/v2/instance') {
                    final limit = acc.id == 'acct_a' ? 500 : 2000;
                    return http.Response(
                      jsonEncode({
                        'configuration': {
                          'statuses': {'max_characters': limit},
                        },
                      }),
                      200,
                    );
                  }
                  return http.Response('{}', 404);
                }),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('0/500'), findsOneWidget);

        await tester.tap(find.byKey(const Key('compose_account_dropdown')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('compose_account_option_acct_b')).last,
        );
        await tester.pumpAndSettle();

        expect(find.text('0/2000'), findsOneWidget);
      },
    );
  });
}
