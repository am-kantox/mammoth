import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/screens/compose_screen.dart';
import 'package:mammoth/services/mastodon_client.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/post_body.dart';
import 'package:mammoth/widgets/thread_post_tile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Status _makeStatus({
  required String id,
  required String acct,
  String displayName = 'User',
  String contentHtml = '<p>Hello</p>',
  String visibility = 'public',
  String url = 'https://mastodon.social/@user/1',
  List<StatusMention> mentions = const [],
  String? quoteApprovalCurrentUser,
  Status? quotedStatus,
}) {
  final username = acct.split('@').first;
  return Status(
    id: id,
    uri: url,
    url: url,
    account: StatusAccount(
      id: 'acc_$id',
      username: username,
      acct: acct,
      displayName: displayName,
    ),
    contentHtml: contentHtml,
    createdAt: DateTime.utc(2026, 6, 1, 12, 0),
    visibility: visibility,
    mentions: mentions,
    quoteApprovalCurrentUser: quoteApprovalCurrentUser,
    quotedStatus: quotedStatus,
  );
}

void main() {
  const me = Account(
    id: 'mastodon:me@mastodon.social',
    kind: ServerKind.mastodon,
    instanceUrl: 'https://mastodon.social',
    username: 'me',
    acct: 'me@mastodon.social',
    displayName: 'Me',
    accessToken: 'tok',
    isReadOnly: false,
  );

  group('buildReplyPrefill', () {
    test('puts direct author on top, others below with cursor in between, excluding self & duplicates', () {
      final replyTo = _makeStatus(
        id: '10',
        acct: 'alice@mastodon.social',
        mentions: const [
          StatusMention(id: '1', username: 'me', acct: 'me'),
          StatusMention(id: '2', username: 'bob', acct: 'bob@infosec.exchange'),
          StatusMention(id: '3', username: 'carol', acct: 'carol'),
          StatusMention(
            id: '4',
            username: 'alice',
            acct: 'alice@mastodon.social',
          ),
        ],
      );
      final ancestor = _makeStatus(
        id: '9',
        acct: 'dave@social.coop',
        mentions: const [
          StatusMention(id: '2', username: 'bob', acct: 'bob@infosec.exchange'),
        ],
      );

      final prefill = buildReplyPrefill(
        replyTo: replyTo,
        replyingAccount: me,
        conversationStatuses: [ancestor],
      );

      expect(
        prefill.text,
        '@alice@mastodon.social\n\n\n\n@bob@infosec.exchange @carol @dave@social.coop',
      );
      expect(prefill.cursorOffset, '@alice@mastodon.social\n\n'.length);

      // Typing at cursorOffset produces the exact expected layout.
      final typed =
          '${prefill.text.substring(0, prefill.cursorOffset)}REPLY${prefill.text.substring(prefill.cursorOffset)}';
      expect(
        typed,
        '@alice@mastodon.social\n\nREPLY\n\n@bob@infosec.exchange @carol @dave@social.coop',
      );
    });

    test('falls back to HTML mentions when mentions array is empty', () {
      final replyTo = _makeStatus(
        id: '11',
        acct: 'alice',
        contentHtml:
            '<p>@bob@example.org and @me check this out with @carol!</p>',
      );

      final prefill = buildReplyPrefill(replyTo: replyTo, replyingAccount: me);

      expect(prefill.text, '@alice\n\n\n\n@bob@example.org @carol');
      expect(prefill.cursorOffset, '@alice\n\n'.length);
    });

    test(
      'when there are no other participants, places cursor after blank line',
      () {
        final replyTo = _makeStatus(id: '12', acct: 'alice');

        final prefill = buildReplyPrefill(
          replyTo: replyTo,
          replyingAccount: me,
        );

        expect(prefill.text, '@alice\n\n');
        expect(prefill.cursorOffset, '@alice\n\n'.length);
      },
    );
  });

  group('Status mentions and quote parsing', () {
    test('parses mentions, quote_approval, and embedded quoted_status', () {
      final status = Status.fromMastodonJson({
        'id': '100',
        'uri': 'https://mastodon.social/@alice/100',
        'url': 'https://mastodon.social/@alice/100',
        'created_at': '2026-06-01T12:00:00Z',
        'content': '<p>Quoting this!</p>',
        'visibility': 'public',
        'account': {
          'id': 'a1',
          'username': 'alice',
          'acct': 'alice',
          'display_name': 'Alice',
        },
        'mentions': [
          {'id': 'm1', 'username': 'bob', 'acct': 'bob@infosec.exchange'},
        ],
        'quote_approval': {
          'automatic': ['public'],
          'manual': [],
          'current_user': 'automatic',
        },
        'quote': {
          'state': 'accepted',
          'quoted_status': {
            'id': '50',
            'uri': 'https://infosec.exchange/@bob/50',
            'url': 'https://infosec.exchange/@bob/50',
            'created_at': '2026-06-01T11:00:00Z',
            'content': '<p>Original toot</p>',
            'visibility': 'public',
            'account': {
              'id': 'a2',
              'username': 'bob',
              'acct': 'bob@infosec.exchange',
              'display_name': 'Bob',
            },
          },
        },
      });

      expect(status.mentions, hasLength(1));
      expect(status.mentions.first.handle, '@bob@infosec.exchange');
      expect(status.canQuote, isTrue);
      expect(status.supportsNativeQuote, isTrue);
      expect(status.quotedStatus?.id, '50');
      expect(status.quotedStatus?.account.acct, 'bob@infosec.exchange');
    });

    test('canQuote respects visibility and quote_approval.current_user', () {
      expect(
        _makeStatus(
          id: '1',
          acct: 'a',
          visibility: 'public',
          quoteApprovalCurrentUser: 'automatic',
        ).canQuote,
        isTrue,
      );
      expect(
        _makeStatus(
          id: '2',
          acct: 'a',
          visibility: 'unlisted',
          quoteApprovalCurrentUser: 'manual',
        ).canQuote,
        isTrue,
      );
      expect(
        _makeStatus(
          id: '3',
          acct: 'a',
          visibility: 'public',
          quoteApprovalCurrentUser: 'denied',
        ).canQuote,
        isFalse,
      );
      expect(
        _makeStatus(
          id: '4',
          acct: 'a',
          visibility: 'private',
          quoteApprovalCurrentUser: 'automatic',
        ).canQuote,
        isFalse,
      );
      expect(
        _makeStatus(id: '5', acct: 'a', visibility: 'direct').canQuote,
        isFalse,
      );
      // Older server without quote_approval still allows quoting public posts.
      final legacy = _makeStatus(id: '6', acct: 'a', visibility: 'public');
      expect(legacy.canQuote, isTrue);
      expect(legacy.supportsNativeQuote, isFalse);
    });
  });

  group('Reply & Quote UI widgets', () {
    testWidgets(
      'ComposeScreen reply pre-populates participants and places cursor in between',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final appState = AppState();
        await appState.init();
        await appState.addOrUpdateAccount(me);

        final replyTo = _makeStatus(
          id: '200',
          acct: 'alice@mastodon.social',
          displayName: 'Alice',
          mentions: const [
            StatusMention(
              id: 'm1',
              username: 'bob',
              acct: 'bob@infosec.exchange',
            ),
            StatusMention(id: 'm2', username: 'me', acct: 'me@mastodon.social'),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: buildMammothTheme(brightness: Brightness.dark),
            home: ComposeScreen(
              appState: appState,
              account: me,
              replyTo: replyTo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final textField = tester.widget<TextField>(
          find.byKey(const Key('compose_text_field')),
        );
        final controller = textField.controller!;
        expect(
          controller.text,
          '@alice@mastodon.social\n\n\n\n@bob@infosec.exchange',
        );
        expect(controller.selection.isCollapsed, isTrue);
        expect(
          controller.selection.baseOffset,
          '@alice@mastodon.social\n\n'.length,
        );
      },
    );

    testWidgets(
      'PostActionBar shows Quote button next to Boost only when applicable',
      (tester) async {
        var quoted = false;
        final quotable = _makeStatus(
          id: 'q1',
          acct: 'alice',
          visibility: 'public',
          quoteApprovalCurrentUser: 'automatic',
        );
        final denied = _makeStatus(
          id: 'q2',
          acct: 'alice',
          visibility: 'public',
          quoteApprovalCurrentUser: 'denied',
        );
        final privatePost = _makeStatus(
          id: 'q3',
          acct: 'alice',
          visibility: 'private',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: buildMammothTheme(brightness: Brightness.dark),
            home: Scaffold(
              body: Column(
                children: [
                  PostActionBar(
                    status: quotable,
                    onBoost: () {},
                    onQuote: () => quoted = true,
                  ),
                  PostActionBar(status: denied, onBoost: () {}, onQuote: () {}),
                  PostActionBar(
                    status: privatePost,
                    onBoost: () {},
                    onQuote: () {},
                  ),
                  PostActionBar(status: quotable, onBoost: () {}),
                ],
              ),
            ),
          ),
        );

        expect(find.byKey(const Key('quote_button_q1')), findsOneWidget);
        expect(find.byKey(const Key('quote_button_q2')), findsNothing);
        expect(find.byKey(const Key('quote_button_q3')), findsNothing);

        await tester.tap(find.byKey(const Key('quote_button_q1')));
        await tester.pump();
        expect(quoted, isTrue);
      },
    );

    testWidgets(
      'ComposeScreen quote mode shows preview and sends quoted_status_id',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final appState = AppState();
        await appState.init();
        await appState.addOrUpdateAccount(me);

        Map<String, dynamic>? sentBody;
        final mockHttp = MockClient((request) async {
          if (request.method == 'POST' &&
              request.url.path == '/api/v1/statuses') {
            sentBody = jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({
                'id': '999',
                'uri': 'https://mastodon.social/@me/999',
                'url': 'https://mastodon.social/@me/999',
                'created_at': '2026-06-01T12:05:00Z',
                'content': '<p>Great point!</p>',
                'visibility': 'public',
                'account': {
                  'id': 'me',
                  'username': 'me',
                  'acct': 'me',
                  'display_name': 'Me',
                },
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        });

        final target = _makeStatus(
          id: '42',
          acct: 'alice@mastodon.social',
          displayName: 'Alice',
          contentHtml: '<p>Quoted wisdom</p>',
          quoteApprovalCurrentUser: 'automatic',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: buildMammothTheme(brightness: Brightness.dark),
            home: ComposeScreen(
              appState: appState,
              account: me,
              quoteStatus: target,
              clientFactory: (acct) => MastodonClient(
                instanceUrl: acct.instanceUrl,
                accessToken: acct.accessToken,
                httpClient: mockHttp,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('compose_quote_preview_42')),
          findsOneWidget,
        );
        expect(find.textContaining('Quoted wisdom'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('compose_text_field')),
          'Great point!',
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('compose_submit_button')));
        await tester.pumpAndSettle();

        expect(sentBody, isNotNull);
        expect(sentBody!['quoted_status_id'], '42');
        expect(sentBody!['status'], 'Great point!');
      },
    );

    testWidgets('PostBody renders embedded quoted status card', (tester) async {
      final outer = _makeStatus(
        id: '300',
        acct: 'me',
        contentHtml: '<p>Look at this:</p>',
        quotedStatus: _makeStatus(
          id: '301',
          acct: 'alice@mastodon.social',
          displayName: 'Alice',
          contentHtml: '<p>Embedded quote content</p>',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: Scaffold(body: PostBody(status: outer, sanitizeLinks: true)),
        ),
      );

      expect(find.byKey(const Key('quoted_status_card_301')), findsOneWidget);
      expect(find.textContaining('Embedded quote content'), findsOneWidget);
    });
  });
}
