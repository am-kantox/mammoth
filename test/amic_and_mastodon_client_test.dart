import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mammoth/services/amic_client.dart';
import 'package:mammoth/services/mastodon_client.dart';

void main() {
  group('AmicClient', () {
    test(
      'captures session cookie & CSRF token on login and sanitizes notes',
      () async {
        String? seenCookie;
        String? seenCsrf;
        String? publishedNoteContent;

        final mock = MockClient((request) async {
          if (request.url.path == '/v1/auth/login') {
            return http.Response(
              jsonEncode({'csrf_token': 'csrf_123'}),
              200,
              headers: {
                'set-cookie': 'amic_session=sess_abc; Path=/; HttpOnly',
              },
            );
          }
          if (request.url.path == '/v1/me') {
            seenCookie = request.headers['cookie'] ?? request.headers['Cookie'];
            return http.Response(
              jsonEncode({
                'authenticated': true,
                'csrf_token': 'csrf_123',
                'user': {
                  'id': 7,
                  'username': 'alice',
                  'handle': '@alice@amic.oeditus.com',
                  'local_handle': '@alice@amic.oeditus.com',
                  'display_name': 'Alice',
                  'bio': 'Hello',
                  'actor_id': 'https://amic.oeditus.com/users/alice',
                  'profile_url': 'https://amic.oeditus.com/users/alice',
                  'auth_provider': 'local',
                  'role': 'user',
                  'status': 'active',
                  'discoverable': true,
                  'self_import_enabled': false,
                },
                'followers': <String>[],
                'following': <dynamic>[],
                'notes': <dynamic>[],
              }),
              200,
            );
          }
          if (request.url.path == '/v1/me/notes') {
            seenCsrf =
                request.headers['x-csrf-token'] ??
                request.headers['X-CSRF-Token'];
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            publishedNoteContent = body['content'] as String;
            return http.Response(
              jsonEncode({
                'id': 1,
                'ap_id': 'https://amic.oeditus.com/users/alice/statuses/1',
                'content': publishedNoteContent,
                'published_at': '2026-12-28T00:00:00Z',
              }),
              201,
            );
          }
          return http.Response('Not found', 404);
        });

        final client = AmicClient(
          instanceUrl: 'https://amic.oeditus.com',
          httpClient: mock,
        );
        final auth = await client.login(
          username: 'alice',
          password: 'secret-password',
        );
        expect(auth.account.username, 'alice');
        expect(seenCookie, 'amic_session=sess_abc');

        final note = await client.publishNote(
          content: 'Read https://example.com/post?utm_source=x&fbclid=y',
          sanitizeLinks: true,
        );
        expect(seenCsrf, 'csrf_123');
        expect(publishedNoteContent, 'Read https://example.com/post');
        expect(note.content, 'Read https://example.com/post');
      },
    );

    test('parses suggestions collection', () async {
      final mock = MockClient((request) async {
        expect(request.url.path, '/v1/suggestions');
        return http.Response(
          jsonEncode({
            'type': 'amic:SuggestionCollection',
            'personOfInterest': 'https://mastodon.social/users/alice',
            'totalItems': 1,
            'orderedItems': [
              {
                'type': 'amic:Suggestion',
                'suggestion': 'https://infosec.exchange/users/bob',
                'confidence': 0.87,
                'reason': ['shares 12 subscriptions with you'],
              },
            ],
          }),
          200,
        );
      });

      final client = AmicClient(httpClient: mock);
      final col = await client.fetchSuggestions(
        personOfInterest: '@alice@mastodon.social',
      );
      expect(col.totalItems, 1);
      expect(col.items.first.suggestion, 'https://infosec.exchange/users/bob');
      expect(col.items.first.confidence, closeTo(0.87, 0.001));
    });
  });

  group('MastodonClient', () {
    test('sanitizes outgoing links in postStatus when enabled', () async {
      String? sentStatus;
      final mock = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sentStatus = body['status'] as String;
        return http.Response(
          jsonEncode({
            'id': '99',
            'uri': 'https://infosec.exchange/statuses/99',
            'url': 'https://infosec.exchange/@alice/99',
            'content': '<p>$sentStatus</p>',
            'created_at': '2026-12-28T00:00:00Z',
            'account': {
              'id': '1',
              'username': 'alice',
              'acct': 'alice',
              'display_name': 'Alice',
            },
          }),
          200,
        );
      });

      final client = MastodonClient(
        instanceUrl: 'https://infosec.exchange',
        accessToken: 'tok',
        httpClient: mock,
      );
      await client.postStatus(
        text: 'Link: https://example.com/x?gclid=1&si=2&keep=ok',
        sanitizeLinks: true,
      );
      expect(sentStatus, 'Link: https://example.com/x?keep=ok');
    });

    test(
      'strips EXIF bytes before multipart upload when stripExif is true',
      () async {
        Uint8List? uploadedBody;
        final mock = MockClient.streaming((request, bodyStream) async {
          final chunks = await bodyStream.toBytes();
          uploadedBody = chunks;
          return http.StreamedResponse(
            Stream.value(
              utf8.encode(
                jsonEncode({
                  'id': 'm1',
                  'type': 'image',
                  'url': 'https://mastodon.ml/media/m1.jpg',
                }),
              ),
            ),
            200,
          );
        });

        final jpegWithExif = Uint8List.fromList([
          0xFF, 0xD8,
          0xFF,
          0xE1,
          0x00,
          0x0A,
          0x45,
          0x78,
          0x69,
          0x66,
          0x53,
          0x45,
          0x43,
          0x52, // "ExifSECR"
          0xFF, 0xDA, 0x00, 0x04, 0xAA, 0xBB,
          0xFF, 0xD9,
        ]);

        final client = MastodonClient(
          instanceUrl: 'https://mastodon.ml',
          accessToken: 'tok',
          httpClient: mock,
        );
        final media = await client.uploadMedia(
          bytes: jpegWithExif,
          filename: 'photo.jpg',
          stripExif: true,
        );
        expect(media.id, 'm1');
        final bodyText = String.fromCharCodes(uploadedBody!);
        expect(bodyText.contains('ExifSECR'), isFalse);
      },
    );

    test('sets and parses personal account note via setAccountNote', () async {
      String? sentComment;
      final mock = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/accounts/42/note');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sentComment = body['comment'] as String;
        return http.Response(
          jsonEncode({
            'id': '42',
            'following': true,
            'followed_by': false,
            'note': sentComment,
          }),
          200,
        );
      });

      final client = MastodonClient(
        instanceUrl: 'https://mastodon.social',
        accessToken: 'tok',
        httpClient: mock,
      );
      final rel = await client.setAccountNote('42', 'Met at FOSDEM');
      expect(sentComment, 'Met at FOSDEM');
      expect(rel.note, 'Met at FOSDEM');
      expect(rel.following, isTrue);
    });

    test('parses Link header rel=next max_id and handles missing/malformed headers', () {
      expect(
        parseNextMaxIdFromLinkHeader(
          '<https://mastodon.social/api/v1/timelines/home?max_id=109876>; rel="next", '
          '<https://mastodon.social/api/v1/timelines/home?min_id=110000>; rel="prev"',
        ),
        '109876',
      );
      expect(parseNextMaxIdFromLinkHeader(null), isNull);
      expect(parseNextMaxIdFromLinkHeader(''), isNull);
      expect(
        parseNextMaxIdFromLinkHeader('<https://example.com>; rel="prev"'),
        isNull,
      );
    });

    test('executes OAuth2 flow and verifyCredentials', () async {
      final mock = MockClient((request) async {
        if (request.url.path == '/api/v1/apps') {
          return http.Response(
            jsonEncode({'client_id': 'cid', 'client_secret': 'csec'}),
            200,
          );
        }
        if (request.url.path == '/oauth/token') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['code'], 'auth_code_123');
          return http.Response(jsonEncode({'access_token': 'bearer_xyz'}), 200);
        }
        if (request.url.path == '/api/v1/accounts/verify_credentials') {
          expect(request.headers['Authorization'], 'Bearer bearer_xyz');
          return http.Response(
            jsonEncode({
              'username': 'ada',
              'acct': 'ada',
              'display_name': 'Ada',
              'url': 'https://mastodon.social/@ada',
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      final anon = MastodonClient(
        instanceUrl: 'https://mastodon.social',
        httpClient: mock,
      );
      final app = await anon.registerApp();
      expect(app.clientId, 'cid');
      final authUri = anon.buildAuthorizeUri(app);
      expect(authUri.path, '/oauth/authorize');
      expect(authUri.queryParameters['client_id'], 'cid');

      final token = await anon.exchangeAuthorizationCode(
        app: app,
        code: ' auth_code_123 ',
      );
      expect(token, 'bearer_xyz');

      final authed = MastodonClient(
        instanceUrl: 'https://mastodon.social',
        accessToken: token,
        httpClient: mock,
      );
      final account = await authed.verifyCredentials(
        clientId: app.clientId,
        clientSecret: app.clientSecret,
      );
      expect(account.id, 'mastodon:ada@mastodon.social');
      expect(account.acct, 'ada@mastodon.social');
    });

    test('covers Filters v2, Moderation, Lists, Hashtags, Favourites, Follow Requests, Scheduled, Announcements, and Trends', () async {
      final calls = <String>[];
      final mock = MockClient((request) async {
        calls.add('${request.method} ${request.url.path}');
        final p = request.url.path;

        if (p == '/api/v2/filters' && request.method == 'POST') {
          return http.Response(
            jsonEncode({
              'id': 'f1',
              'title': 'Spam',
              'context': ['home'],
              'filter_action': 'hide',
              'keywords': [
                {'id': 'k1', 'keyword': 'buy now', 'whole_word': true},
              ],
            }),
            200,
          );
        }
        if (p == '/api/v2/filters/f1' && request.method == 'PUT') {
          return http.Response(
            jsonEncode({
              'id': 'f1',
              'title': 'Spam v2',
              'context': ['home', 'public'],
              'filter_action': 'warn',
              'keywords': [],
            }),
            200,
          );
        }
        if (p == '/api/v2/filters/f1' && request.method == 'DELETE') {
          return http.Response('{}', 200);
        }
        if (p == '/api/v1/accounts/42/mute') {
          return http.Response(jsonEncode({'id': '42', 'muting': true}), 200);
        }
        if (p == '/api/v1/accounts/42/unmute') {
          return http.Response(jsonEncode({'id': '42', 'muting': false}), 200);
        }
        if (p == '/api/v1/accounts/42/block') {
          return http.Response(jsonEncode({'id': '42', 'blocking': true}), 200);
        }
        if (p == '/api/v1/accounts/42/unblock') {
          return http.Response(
            jsonEncode({'id': '42', 'blocking': false}),
            200,
          );
        }
        if (p == '/api/v1/domain_blocks' && request.method == 'GET') {
          return http.Response(jsonEncode(['spam.example']), 200);
        }
        if (p == '/api/v1/domain_blocks') {
          return http.Response('{}', 200);
        }
        if (p == '/api/v1/lists' && request.method == 'POST') {
          return http.Response(
            jsonEncode({'id': 'l1', 'title': 'Core', 'exclusive': true}),
            200,
          );
        }
        if (p == '/api/v1/lists/l1' && request.method == 'PUT') {
          return http.Response(
            jsonEncode({'id': 'l1', 'title': 'Core Dev', 'exclusive': false}),
            200,
          );
        }
        if (p == '/api/v1/lists/l1/accounts') {
          return http.Response(
            request.method == 'GET' ? jsonEncode([]) : '{}',
            200,
          );
        }
        if (p == '/api/v1/lists/l1' && request.method == 'DELETE') {
          return http.Response('{}', 200);
        }
        if (p == '/api/v1/tags/flutter/follow' ||
            p == '/api/v1/tags/flutter/unfollow') {
          return http.Response(jsonEncode({'name': 'flutter'}), 200);
        }
        if (p == '/api/v1/follow_requests/7/authorize' ||
            p == '/api/v1/follow_requests/7/reject') {
          return http.Response(jsonEncode({'id': '7'}), 200);
        }
        if (p == '/api/v1/scheduled_statuses/s1' && request.method == 'PUT') {
          return http.Response(
            jsonEncode({
              'id': 's1',
              'scheduled_at': '2027-01-01T12:00:00Z',
              'params': {'text': 'Later'},
            }),
            200,
          );
        }
        if (p == '/api/v1/scheduled_statuses/s1' &&
            request.method == 'DELETE') {
          return http.Response('{}', 200);
        }
        if (p == '/api/v1/announcements/a1/dismiss') {
          return http.Response('{}', 200);
        }
        if (p == '/api/v1/trends/tags') {
          return http.Response(
            jsonEncode([
              {
                'name': 'dart',
                'history': [
                  {'uses': '10', 'accounts': '4'},
                ],
              },
            ]),
            200,
          );
        }
        if (p == '/api/v1/trends/links') {
          return http.Response(
            jsonEncode([
              {'url': 'https://dart.dev', 'title': 'Dart'},
            ]),
            200,
          );
        }
        if (p == '/api/v1/statuses' && request.method == 'POST') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['scheduled_at'], isNotNull);
          return http.Response(
            jsonEncode({
              'id': 'sched_1',
              'uri': '',
              'url': '',
              'content': '',
              'created_at': '2026-12-29T00:00:00Z',
              'account': {'id': '1', 'username': 'me', 'acct': 'me'},
            }),
            200,
          );
        }
        return http.Response('[]', 200);
      });

      final client = MastodonClient(
        instanceUrl: 'https://mastodon.social',
        accessToken: 'tok',
        httpClient: mock,
      );

      final createdFilter = await client.createFilter(
        title: 'Spam',
        context: const ['home'],
        filterAction: 'hide',
      );
      expect(createdFilter.id, 'f1');
      final updatedFilter = await client.updateFilter(
        'f1',
        title: 'Spam v2',
        context: const ['home', 'public'],
        keywordsAttributes: const [
          (id: 'k1', keyword: 'buy now', wholeWord: true, destroy: true),
        ],
      );
      expect(updatedFilter.title, 'Spam v2');
      await client.deleteFilter('f1');

      expect((await client.muteAccount('42', duration: 3600)).muting, isTrue);
      expect((await client.unmuteAccount('42')).muting, isFalse);
      expect((await client.blockAccount('42')).blocking, isTrue);
      expect((await client.unblockAccount('42')).blocking, isFalse);
      expect(await client.fetchDomainBlocks(), ['spam.example']);
      await client.blockDomain('bad.example');
      await client.unblockDomain('bad.example');

      final list = await client.createList(title: 'Core', exclusive: true);
      expect(list.id, 'l1');
      final updatedList = await client.updateList('l1', title: 'Core Dev');
      expect(updatedList.title, 'Core Dev');
      await client.addAccountsToList('l1', const ['42']);
      await client.removeAccountsFromList('l1', const ['42']);
      await client.deleteList('l1');

      expect((await client.followTag('#flutter')).name, 'flutter');
      expect((await client.unfollowTag('flutter')).name, 'flutter');

      await client.authorizeFollowRequest('7');
      await client.rejectFollowRequest('7');

      await client.postStatus(
        text: 'Scheduled hello',
        sanitizeLinks: true,
        scheduledAt: DateTime.utc(2027, 1, 1, 12, 0),
      );
      final resched = await client.updateScheduledStatus(
        's1',
        scheduledAt: DateTime.utc(2027, 1, 1, 12, 0),
      );
      expect(resched.text, 'Later');
      await client.cancelScheduledStatus('s1');

      await client.dismissAnnouncement('a1');
      expect((await client.fetchTrendingTags()).single.name, 'dart');
      expect((await client.fetchTrendingLinks()).single.title, 'Dart');

      expect(calls, contains('DELETE /api/v1/domain_blocks'));
      expect(calls, contains('POST /api/v1/announcements/a1/dismiss'));
    });

    test(
      'throws MastodonApiException with server error message on HTTP failure',
      () async {
        final mock = MockClient(
          (_) async =>
              http.Response(jsonEncode({'error': 'Record not found'}), 404),
        );
        final client = MastodonClient(
          instanceUrl: 'https://mastodon.social',
          httpClient: mock,
        );
        await expectLater(
          () => client.fetchStatus('missing'),
          throwsA(
            isA<MastodonApiException>()
                .having((e) => e.statusCode, 'statusCode', 404)
                .having((e) => e.message, 'message', 'Record not found'),
          ),
        );
      },
    );
  });

  group('AmicClient extended API', () {
    test('covers graph, why-not, search, crawl, summary, approved notes, history, and sync', () async {
      final mock = MockClient((request) async {
        final p = request.url.path;
        if (p.startsWith('/v1/graph/')) {
          return http.Response(
            jsonEncode({
              'personOfInterest': '@alice@mastodon.social',
              'generatedAt': '2026-12-28T00:00:00Z',
              'nodes': [
                {
                  'id': 'n1',
                  'name': 'Alice',
                  'langs': ['en'],
                  'topics': ['tech'],
                  'inclination': 'dev',
                  'seed': true,
                  'followed': false,
                  'quality': 0.9,
                  'cluster': 'core',
                },
              ],
              'edges': [
                {
                  'from': 'n1',
                  'to': 'n2',
                  'weight': 1.0,
                  'layers': ['follow'],
                },
              ],
              'suggestions': [],
            }),
            200,
          );
        }
        if (p.startsWith('/v1/why-not/')) {
          return http.Response(
            jsonEncode({
              'personOfInterest': '@alice@mastodon.social',
              'actor': '@bob@infosec.exchange',
              'suggested': false,
              'reason': 'already_followed',
              'message': 'You already follow this actor.',
            }),
            200,
          );
        }
        if (p == '/v1/search') {
          return http.Response(
            jsonEncode({
              'actors': [
                {
                  'id': 'a1',
                  'username': 'bob',
                  'host': 'infosec.exchange',
                  'label': '@bob@infosec.exchange',
                },
              ],
            }),
            200,
          );
        }
        if (p == '/v1/crawl') {
          return http.Response(jsonEncode({'message': 'Queued'}), 200);
        }
        if (p == '/v1/summary') {
          return http.Response(
            jsonEncode({
              'actors': 1000,
              'follows': 5000,
              'topics': {'tech': 200},
              'languages': {'en': 800},
              'hosts': {'mastodon.social': 300},
            }),
            200,
          );
        }
        if (p == '/v1/me/approved' && request.method == 'GET') {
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
                  'note': 'Great dev',
                },
              ],
            }),
            200,
          );
        }
        if (p == '/v1/me/history' && request.method == 'GET') {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 1,
                  'kind': 'search',
                  'query': 'elixir',
                  'label': 'elixir',
                },
              ],
            }),
            200,
          );
        }
        if (p == '/v1/me/approved/note' ||
            p == '/v1/me/approved' ||
            p == '/v1/me/sync' ||
            p == '/v1/me/follow' ||
            p == '/v1/me/bookmarks') {
          return http.Response(jsonEncode({'ok': true}), 200);
        }
        return http.Response(jsonEncode({'error': 'Not found'}), 404);
      });

      final client = AmicClient(
        sessionCookie: 'amic_session=abc',
        csrfToken: 'csrf_1',
        httpClient: mock,
      );

      final graph = await client.fetchGraph('@alice@mastodon.social');
      expect(graph.nodes.single.name, 'Alice');
      expect(graph.edges.single.from, 'n1');

      final whyNot = await client.fetchWhyNot(
        personOfInterest: '@alice@mastodon.social',
        candidateActor: '@bob@infosec.exchange',
      );
      expect(whyNot.suggested, isFalse);
      expect(whyNot.reason, 'already_followed');

      expect(
        (await client.searchActors('bob')).single.host,
        'infosec.exchange',
      );
      expect(await client.queueCrawl('@bob@infosec.exchange'), 'Queued');
      expect((await client.fetchSummary()).actors, 1000);

      final approved = await client.fetchApproved();
      expect(approved.items.single.note, 'Great dev');
      await client.approveSuggestion('@ada@mastodon.social');
      await client.setApprovedNote(
        actor: '@ada@mastodon.social',
        note: 'Updated',
      );
      await client.removeApproved('@ada@mastodon.social');

      expect((await client.fetchHistory()).single.query, 'elixir');
      await client.addBookmark('@ada@mastodon.social');
      await client.followActor('@ada@mastodon.social');
      await client.unfollowActor('@ada@mastodon.social');
      await client.triggerSync();
      await client.disableSync();
    });
  });
}
