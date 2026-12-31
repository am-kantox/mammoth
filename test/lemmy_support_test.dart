import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/thread_node.dart';
import 'package:mammoth/screens/compose_screen.dart';
import 'package:mammoth/screens/thread_screen.dart';
import 'package:mammoth/screens/timeline_screen.dart';
import 'package:mammoth/services/lemmy_client.dart';
import 'package:mammoth/services/mastodon_client.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';

Map<String, dynamic> _lemmyPostView({
  required int id,
  required String name,
  String? body,
  String? url,
  String published = '2026-06-01T12:00:00Z',
  int score = 42,
  int myVote = 0,
  bool saved = false,
  String communityName = 'fediverse',
}) => {
  'post': {
    'id': id,
    'name': name,
    'body': ?body,
    'url': ?url,
    'ap_id': 'https://lemmy.world/post/$id',
    'published': published,
    'nsfw': false,
  },
  'creator': {
    'id': 7,
    'name': 'lemmy_alice',
    'display_name': 'Alice Lemmy',
    'actor_id': 'https://lemmy.world/u/lemmy_alice',
  },
  'community': {
    'id': 2,
    'name': communityName,
    'title': 'Fediverse',
    'actor_id': 'https://lemmy.world/c/$communityName',
  },
  'counts': {'post_id': id, 'comments': 3, 'score': score},
  'my_vote': myVote,
  'saved': saved,
};

Map<String, dynamic> _lemmyCommentView({
  required int id,
  required int postId,
  required String path,
  required String content,
  String author = 'bob',
  int score = 5,
}) => {
  'comment': {
    'id': id,
    'post_id': postId,
    'path': path,
    'content': content,
    'ap_id': 'https://lemmy.world/comment/$id',
    'published': '2026-06-01T12:05:00Z',
  },
  'creator': {
    'id': id + 100,
    'name': author,
    'display_name': author,
    'actor_id': 'https://lemmy.world/u/$author',
  },
  'counts': {'comment_id': id, 'score': score, 'child_count': 0},
  'my_vote': 0,
  'saved': false,
};

void main() {
  test('LemmyClient.login authenticates and resolves user profile from /api/v3/site', () async {
    final client = LemmyClient(
      instanceUrl: 'https://lemmy.world',
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/v3/user/login') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['username_or_email'], 'alice');
          expect(body['password'], 'secret');
          expect(body['totp_2fa_token'], '123456');
          return http.Response(jsonEncode({'jwt': 'jwt_abc'}), 200);
        }
        if (request.url.path == '/api/v3/site') {
          expect(request.headers['Authorization'], 'Bearer jwt_abc');
          return http.Response(
            jsonEncode({
              'my_user': {
                'local_user_view': {
                  'person': {
                    'name': 'alice',
                    'display_name': 'Alice L.',
                    'avatar': 'https://lemmy.world/pic/a.png',
                    'actor_id': 'https://lemmy.world/u/alice',
                  },
                },
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );

    final acct = await client.login(
      usernameOrEmail: 'alice',
      password: 'secret',
      totp2faToken: '123456',
    );
    expect(acct.kind, ServerKind.lemmy);
    expect(acct.id, 'lemmy:alice@lemmy.world');
    expect(acct.displayName, 'Alice L.');
    expect(acct.accessToken, 'jwt_abc');
    expect(acct.software, 'lemmy');
    client.close();
  });

  test('LemmyClient maps posts, Markdown images, link previews, and nested comment trees', () async {
    final client = LemmyClient(
      instanceUrl: 'https://lemmy.world',
      jwt: 'jwt_tok',
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/v3/post/list') {
          return http.Response(
            jsonEncode({
              'posts': [
                _lemmyPostView(
                  id: 101,
                  name: 'Hello Lemmy',
                  body: 'Check **this** out: [Docs](https://join-lemmy.org)\n\n![Shot](https://lemmy.world/img.png)',
                  url: 'https://join-lemmy.org/news',
                ),
              ],
              'next_page': 'cursor_2',
            }),
            200,
          );
        }
        if (request.url.path == '/api/v3/comment/list') {
          return http.Response(
            jsonEncode({
              'comments': [
                _lemmyCommentView(
                  id: 10,
                  postId: 101,
                  path: '0.10',
                  content: 'Top-level comment',
                  author: 'bob',
                ),
                _lemmyCommentView(
                  id: 11,
                  postId: 101,
                  path: '0.10.11',
                  content: 'Nested reply to bob',
                  author: 'carol',
                ),
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );

    final page = await client.fetchPostsPage(kind: TimelineKind.home);
    expect(page.nextMaxId, 'cursor_2');
    expect(page.statuses, hasLength(1));
    final post = page.statuses.first;
    expect(parseLemmyPostId(post.id), 101);
    expect(post.contentHtml, contains('!fediverse@lemmy.world'));
    expect(post.contentHtml, contains('<strong>Hello Lemmy</strong>'));
    expect(post.contentHtml, contains('<strong>this</strong>'));
    expect(post.card?.url, 'https://join-lemmy.org/news');
    expect(post.mediaAttachments, hasLength(1));
    expect(post.mediaAttachments.first.url, 'https://lemmy.world/img.png');

    final ctx = await client.fetchPostComments(101);
    final tree = buildThreadTree(focalStatus: post, context: ctx);
    expect(tree.rootReplies, hasLength(1));
    expect(tree.rootReplies.first.status.id, 'lemmy_comment_10');
    expect(tree.rootReplies.first.children, hasLength(1));
    expect(tree.rootReplies.first.children.first.status.id, 'lemmy_comment_11');
    client.close();
  });

  testWidgets(
    'TimelineScreen interleaves Lemmy and Mastodon posts and supports upvoting Lemmy posts',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();

      const mastodonAcct = Account(
        id: 'mastodon:me@mastodon.social',
        kind: ServerKind.mastodon,
        instanceUrl: 'https://mastodon.social',
        username: 'me',
        acct: 'me@mastodon.social',
        displayName: 'Me',
        accessToken: 'm_tok',
      );
      const lemmyAcct = Account(
        id: 'lemmy:alice@lemmy.world',
        kind: ServerKind.lemmy,
        instanceUrl: 'https://lemmy.world',
        username: 'alice',
        acct: 'alice@lemmy.world',
        displayName: 'Alice Lemmy',
        accessToken: 'l_tok',
        software: 'lemmy',
      );
      await appState.addOrUpdateAccount(mastodonAcct);
      await appState.addOrUpdateAccount(lemmyAcct);

      var votedScore = 0;

      final mastodonHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/timelines/home') {
          return http.Response(
            jsonEncode([
              {
                'id': 'm1',
                'uri': 'https://mastodon.social/@user/m1',
                'url': 'https://mastodon.social/@user/m1',
                'created_at': '2026-06-01T12:00:00Z',
                'content': '<p>Mastodon toot in unified feed</p>',
                'account': {
                  'id': 'u1',
                  'username': 'masto_user',
                  'acct': 'masto_user@mastodon.social',
                  'display_name': 'Masto User',
                },
              },
            ]),
            200,
          );
        }
        return http.Response('[]', 200);
      });

      final lemmyHttp = MockClient((request) async {
        if (request.url.path == '/api/v3/community/list') {
          return http.Response(
            jsonEncode({
              'communities': [
                {
                  'community': {
                    'id': 2,
                    'name': 'fediverse',
                    'title': 'Fediverse',
                    'actor_id': 'https://lemmy.world/c/fediverse',
                  },
                  'subscribed': 'Subscribed',
                },
              ],
            }),
            200,
          );
        }
        if (request.url.path == '/api/v3/post/list') {
          return http.Response(
            jsonEncode({
              'posts': [
                _lemmyPostView(
                  id: 500,
                  name: 'Lemmy thread in unified feed',
                  body: 'Discussion body here',
                  published: '2026-06-01T12:05:00Z',
                  score: 10,
                ),
              ],
            }),
            200,
          );
        }
        if (request.url.path == '/api/v3/post/like') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          votedScore = (body['score'] as num).toInt();
          return http.Response(
            jsonEncode({
              'post_view': _lemmyPostView(
                id: 500,
                name: 'Lemmy thread in unified feed',
                body: 'Discussion body here',
                published: '2026-06-01T12:05:00Z',
                score: 11,
                myVote: votedScore,
              ),
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: Scaffold(
            body: TimelineScreen(
              appState: appState,
              clientFactory: (acct) => MastodonClient(
                instanceUrl: acct.instanceUrl,
                accessToken: acct.accessToken,
                httpClient: mastodonHttp,
              ),
              lemmyClientFactory: (acct) => LemmyClient(
                instanceUrl: acct.instanceUrl,
                jwt: acct.accessToken,
                httpClient: lemmyHttp,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Lemmy thread in unified feed'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Mastodon toot in unified feed'),
        findsOneWidget,
      );

      // Upvote the Lemmy post via the heart button.
      final lemmyCard = find.byKey(
        const ValueKey('feed_group_lemmy:alice@lemmy.world_lemmy_post_500'),
      );
      expect(lemmyCard, findsOneWidget);
      await tester.tap(
        find.descendant(
          of: lemmyCard,
          matching: find.byIcon(Icons.favorite_outline_rounded),
        ),
      );
      await tester.pumpAndSettle();

      expect(votedScore, 1);
      expect(
        find.descendant(
          of: lemmyCard,
          matching: find.byIcon(Icons.favorite_rounded),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'ThreadScreen renders nested Lemmy comments and ComposeScreen publishes a Lemmy post',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();

      const lemmyAcct = Account(
        id: 'lemmy:alice@lemmy.world',
        kind: ServerKind.lemmy,
        instanceUrl: 'https://lemmy.world',
        username: 'alice',
        acct: 'alice@lemmy.world',
        displayName: 'Alice Lemmy',
        accessToken: 'l_tok',
        software: 'lemmy',
      );
      await appState.addOrUpdateAccount(lemmyAcct);

      final focal = statusFromLemmyPostView(
        _lemmyPostView(id: 77, name: 'Focal Lemmy Post', body: 'Original post'),
      );

      String? createdPostTitle;
      int? createdCommunityId;

      final lemmyHttp = MockClient((request) async {
        if (request.url.path == '/api/v3/comment/list') {
          return http.Response(
            jsonEncode({
              'comments': [
                _lemmyCommentView(
                  id: 1,
                  postId: 77,
                  path: '0.1',
                  content: 'First Lemmy comment',
                  author: 'bob',
                ),
                _lemmyCommentView(
                  id: 2,
                  postId: 77,
                  path: '0.1.2',
                  content: 'Nested Lemmy reply',
                  author: 'carol',
                ),
              ],
            }),
            200,
          );
        }
        if (request.url.path == '/api/v3/community/list') {
          return http.Response(
            jsonEncode({
              'communities': [
                {
                  'community': {
                    'id': 9,
                    'name': 'linux',
                    'title': 'Linux',
                    'actor_id': 'https://lemmy.world/c/linux',
                  },
                  'subscribed': 'Subscribed',
                },
              ],
            }),
            200,
          );
        }
        if (request.url.path == '/api/v3/post') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          createdPostTitle = body['name'] as String?;
          createdCommunityId = (body['community_id'] as num?)?.toInt();
          return http.Response(
            jsonEncode({
              'post_view': _lemmyPostView(
                id: 88,
                name: createdPostTitle ?? '',
                communityName: 'linux',
              ),
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: ThreadScreen(
            appState: appState,
            account: lemmyAcct,
            focalStatus: focal,
            lemmyClientFactory: (acct) => LemmyClient(
              instanceUrl: acct.instanceUrl,
              jwt: acct.accessToken,
              httpClient: lemmyHttp,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Focal Lemmy Post'), findsOneWidget);
      expect(find.textContaining('First Lemmy comment'), findsOneWidget);
      expect(find.textContaining('Nested Lemmy reply'), findsOneWidget);

      // Now test ComposeScreen creating a new Lemmy post.
      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: ComposeScreen(
            appState: appState,
            account: lemmyAcct,
            lemmyClientFactory: (acct) => LemmyClient(
              instanceUrl: acct.instanceUrl,
              jwt: acct.accessToken,
              httpClient: lemmyHttp,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('compose_lemmy_community')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('compose_lemmy_title')),
        'My new Lemmy post',
      );
      await tester.enterText(
        find.byKey(const Key('compose_text_field')),
        'Some markdown discussion body',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('compose_submit_button')));
      await tester.pumpAndSettle();

      expect(createdPostTitle, 'My new Lemmy post');
      expect(createdCommunityId, 9);
    },
  );
}
