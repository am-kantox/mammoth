import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/state/app_state.dart';

/// Shared test fixtures.
///
/// These shapes were duplicated (with small drifts) across
/// `timeline_scroll_anchor_test.dart`, `notifications_test.dart`,
/// `unified_feed_test.dart`, and others. Centralising them keeps the fixtures
/// consistent and makes the tests read as assertions about behaviour rather
/// than setup.

/// A signed-in Mastodon account. Defaults to `alice@mastodon.social`.
const Account kTestMastodonAccount = Account(
  id: 'mastodon:alice@mastodon.social',
  kind: ServerKind.mastodon,
  instanceUrl: 'https://mastodon.social',
  username: 'alice',
  acct: 'alice@mastodon.social',
  displayName: 'Alice',
  accessToken: 'tok',
  isReadOnly: false,
);

/// A second signed-in Mastodon account on a different instance.
const Account kTestMastodonAccount2 = Account(
  id: 'mastodon:alice@infosec.exchange',
  kind: ServerKind.mastodon,
  instanceUrl: 'https://infosec.exchange',
  username: 'alice',
  acct: 'alice@infosec.exchange',
  displayName: 'Alice (Infosec)',
  accessToken: 'tok2',
  isReadOnly: false,
);

/// A read-only (guest) Mastodon account.
const Account kTestReadOnlyAccount = Account(
  id: 'mastodon:guest@mastodon.social',
  kind: ServerKind.mastodon,
  instanceUrl: 'https://mastodon.social',
  username: 'guest',
  acct: 'mastodon.social',
  displayName: 'mastodon.social',
  isReadOnly: true,
);

/// A Lemmy account.
const Account kTestLemmyAccount = Account(
  id: 'lemmy:alice@lemmy.world',
  kind: ServerKind.lemmy,
  instanceUrl: 'https://lemmy.world',
  username: 'alice',
  acct: 'alice@lemmy.world',
  displayName: 'Alice (Lemmy)',
  accessToken: 'jwt',
  isReadOnly: false,
  software: 'lemmy',
);

/// An Amic account.
const Account kTestAmicAccount = Account(
  id: 'amic:alice@amic.oeditus.com',
  kind: ServerKind.amic,
  instanceUrl: 'https://amic.oeditus.com',
  username: 'alice',
  acct: '@alice@amic.oeditus.com',
  displayName: 'Alice (Amic)',
  sessionCookie: 'amic_session=abc',
  csrfToken: 'csrf',
  isReadOnly: false,
);

/// A `Status` JSON payload as returned by `/api/v1/timelines/*`.
///
/// [createdAt] defaults to a fixed instant so tests are deterministic.
Map<String, dynamic> testStatusJson(
  String id, {
  DateTime? createdAt,
  String text = 'Hello from the Fediverse',
  String accountId = 'u1',
  String username = 'alice',
  String acct = 'alice@mastodon.social',
  String displayName = 'Alice',
  String? inReplyToId,
  String? uri,
}) {
  final created = (createdAt ?? DateTime.utc(2026, 6, 1, 12)).toUtc();
  return {
    'id': id,
    'uri': uri ?? 'https://mastodon.social/@$username/$id',
    'url': uri ?? 'https://mastodon.social/@$username/$id',
    'created_at': created.toIso8601String(),
    'content': '<p>$text</p>',
    'in_reply_to_id': ?inReplyToId,
    'account': {
      'id': accountId,
      'username': username,
      'acct': acct,
      'display_name': displayName,
    },
  };
}

/// A `Status` model built directly (no JSON round-trip).
Status testStatus(
  String id, {
  DateTime? createdAt,
  String text = 'Hello from the Fediverse',
  String? inReplyToId,
  String? uri,
  StatusAccount? account,
  int repliesCount = 0,
  int favouritesCount = 0,
  bool favourited = false,
  bool reblogged = false,
  bool bookmarked = false,
  String visibility = 'public',
  String? language = 'en',
  List<MediaAttachment> mediaAttachments = const [],
}) {
  final created = (createdAt ?? DateTime.utc(2026, 6, 1, 12)).toUtc();
  final resolvedUri = uri ?? 'https://mastodon.social/@alice/$id';
  return Status(
    id: id,
    uri: resolvedUri,
    url: resolvedUri,
    account:
        account ??
        const StatusAccount(
          id: 'u1',
          username: 'alice',
          acct: 'alice@mastodon.social',
          displayName: 'Alice',
        ),
    contentHtml: '<p>$text</p>',
    createdAt: created,
    inReplyToId: inReplyToId,
    repliesCount: repliesCount,
    favouritesCount: favouritesCount,
    favourited: favourited,
    reblogged: reblogged,
    bookmarked: bookmarked,
    visibility: visibility,
    language: language,
    mediaAttachments: mediaAttachments,
  );
}

/// A `StatusAccount` for a remote author.
const StatusAccount kTestAuthor = StatusAccount(
  id: 'u1',
  username: 'alice',
  acct: 'alice@mastodon.social',
  displayName: 'Alice',
);

/// Boots an [AppState] against an empty in-memory `SharedPreferences` store.
///
/// Call `TestWidgetsFlutterBinding.ensureInitialized()` (or be inside a
/// `testWidgets`) before using this.
Future<AppState> testAppState({
  List<Account> accounts = const [],
  Map<String, Object> initialPrefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(initialPrefs);
  final appState = AppState();
  await appState.init();
  for (final account in accounts) {
    await appState.addOrUpdateAccount(account);
  }
  return appState;
}

/// Pumps a widget inside a themed `MaterialApp` at a phone-sized surface.
Future<void> pumpThemedWidget(
  WidgetTester tester,
  Widget child, {
  Size surfaceSize = const Size(420, 900),
}) async {
  tester.view.physicalSize = surfaceSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: Brightness.dark),
      home: Scaffold(body: child),
    ),
  );
}
