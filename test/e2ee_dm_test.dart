import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mammoth/core/e2ee_service.dart';
import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/screens/compose_screen.dart';
import 'package:mammoth/screens/profile_screen.dart';
import 'package:mammoth/screens/tools/conversations_screen.dart';
import 'package:mammoth/services/e2ee_key_store.dart';
import 'package:mammoth/services/mastodon_client.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/post_body.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('E2eeService (FEP-e2ee-dm Tier 1)', () {
    test('generates identity, encodes/parses 92-char mkey1, computes symmetric Safety Numbers', () async {
      final alice = await E2eeService.generateIdentity();
      final bob = await E2eeService.generateIdentity();

      final encoded = alice.publicKey.encode();
      expect(encoded.startsWith('mkey1:'), isTrue);
      expect(encoded.length, 92);

      final parsed = await E2eePublicKey.tryParse('My key is $encoded!');
      expect(parsed, isNotNull);
      expect(parsed!.keyId, alice.publicKey.keyId);
      expect(parsed.encode(), encoded);

      final snAB = await alice.publicKey.safetyNumberWith(bob.publicKey);
      final snBA = await bob.publicKey.safetyNumberWith(alice.publicKey);
      expect(snAB, snBA);
      expect(snAB.split('-').length, 6);
    });

    test('encrypts to recipient and self, verifies signature, and rejects third parties', () async {
      final alice = await E2eeService.generateIdentity();
      final bob = await E2eeService.generateIdentity();
      final eve = await E2eeService.generateIdentity();

      final envelope = await E2eeService.encryptMessage(
        plaintext: 'Meet at 19:00 by the fountain.',
        sender: alice,
        recipients: [bob.publicKey],
      );
      expect(envelope.startsWith(kE2eeEnvelopePrefix), isTrue);
      expect(envelope.contains('fountain'), isFalse);

      // Bob decrypts and verifies Alice's signature.
      final bobDecrypted = await E2eeService.decryptMessage(
        rawText: '@bob@mastodon.social\n$envelope',
        myIdentity: bob,
        expectedSenderKey: alice.publicKey,
      );
      expect(bobDecrypted.plaintext, 'Meet at 19:00 by the fountain.');
      expect(bobDecrypted.signatureVerified, isTrue);

      // Alice can decrypt her own sent message.
      final aliceDecrypted = await E2eeService.decryptMessage(
        rawText: envelope,
        myIdentity: alice,
        expectedSenderKey: alice.publicKey,
      );
      expect(aliceDecrypted.plaintext, 'Meet at 19:00 by the fountain.');
      expect(aliceDecrypted.signatureVerified, isTrue);

      // Wrong expected sender key flags signatureVerified == false.
      final wrongSig = await E2eeService.decryptMessage(
        rawText: envelope,
        myIdentity: bob,
        expectedSenderKey: eve.publicKey,
      );
      expect(wrongSig.signatureVerified, isFalse);

      // Eve cannot decrypt.
      await expectLater(
        () => E2eeService.decryptMessage(rawText: envelope, myIdentity: eve),
        throwsA(isA<E2eeException>()),
      );
    });

    test('embeds and recovers inline encrypted media attachments', () async {
      final alice = await E2eeService.generateIdentity();
      final bob = await E2eeService.generateIdentity();
      final fakePng = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4]);

      final envelope = await E2eeService.encryptMessage(
        plaintext: 'Tiny icon attached',
        sender: alice,
        recipients: [bob.publicKey],
        inlineMedia: [
          E2eeInlineMedia(
            mimeType: 'image/png',
            bytes: fakePng,
            alt: 'Tiny icon',
          ),
        ],
      );

      final decrypted = await E2eeService.decryptMessage(
        rawText: envelope,
        myIdentity: bob,
        expectedSenderKey: alice.publicKey,
      );
      expect(decrypted.plaintext, 'Tiny icon attached');
      expect(decrypted.inlineMedia.length, 1);
      expect(decrypted.inlineMedia.first.mimeType, 'image/png');
      expect(decrypted.inlineMedia.first.alt, 'Tiny icon');
      expect(decrypted.inlineMedia.first.bytes, fakePng);
    });

    test('exports and imports passphrase-encrypted identity backup', () async {
      final alice = await E2eeService.generateIdentity();
      final backup = await E2eeService.exportEncryptedBackup(
        alice,
        passphrase: 'correct-horse-battery-staple',
      );
      expect(backup.startsWith(kE2eeBackupPrefix), isTrue);

      final restored = await E2eeService.importEncryptedBackup(
        backup,
        passphrase: 'correct-horse-battery-staple',
      );
      expect(restored.publicKey.encode(), alice.publicKey.encode());
      expect(restored.encPrivateBytes, alice.encPrivateBytes);

      await expectLater(
        () => E2eeService.importEncryptedBackup(backup, passphrase: 'wrong'),
        throwsA(anything),
      );
    });
  });

  group('E2eeKeyStore (TOFU & Persistence)', () {
    test(
      'pins peer keys, detects key changes, and extracts keys from profiles',
      () async {
        final store = E2eeKeyStore();
        await store.init();

        final bob1 = await E2eeService.generateIdentity();
        final bob2 = await E2eeService.generateIdentity();

        final first = await store.observePeerKey(
          '@bob@mastodon.social',
          bob1.publicKey,
        );
        expect(first.keyChanged, isFalse);
        expect(first.pinned.verified, isFalse);

        await store.markPeerVerified('bob@mastodon.social', true);
        expect(store.pinnedPeerFor('bob@mastodon.social')?.verified, isTrue);

        // Observing a different key triggers keyChanged warning without overwriting.
        final changed = await store.observePeerKey(
          'bob@mastodon.social',
          bob2.publicKey,
        );
        expect(changed.keyChanged, isTrue);
        expect(changed.pinned.encodedKey, bob1.publicKey.encode());

        // Explicitly accepting updates the pin and resets verified.
        final accepted = await store.acceptChangedPeerKey(
          'bob@mastodon.social',
          bob2.publicKey,
        );
        expect(accepted.encodedKey, bob2.publicKey.encode());
        expect(accepted.verified, isFalse);

        // Profile extraction prefers Mammoth Key field.
        final profile = AccountProfile(
          account: const StatusAccount(
            id: '1',
            username: 'bob',
            acct: 'bob@mastodon.social',
            displayName: 'Bob',
          ),
          fields: [
            ProfileField(
              name: 'Mammoth Key',
              valueHtml: bob2.publicKey.encode(),
            ),
          ],
        );
        final extracted = await E2eeKeyStore.extractPublicKeyFromProfile(
          profile,
        );
        expect(extracted?.keyId, bob2.publicKey.keyId);
      },
    );
  });

  group('E2EE UI integration', () {
    const aliceAccount = Account(
      id: 'mastodon:alice@mastodon.social',
      kind: ServerKind.mastodon,
      instanceUrl: 'https://mastodon.social',
      username: 'alice',
      acct: 'alice@mastodon.social',
      displayName: 'Alice',
      accessToken: 'tok-alice',
    );

    testWidgets(
      'PostBody decrypts E2EE message inline and shows verified badge',
      (tester) async {
        final store = E2eeKeyStore();
        final alice = await store.getOrCreateIdentity(aliceAccount.id);
        final bob = await E2eeService.generateIdentity();
        await store.observePeerKey('bob@mastodon.social', bob.publicKey);

        final env = await E2eeService.encryptMessage(
          plaintext: 'Top secret plans',
          sender: bob,
          recipients: [alice.publicKey],
        );

        final status = Status(
          id: 'dm1',
          uri: 'https://mastodon.social/statuses/dm1',
          url: 'https://mastodon.social/@bob/dm1',
          account: const StatusAccount(
            id: '2',
            username: 'bob',
            acct: 'bob@mastodon.social',
            displayName: 'Bob',
          ),
          contentHtml: '<p>@alice $env</p>',
          createdAt: DateTime.utc(2026, 12, 29),
          visibility: 'direct',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: buildMammothTheme(),
            home: Scaffold(
              body: PostBody(
                status: status,
                sanitizeLinks: true,
                e2eeKeyStore: store,
                viewerAccountId: aliceAccount.id,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('post_e2ee_decrypted_dm1')),
          findsOneWidget,
        );
        expect(find.text('E2EE · Verified'), findsOneWidget);
        expect(find.text('Top secret plans'), findsOneWidget);
      },
    );

    testWidgets(
      'ComposeScreen encrypts direct messages when E2EE lock is enabled',
      (tester) async {
        final appState = AppState();
        await appState.init();
        await appState.addOrUpdateAccount(aliceAccount);

        final bob = await E2eeService.generateIdentity();
        await appState.e2eeKeyStore.observePeerKey(
          'bob@mastodon.social',
          bob.publicKey,
        );

        String? sentStatusBody;
        MastodonClient mockFactory(Account account) => MastodonClient(
          instanceUrl: account.instanceUrl,
          accessToken: account.accessToken,
          httpClient: MockClient((request) async {
            if (request.url.path == '/api/v1/statuses' &&
                request.method == 'POST') {
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              sentStatusBody = body['status'] as String;
              return http.Response(
                jsonEncode({
                  'id': 's99',
                  'uri': 'https://mastodon.social/statuses/s99',
                  'url': 'https://mastodon.social/@alice/s99',
                  'content': '<p>$sentStatusBody</p>',
                  'created_at': '2026-12-29T00:00:00Z',
                  'account': {'id': '1', 'username': 'alice', 'acct': 'alice'},
                }),
                200,
              );
            }
            return http.Response('[]', 200);
          }),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: buildMammothTheme(),
            home: ComposeScreen(
              appState: appState,
              account: aliceAccount,
              initialDirectRecipient: '@bob@mastodon.social',
              initialEncryptDirect: true,
              clientFactory: mockFactory,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextField).first,
          '@bob@mastodon.social Confidential hello!',
        );
        await tester.tap(find.text('Publish'));
        await tester.pumpAndSettle();

        expect(sentStatusBody, isNotNull);
        expect(sentStatusBody!, contains('@bob@mastodon.social'));
        expect(sentStatusBody!, contains(kE2eeEnvelopePrefix));
        expect(sentStatusBody!, isNot(contains('Confidential hello!')));

        final bobDecrypted = await E2eeService.decryptMessage(
          rawText: sentStatusBody!,
          myIdentity: bob,
        );
        expect(bobDecrypted.plaintext, 'Confidential hello!');
      },
    );

    testWidgets(
      'ProfileScreen shows E2EE badge & Safety Number, and ConversationsScreen decrypts inbox & publishes key',
      (tester) async {
        final appState = AppState();
        await appState.init();
        await appState.addOrUpdateAccount(aliceAccount);

        final aliceId = await appState.e2eeKeyStore.getOrCreateIdentity(
          aliceAccount.id,
        );
        final bobId = await E2eeService.generateIdentity();
        final env = await E2eeService.encryptMessage(
          plaintext: 'Hello in DM inbox!',
          sender: bobId,
          recipients: [aliceId.publicKey],
        );

        var publishedKeyField = false;
        MastodonClient mockFactory(Account account) => MastodonClient(
          instanceUrl: account.instanceUrl,
          accessToken: account.accessToken,
          httpClient: MockClient((request) async {
            final p = request.url.path;
            if (p == '/api/v1/accounts/55') {
              return http.Response(
                jsonEncode({
                  'id': '55',
                  'username': 'bob',
                  'acct': 'bob@mastodon.social',
                  'display_name': 'Bob',
                  'url': 'https://mastodon.social/@bob',
                  'fields': [
                    {'name': 'Mammoth Key', 'value': bobId.publicKey.encode()},
                  ],
                }),
                200,
              );
            }
            if (p == '/api/v1/conversations') {
              return http.Response(
                jsonEncode([
                  {
                    'id': 'conv_1',
                    'unread': true,
                    'accounts': [
                      {
                        'id': '55',
                        'username': 'bob',
                        'acct': 'bob@mastodon.social',
                        'display_name': 'Bob',
                      },
                    ],
                    'last_status': {
                      'id': 'dm_10',
                      'uri': 'https://mastodon.social/statuses/dm_10',
                      'url': 'https://mastodon.social/@bob/dm_10',
                      'content': '<p>@alice $env</p>',
                      'created_at': '2026-12-29T00:00:00Z',
                      'visibility': 'direct',
                      'account': {
                        'id': '55',
                        'username': 'bob',
                        'acct': 'bob@mastodon.social',
                        'display_name': 'Bob',
                      },
                    },
                  },
                ]),
                200,
              );
            }
            if (p == '/api/v1/accounts/verify_credentials') {
              return http.Response(
                jsonEncode({
                  'source': {'fields': []},
                }),
                200,
              );
            }
            if (p == '/api/v1/accounts/update_credentials' &&
                request.method == 'PATCH') {
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              final fields = body['fields_attributes'] as List<dynamic>;
              publishedKeyField = fields.any(
                (f) =>
                    f['name'] == 'Mammoth Key' &&
                    f['value'] == aliceId.publicKey.encode(),
              );
              return http.Response('{}', 200);
            }
            return http.Response('[]', 200);
          }),
        );

        // 1. ProfileScreen discovers Bob's key & opens Safety Number dialog.
        await tester.pumpWidget(
          MaterialApp(
            theme: buildMammothTheme(),
            home: ProfileScreen(
              appState: appState,
              viewerAccount: aliceAccount,
              initialAccount: const StatusAccount(
                id: '55',
                username: 'bob',
                acct: 'bob@mastodon.social',
                displayName: 'Bob',
              ),
              clientFactory: mockFactory,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('profile_e2ee_badge')), findsOneWidget);
        await tester.tap(find.byKey(const Key('profile_e2ee_badge')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('profile_e2ee_safety_number')),
          findsOneWidget,
        );

        // Mark verified closes the dialog and updates the badge.
        await tester.tap(find.text('Mark verified'));
        await tester.pumpAndSettle();
        expect(find.text('E2EE Verified'), findsOneWidget);

        // 2. ConversationsScreen decrypts Bob's DM inline & publishes Alice's key.
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: buildMammothTheme(),
            home: ConversationsScreen(
              appState: appState,
              clientFactory: mockFactory,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Hello in DM inbox!'), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('conversations_e2ee_keys_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('e2ee_publish_key_button')));
        await tester.pumpAndSettle();

        expect(publishedKeyField, isTrue);
        expect(
          find.text('Published Mammoth Key to profile fields.'),
          findsOneWidget,
        );
      },
    );
  });
}
