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
  });
}
