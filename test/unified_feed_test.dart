import 'package:flutter_test/flutter_test.dart';
import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/feed_thread_group.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/account_switcher_sheet.dart';
import 'package:mammoth/widgets/feed_thread_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _acctSocial = Account(
  id: 'mastodon:alice@mastodon.social',
  kind: ServerKind.mastodon,
  instanceUrl: 'https://mastodon.social',
  username: 'alice',
  acct: 'alice@mastodon.social',
  displayName: 'Alice (Social)',
  accessToken: 'tok1',
);

const _acctInfosec = Account(
  id: 'mastodon:alice@infosec.exchange',
  kind: ServerKind.mastodon,
  instanceUrl: 'https://infosec.exchange',
  username: 'alice',
  acct: 'alice@infosec.exchange',
  displayName: 'Alice (Infosec)',
  accessToken: 'tok2',
);

Status _makeStatus(
  String id, {
  required String uri,
  required int minuteOffset,
  String? inReplyToId,
  String text = 'Hello',
}) {
  return Status(
    id: id,
    uri: uri,
    url: uri,
    account: const StatusAccount(
      id: 'u1',
      username: 'author',
      acct: 'author@mastodon.ml',
      displayName: 'Author',
    ),
    contentHtml: '<p>$text</p>',
    createdAt: DateTime.utc(2026, 12, 28, 11, minuteOffset),
    inReplyToId: inReplyToId,
  );
}

void main() {
  group('mergeUnifiedFeedItems', () {
    test('deduplicates shared posts by status.uri and sorts newest-first', () {
      const sharedUri = 'https://mastodon.ml/users/author/statuses/999';
      final fromSocial = _makeStatus('10', uri: sharedUri, minuteOffset: 5);
      final fromInfosec = _makeStatus('777', uri: sharedUri, minuteOffset: 5);
      final onlyInfosec = _makeStatus(
        '778',
        uri: 'https://infosec.exchange/users/bob/statuses/2',
        minuteOffset: 10,
      );
      final onlySocial = _makeStatus(
        '9',
        uri: 'https://mastodon.social/users/carol/statuses/1',
        minuteOffset: 1,
      );

      final merged = mergeUnifiedFeedItems([
        AccountStatusRef(account: _acctSocial, status: fromSocial),
        AccountStatusRef(account: _acctInfosec, status: fromInfosec),
        AccountStatusRef(account: _acctInfosec, status: onlyInfosec),
        AccountStatusRef(account: _acctSocial, status: onlySocial),
      ]);

      expect(merged.length, 3);
      // Sorted newest-first: minute 10 -> minute 5 -> minute 1.
      expect(merged[0].status.id, '778');
      expect(merged[0].accounts.map((a) => a.id), [_acctInfosec.id]);

      expect(merged[1].status.uri, sharedUri);
      expect(merged[1].accounts.map((a) => a.id), [
        _acctSocial.id,
        _acctInfosec.id,
      ]);

      expect(merged[2].status.id, '9');
      expect(merged[2].accounts.map((a) => a.id), [_acctSocial.id]);
    });
  });

  group('buildUnifiedFeedThreadGroups', () {
    test(
      'merges consecutive same-thread posts and preserves source accounts',
      () {
        final root = _makeStatus(
          '1',
          uri: 'https://mastodon.ml/statuses/1',
          minuteOffset: 1,
        );
        final r1 = _makeStatus(
          '2',
          uri: 'https://mastodon.ml/statuses/2',
          inReplyToId: '1',
          minuteOffset: 2,
        );
        final r2 = _makeStatus(
          '3',
          uri: 'https://mastodon.ml/statuses/3',
          inReplyToId: '2',
          minuteOffset: 3,
        );

        final items = mergeUnifiedFeedItems([
          AccountStatusRef(account: _acctSocial, status: r2),
          AccountStatusRef(account: _acctSocial, status: r1),
          AccountStatusRef(account: _acctInfosec, status: r1),
        ]);

        final groups = buildUnifiedFeedThreadGroups(
          items: items,
          contextsByKey: {
            '${_acctSocial.id}:3': StatusContext(
              ancestors: [root, r1],
              descendants: const [],
            ),
            '${_acctSocial.id}:2': StatusContext(
              ancestors: [root],
              descendants: [r2],
            ),
          },
        );

        expect(groups.length, 1);
        final g = groups.first;
        expect(g.primaryAccount?.id, _acctSocial.id);
        expect(g.sourceAccounts.map((a) => a.id), [
          _acctSocial.id,
          _acctInfosec.id,
        ]);
        expect(g.initialVisibleIds, {'2', '3'});
      },
    );
  });

  testWidgets(
    'FeedThreadCard renders colored right-edge ribbons for multi-account items',
    (tester) async {
      final s = _makeStatus(
        '10',
        uri: 'https://mastodon.ml/statuses/10',
        minuteOffset: 5,
        text: 'Shared across accounts',
      );
      final items = mergeUnifiedFeedItems([
        AccountStatusRef(account: _acctSocial, status: s),
        AccountStatusRef(account: _acctInfosec, status: s),
      ]);
      final groups = buildUnifiedFeedThreadGroups(
        items: items,
        contextsByKey: const {},
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(),
          home: Scaffold(
            body: FeedThreadCard(
              group: groups.first,
              sanitizeLinks: true,
              showAccountRibbon: true,
              onOpenThread: (_) {},
            ),
          ),
        ),
      );

      expect(
        find.byKey(Key('account_ribbon_10_${_acctSocial.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('account_ribbon_10_${_acctInfosec.id}')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'AccountSwitcherSheet forces Show in main feed ON for single account and allows toggling for multiple',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();
      await appState.addOrUpdateAccount(_acctSocial);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(),
          home: Scaffold(
            body: AccountSwitcherSheet(appState: appState, onAddAccount: () {}),
          ),
        ),
      );

      final singleSwitch = tester.widget<Switch>(
        find.byKey(Key('account_show_in_feed_${_acctSocial.id}')),
      );
      expect(singleSwitch.value, isTrue);
      expect(singleSwitch.onChanged, isNull);
      expect(find.text('Show in main feed (always on)'), findsOneWidget);

      await appState.setAccountShowInMainFeed(_acctSocial.id, false);
      expect(appState.accounts.single.showInMainFeed, isTrue);

      await appState.addOrUpdateAccount(_acctInfosec);
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(Key('account_show_in_feed_${_acctInfosec.id}')),
      );
      await tester.pumpAndSettle();
      expect(
        appState.accounts
            .firstWhere((a) => a.id == _acctInfosec.id)
            .showInMainFeed,
        isFalse,
      );

      await appState.removeAccount(_acctSocial.id);
      await tester.pumpAndSettle();
      expect(appState.accounts.single.id, _acctInfosec.id);
      expect(appState.accounts.single.showInMainFeed, isTrue);
    },
  );
}
