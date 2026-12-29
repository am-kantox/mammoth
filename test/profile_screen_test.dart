import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/feed_thread_group.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/screens/profile_screen.dart';
import 'package:mammoth/services/amic_client.dart';
import 'package:mammoth/services/mastodon_client.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/feed_thread_card.dart';

void main() {
  testWidgets(
    'Tapping avatar or nickname on FeedThreadCard invokes onOpenProfile',
    (tester) async {
      const author = StatusAccount(
        id: '42',
        username: 'ada',
        acct: 'ada@mastodon.social',
        displayName: 'Ada Lovelace',
      );
      final status = Status(
        id: 's1',
        uri: 'https://mastodon.social/@ada/1',
        url: 'https://mastodon.social/@ada/1',
        account: author,
        contentHtml: '<p>Analytical Engine notes</p>',
        createdAt: DateTime.utc(2026, 1, 1),
      );
      final group = buildFeedThreadGroups(
        statuses: [status],
        contextsByStatusId: const {},
      ).first;

      StatusAccount? opened;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: Scaffold(
            body: FeedThreadCard(
              group: group,
              sanitizeLinks: true,
              onOpenThread: (_) {},
              onOpenProfile: (acct) => opened = acct,
            ),
          ),
        ),
      );

      await tester.tap(find.text('Ada Lovelace'));
      await tester.pump();
      expect(opened?.id, '42');
      expect(opened?.acct, 'ada@mastodon.social');
    },
  );

  testWidgets('ProfileScreen loads profile, posts, and toggles follow', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final appState = AppState();
    await appState.init();

    const viewer = Account(
      id: 'mastodon:me@mastodon.social',
      kind: ServerKind.mastodon,
      instanceUrl: 'https://mastodon.social',
      username: 'me',
      acct: 'me@mastodon.social',
      displayName: 'Me',
      accessToken: 'token-123',
      isReadOnly: false,
    );
    await appState.addOrUpdateAccount(viewer);

    var following = false;
    final mockHttp = MockClient((request) async {
      final path = request.url.path;
      if (path == '/api/v1/accounts/42') {
        return http.Response(
          jsonEncode({
            'id': '42',
            'username': 'ada',
            'acct': 'ada@mastodon.social',
            'display_name': 'Ada Lovelace',
            'url': 'https://mastodon.social/@ada',
            'note': '<p>Mathematician &amp; first programmer.</p>',
            'followers_count': 1843,
            'following_count': 12,
            'statuses_count': 77,
            'fields': [
              {'name': 'Engine', 'value': 'Analytical'},
            ],
          }),
          200,
        );
      }
      if (path == '/api/v1/accounts/relationships') {
        return http.Response(
          jsonEncode([
            {'id': '42', 'following': following, 'followed_by': true},
          ]),
          200,
        );
      }
      if (path == '/api/v1/accounts/42/follow') {
        following = true;
        return http.Response(
          jsonEncode({'id': '42', 'following': true, 'followed_by': true}),
          200,
        );
      }
      if (path == '/api/v1/accounts/42/unfollow') {
        following = false;
        return http.Response(
          jsonEncode({'id': '42', 'following': false, 'followed_by': true}),
          200,
        );
      }
      if (path == '/api/v1/accounts/42/statuses') {
        return http.Response(
          jsonEncode([
            {
              'id': 'p1',
              'uri': 'https://mastodon.social/@ada/p1',
              'url': 'https://mastodon.social/@ada/p1',
              'created_at': '2026-01-01T12:00:00Z',
              'content': '<p>Hello from profile timeline!</p>',
              'account': {
                'id': '42',
                'username': 'ada',
                'acct': 'ada@mastodon.social',
                'display_name': 'Ada Lovelace',
              },
            },
          ]),
          200,
        );
      }
      return http.Response('Not found: $path', 404);
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMammothTheme(brightness: Brightness.dark),
        home: ProfileScreen(
          appState: appState,
          viewerAccount: viewer,
          initialAccount: const StatusAccount(
            id: '42',
            username: 'ada',
            acct: 'ada@mastodon.social',
            displayName: 'Ada Lovelace',
          ),
          clientFactory: (account) => MastodonClient(
            instanceUrl: account.instanceUrl,
            accessToken: account.accessToken,
            httpClient: mockHttp,
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Ada Lovelace'), findsWidgets);
    expect(find.text('@ada@mastodon.social'), findsWidgets);
    expect(find.text('1843'), findsOneWidget);
    expect(find.text('Follows you'), findsOneWidget);
    expect(find.text('Engine'), findsOneWidget);
    expect(find.text('Follow'), findsOneWidget);
    expect(find.textContaining('Hello from profile timeline!'), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile_follow_button')));
    await tester.pumpAndSettle();
    expect(find.text('Following'), findsWidgets);
  });

  testWidgets(
    'ProfileScreen displays and edits user notes across all connected servers including Amic',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();

      const mastoPrimary = Account(
        id: 'mastodon:me@mastodon.social',
        kind: ServerKind.mastodon,
        instanceUrl: 'https://mastodon.social',
        username: 'me',
        acct: 'me@mastodon.social',
        displayName: 'Me',
        accessToken: 'tok-primary',
        isReadOnly: false,
      );
      const mastoSecondary = Account(
        id: 'mastodon:sec@infosec.exchange',
        kind: ServerKind.mastodon,
        instanceUrl: 'https://infosec.exchange',
        username: 'sec',
        acct: 'sec@infosec.exchange',
        displayName: 'Sec',
        accessToken: 'tok-secondary',
        isReadOnly: false,
      );
      const amicAccount = Account(
        id: 'amic:me@amic.oeditus.com',
        kind: ServerKind.amic,
        instanceUrl: 'https://amic.oeditus.com',
        username: 'me',
        acct: '@me@amic.oeditus.com',
        displayName: 'Me (Amic)',
        sessionCookie: 'amic_session=abc',
        csrfToken: 'csrf_123',
        isReadOnly: false,
      );

      await appState.addOrUpdateAccount(mastoPrimary, setActive: true);
      await appState.addOrUpdateAccount(mastoSecondary, setActive: false);
      await appState.addOrUpdateAccount(amicAccount, setActive: false);

      var primaryNote = 'Primary Mastodon note';
      const secondaryNote = 'Infosec server note';
      var amicNote = 'Curated on Amic';

      final primaryHttp = MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/v1/accounts/42') {
          return http.Response(
            jsonEncode({
              'id': '42',
              'username': 'ada',
              'acct': 'ada',
              'display_name': 'Ada Lovelace',
              'url': 'https://mastodon.social/@ada',
              'note': '<p>Mathematician</p>',
              'followers_count': 100,
              'following_count': 10,
              'statuses_count': 5,
            }),
            200,
          );
        }
        if (path == '/api/v1/accounts/relationships') {
          return http.Response(
            jsonEncode([
              {'id': '42', 'following': true, 'note': primaryNote},
            ]),
            200,
          );
        }
        if (path == '/api/v1/accounts/42/note') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          primaryNote = body['comment'] as String;
          return http.Response(
            jsonEncode({'id': '42', 'following': true, 'note': primaryNote}),
            200,
          );
        }
        if (path == '/api/v1/accounts/42/statuses') {
          return http.Response(jsonEncode([]), 200);
        }
        return http.Response('Not found: $path', 404);
      });

      final secondaryHttp = MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/v1/accounts/lookup') {
          expect(request.url.queryParameters['acct'], 'ada@mastodon.social');
          return http.Response(
            jsonEncode({
              'id': '9001',
              'username': 'ada',
              'acct': 'ada@mastodon.social',
              'display_name': 'Ada Lovelace',
              'url': 'https://mastodon.social/@ada',
            }),
            200,
          );
        }
        if (path == '/api/v1/accounts/relationships') {
          return http.Response(
            jsonEncode([
              {'id': '9001', 'following': false, 'note': secondaryNote},
            ]),
            200,
          );
        }
        return http.Response('Not found: $path', 404);
      });

      final amicHttp = MockClient((request) async {
        if (request.url.path == '/v1/me/approved' && request.method == 'GET') {
          return http.Response(
            jsonEncode({
              'format': 'amic-approved-suggestions/1',
              'exportedAt': '2026-12-28T00:00:00Z',
              'actor': 'https://amic.oeditus.com/users/me',
              'handle': '@me@amic.oeditus.com',
              'items': [
                {
                  'actor': 'https://mastodon.social/users/ada',
                  'handle': '@ada@mastodon.social',
                  'note': amicNote,
                },
              ],
            }),
            200,
          );
        }
        if (request.url.path == '/v1/me/approved/note' &&
            request.method == 'PATCH') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          amicNote = (body['note'] as String?) ?? '';
          return http.Response(jsonEncode({'ok': true}), 200);
        }
        return http.Response('Not found: ${request.url.path}', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: ProfileScreen(
            appState: appState,
            viewerAccount: mastoPrimary,
            initialAccount: const StatusAccount(
              id: '42',
              username: 'ada',
              acct: 'ada',
              displayName: 'Ada Lovelace',
              url: 'https://mastodon.social/@ada',
            ),
            clientFactory: (account) => MastodonClient(
              instanceUrl: account.instanceUrl,
              accessToken: account.accessToken,
              httpClient: account.id == mastoPrimary.id
                  ? primaryHttp
                  : secondaryHttp,
            ),
            amicClientFactory: (account) => AmicClient(
              instanceUrl: account.instanceUrl,
              sessionCookie: account.sessionCookie,
              csrfToken: account.csrfToken,
              httpClient: amicHttp,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Notes from all 3 connected servers (2 Mastodon + Amic) are visible in profile.
      expect(find.byKey(const Key('profile_notes_section')), findsOneWidget);
      expect(find.text('Primary Mastodon note'), findsOneWidget);
      expect(find.text('Infosec server note'), findsOneWidget);
      expect(find.text('Curated on Amic'), findsOneWidget);
      expect(find.text('Amic'), findsOneWidget);

      // Edit the Amic note directly from the profile.
      await tester.tap(
        find.byKey(Key('profile_edit_note_${amicAccount.id}')),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('profile_note_input')),
        'Updated Amic note',
      );
      await tester.tap(find.byKey(const Key('profile_note_save_button')));
      await tester.pumpAndSettle();

      expect(amicNote, 'Updated Amic note');
      expect(find.text('Updated Amic note'), findsOneWidget);

      // Edit the primary Mastodon note via the server selector in the dialog.
      await tester.tap(find.byKey(const Key('profile_add_note_button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('profile_note_input')),
        'Updated Mastodon note',
      );
      await tester.tap(find.byKey(const Key('profile_note_save_button')));
      await tester.pumpAndSettle();

      expect(primaryNote, 'Updated Mastodon note');
      expect(find.text('Updated Mastodon note'), findsOneWidget);
    },
  );

  testWidgets(
    'ProfileScreen auto-approves on Amic 404 when adding a note and supports clearing notes',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();

      const amicAccount = Account(
        id: 'amic:me@amic.oeditus.com',
        kind: ServerKind.amic,
        instanceUrl: 'https://amic.oeditus.com',
        username: 'me',
        acct: '@me@amic.oeditus.com',
        displayName: 'Me',
        sessionCookie: 'amic_session=xyz',
        csrfToken: 'csrf_1',
      );
      await appState.addOrUpdateAccount(amicAccount);

      var approved = false;
      var savedNote = '';

      final amicHttp = MockClient((request) async {
        if (request.url.path == '/v1/me/approved' && request.method == 'GET') {
          return http.Response(
            jsonEncode({
              'format': 'amic-approved-suggestions/1',
              'exportedAt': '2026-12-28T00:00:00Z',
              'actor': 'https://amic.oeditus.com/users/me',
              'handle': '@me@amic.oeditus.com',
              'items': [],
            }),
            200,
          );
        }
        if (request.url.path == '/v1/me/approved' && request.method == 'POST') {
          approved = true;
          return http.Response(jsonEncode({'ok': true}), 200);
        }
        if (request.url.path == '/v1/me/approved/note' &&
            request.method == 'PATCH') {
          if (!approved) {
            return http.Response(jsonEncode({'error': 'Not approved'}), 404);
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          savedNote = (body['note'] as String?) ?? '';
          return http.Response(jsonEncode({'ok': true}), 200);
        }
        return http.Response('Not found', 404);
      });

      final mastoHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/accounts/77') {
          return http.Response(
            jsonEncode({
              'id': '77',
              'username': 'grace',
              'acct': 'grace@mastodon.social',
              'display_name': 'Grace Hopper',
              'url': 'https://mastodon.social/@grace',
            }),
            200,
          );
        }
        return http.Response('[]', 200);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(),
          home: ProfileScreen(
            appState: appState,
            initialAccount: const StatusAccount(
              id: '77',
              username: 'grace',
              acct: 'grace@mastodon.social',
              displayName: 'Grace Hopper',
              url: 'https://mastodon.social/@grace',
            ),
            clientFactory: (account) => MastodonClient(
              instanceUrl: account.instanceUrl,
              httpClient: mastoHttp,
            ),
            amicClientFactory: (account) => AmicClient(
              instanceUrl: account.instanceUrl,
              sessionCookie: account.sessionCookie,
              csrfToken: account.csrfToken,
              httpClient: amicHttp,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Add a note on Amic for an actor not yet approved -> auto-approves & saves.
      await tester.tap(find.byKey(const Key('profile_add_note_button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('profile_note_input')),
        'COBOL pioneer',
      );
      await tester.tap(find.byKey(const Key('profile_note_save_button')));
      await tester.pumpAndSettle();

      expect(approved, isTrue);
      expect(savedNote, 'COBOL pioneer');
      expect(find.text('COBOL pioneer'), findsOneWidget);

      // Clear the note.
      await tester.tap(
        find.byKey(Key('profile_edit_note_${amicAccount.id}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('profile_note_clear_button')));
      await tester.pumpAndSettle();

      expect(savedNote, '');
      expect(find.text('COBOL pioneer'), findsNothing);
    },
  );
}
