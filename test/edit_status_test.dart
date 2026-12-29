import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/models/thread_node.dart';
import 'package:mammoth/screens/compose_screen.dart';
import 'package:mammoth/services/mastodon_client.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/thread_tree_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Status _status({
  required String id,
  required String username,
  required String acct,
  String contentHtml = '<p>Original text</p>',
  String spoilerText = '',
  DateTime? editedAt,
  List<MediaAttachment> media = const [],
}) {
  return Status(
    id: id,
    uri: 'https://mastodon.social/users/$username/statuses/$id',
    url: 'https://mastodon.social/@$username/$id',
    account: StatusAccount(
      id: 'u_$username',
      username: username,
      acct: acct,
      displayName: username,
    ),
    contentHtml: contentHtml,
    createdAt: DateTime.utc(2026, 12, 29, 7, 0),
    editedAt: editedAt,
    spoilerText: spoilerText,
    mediaAttachments: media,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  const aliceAccount = Account(
    id: 'mastodon:alice@mastodon.social',
    kind: ServerKind.mastodon,
    instanceUrl: 'https://mastodon.social',
    username: 'alice',
    acct: 'alice@mastodon.social',
    displayName: 'Alice',
    accessToken: 'tok_alice',
  );

  test(
    'Account.ownsStatus matches own Mastodon statuses across local & full acct',
    () {
      expect(
        aliceAccount.ownsStatus(
          _status(id: '1', username: 'alice', acct: 'alice'),
        ),
        isTrue,
      );
      expect(
        aliceAccount.ownsStatus(
          _status(id: '2', username: 'alice', acct: 'Alice@Mastodon.Social'),
        ),
        isTrue,
      );
      expect(
        aliceAccount.ownsStatus(
          _status(id: '3', username: 'alice', acct: 'alice@infosec.exchange'),
        ),
        isFalse,
      );
      expect(
        aliceAccount.ownsStatus(_status(id: '4', username: 'bob', acct: 'bob')),
        isFalse,
      );

      const readOnly = Account(
        id: 'mastodon:guest@mastodon.social',
        kind: ServerKind.mastodon,
        instanceUrl: 'https://mastodon.social',
        username: 'alice',
        acct: 'alice@mastodon.social',
        displayName: 'Alice',
        isReadOnly: true,
      );
      expect(
        readOnly.ownsStatus(_status(id: '5', username: 'alice', acct: 'alice')),
        isFalse,
      );
    },
  );

  test('MastodonClient fetches status source and edits status with link sanitization', () async {
    String? putMethod;
    String? putPath;
    Map<String, dynamic>? putBody;

    final client = MastodonClient(
      instanceUrl: aliceAccount.instanceUrl,
      accessToken: aliceAccount.accessToken,
      httpClient: MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path == '/api/v1/statuses/42/source') {
          return http.Response(
            jsonEncode({
              'id': '42',
              'text': 'Raw source text #mammoth',
              'spoiler_text': 'CW note',
            }),
            200,
          );
        }
        if (request.method == 'PUT' &&
            request.url.path == '/api/v1/statuses/42') {
          putMethod = request.method;
          putPath = request.url.path;
          putBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'id': '42',
              'uri': 'https://mastodon.social/users/alice/statuses/42',
              'url': 'https://mastodon.social/@alice/42',
              'content': '<p>Updated https://example.com/post</p>',
              'created_at': '2026-12-29T07:00:00Z',
              'edited_at': '2026-12-29T07:30:00Z',
              'spoiler_text': 'Updated CW',
              'visibility': 'public',
              'account': {
                'id': 'u_alice',
                'username': 'alice',
                'acct': 'alice',
                'display_name': 'Alice',
              },
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      }),
    );

    final source = await client.fetchStatusSource('42');
    expect(source.text, 'Raw source text #mammoth');
    expect(source.spoilerText, 'CW note');

    final updated = await client.editStatus(
      statusId: '42',
      text: 'Updated https://example.com/post?utm_source=x',
      sanitizeLinks: true,
      spoilerText: 'Updated CW',
      mediaIds: const ['m1'],
    );

    expect(putMethod, 'PUT');
    expect(putPath, '/api/v1/statuses/42');
    expect(putBody?['status'], 'Updated https://example.com/post');
    expect(putBody?['spoiler_text'], 'Updated CW');
    expect(putBody?['media_ids'], ['m1']);
    expect(updated.editedAt, DateTime.utc(2026, 12, 29, 7, 30));
    expect(updated.spoilerText, 'Updated CW');

    client.close();
  });

  testWidgets(
    'ComposeScreen edit mode loads raw source, preserves existing media, and pops updated Status',
    (tester) async {
      final appState = AppState();
      await appState.init();
      await appState.addOrUpdateAccount(aliceAccount);

      Map<String, dynamic>? submittedBody;
      Status? poppedResult;

      final original = _status(
        id: '99',
        username: 'alice',
        acct: 'alice',
        contentHtml: '<p>Old HTML</p>',
        media: const [
          MediaAttachment(
            id: 'media_7',
            type: 'image',
            url: 'https://mastodon.social/media/7.jpg',
            description: 'Sunset photo',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    poppedResult = await Navigator.of(context).push<Status>(
                      MaterialPageRoute(
                        builder: (_) => ComposeScreen(
                          appState: appState,
                          account: aliceAccount,
                          editStatus: original,
                          clientFactory: (acct) => MastodonClient(
                            instanceUrl: acct.instanceUrl,
                            accessToken: acct.accessToken,
                            httpClient: MockClient((request) async {
                              if (request.method == 'GET' &&
                                  request.url.path ==
                                      '/api/v1/statuses/99/source') {
                                return http.Response(
                                  jsonEncode({
                                    'id': '99',
                                    'text': 'Original raw source',
                                    'spoiler_text': 'Old CW',
                                  }),
                                  200,
                                );
                              }
                              if (request.method == 'PUT' &&
                                  request.url.path == '/api/v1/statuses/99') {
                                submittedBody = jsonDecode(
                                  request.body,
                                ) as Map<String, dynamic>;
                                return http.Response(
                                  jsonEncode({
                                    'id': '99',
                                    'uri': original.uri,
                                    'url': original.url,
                                    'content': '<p>Edited raw text</p>',
                                    'created_at': '2026-12-29T07:00:00Z',
                                    'edited_at': '2026-12-29T07:45:00Z',
                                    'spoiler_text': 'Old CW',
                                    'visibility': 'public',
                                    'account': {
                                      'id': 'u_alice',
                                      'username': 'alice',
                                      'acct': 'alice',
                                      'display_name': 'Alice',
                                    },
                                  }),
                                  200,
                                );
                              }
                              return http.Response('Not found', 404);
                            }),
                          ),
                        ),
                      ),
                    );
                  },
                  child: const Text('Open Edit'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Edit'));
      await tester.pumpAndSettle();

      // Raw source text & CW loaded, existing media chip visible, visibility & schedule hidden.
      expect(find.text('Edit post'), findsOneWidget);
      expect(find.text('Original raw source'), findsOneWidget);
      expect(find.text('Old CW'), findsOneWidget);
      expect(find.text('Sunset photo'), findsOneWidget);
      expect(find.byKey(const Key('compose_visibility_picker')), findsNothing);
      expect(find.byKey(const Key('compose_schedule_button')), findsNothing);

      // Modify text and save.
      await tester.enterText(
        find.byKey(const Key('compose_text_field')),
        'Edited raw text',
      );
      await tester.tap(find.byKey(const Key('compose_submit_button')));
      await tester.pumpAndSettle();

      expect(submittedBody?['status'], 'Edited raw text');
      expect(submittedBody?['spoiler_text'], 'Old CW');
      expect(submittedBody?['media_ids'], ['media_7']);
      expect(poppedResult, isNotNull);
      expect(poppedResult!.id, '99');
      expect(poppedResult!.editedAt, isNotNull);
    },
  );

  testWidgets(
    'ThreadTreeView shows Edit button only on own posts and displays edited indicator',
    (tester) async {
      final ownFocal = _status(
        id: '10',
        username: 'alice',
        acct: 'alice',
        contentHtml: '<p>My edited toot</p>',
        editedAt: DateTime.utc(2026, 12, 29, 7, 15),
      );
      final otherReply = Status(
        id: '11',
        uri: 'https://mastodon.social/users/bob/statuses/11',
        url: 'https://mastodon.social/@bob/11',
        account: const StatusAccount(
          id: 'u_bob',
          username: 'bob',
          acct: 'bob',
          displayName: 'Bob',
        ),
        contentHtml: '<p>Reply from Bob</p>',
        createdAt: DateTime.utc(2026, 12, 29, 7, 10),
        inReplyToId: '10',
      );

      final tree = buildThreadTree(
        focalStatus: ownFocal,
        context: StatusContext(ancestors: const [], descendants: [otherReply]),
      );

      Status? editedTarget;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(),
          home: Scaffold(
            body: ThreadTreeView(
              tree: tree,
              sanitizeLinks: true,
              canEdit: aliceAccount.ownsStatus,
              onEdit: (s) => editedTarget = s,
            ),
          ),
        ),
      );

      // Own post shows Edit button & "edited" indicator; Bob's reply does not.
      expect(find.byKey(const Key('edit_button_10')), findsOneWidget);
      expect(find.byKey(const Key('edit_button_11')), findsNothing);
      expect(find.textContaining('· edited'), findsOneWidget);

      await tester.tap(find.byKey(const Key('edit_button_10')));
      expect(editedTarget?.id, '10');
    },
  );
}
