import 'package:flutter_test/flutter_test.dart';
import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/models/thread_node.dart';
import 'package:mammoth/screens/amic_hub_screen.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/thread_tree_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('buildThreadTree', () {
    test('reconstructs nested hierarchy and handles collapsing cleanly', () {
      final sample = AppState.buildSampleThread();
      final tree = buildThreadTree(
        focalStatus: sample.focal,
        context: sample.context,
      );

      expect(tree.rootReplies.length, 1);
      final r1 = tree.rootReplies.first;
      expect(r1.status.id, 's_r1');
      expect(r1.depth, 0);
      expect(r1.children.length, 2);
      expect(r1.totalDescendants, 4);

      final r1a = r1.children[0];
      final r1b = r1.children[1];
      expect(r1a.status.id, 's_r1a');
      expect(r1a.depth, 1);
      expect(r1a.hasChildren, isFalse);

      expect(r1b.status.id, 's_r1b');
      expect(r1b.depth, 1);
      expect(r1b.showReplyContext, isTrue);
      expect(r1b.totalDescendants, 2);

      // Expanded: all 5 replies visible.
      expect(tree.flattenVisible(const {}).length, 5);

      // Collapsing s_r1b hides its 2 descendants (s_r1b1, s_r1b1a).
      final collapsedMid = tree.flattenVisible({'s_r1b'});
      expect(collapsedMid.map((n) => n.status.id), ['s_r1', 's_r1a', 's_r1b']);

      // Collapsing root reply s_r1 hides all 4 descendants.
      final collapsedRoot = tree.flattenVisible({'s_r1'});
      expect(collapsedRoot.map((n) => n.status.id), ['s_r1']);
    });

    test('attaches orphan descendants safely without dropping them', () {
      const acct = StatusAccount(
        id: '1',
        username: 'a',
        acct: 'a@host',
        displayName: 'A',
      );
      final now = DateTime.now().toUtc();
      final focal = Status(
        id: 'root',
        uri: '',
        url: '',
        account: acct,
        contentHtml: '<p>root</p>',
        createdAt: now,
      );
      final orphan = Status(
        id: 'orphan',
        uri: '',
        url: '',
        account: acct,
        inReplyToId: 'missing_parent',
        contentHtml: '<p>orphan</p>',
        createdAt: now.add(const Duration(minutes: 1)),
      );

      final tree = buildThreadTree(
        focalStatus: focal,
        context: StatusContext(ancestors: const [], descendants: [orphan]),
      );

      expect(tree.rootReplies.length, 1);
      expect(tree.rootReplies.first.status.id, 'orphan');
    });
  });

  testWidgets(
    'ThreadTreeView anchors focal post at top of viewport even with ancestors above it',
    (tester) async {
      const acct = StatusAccount(
        id: '1',
        username: 'a',
        acct: 'a@host',
        displayName: 'Author',
      );
      final now = DateTime.now().toUtc();
      final ancestors = List.generate(
        6,
        (i) => Status(
          id: 'anc_$i',
          uri: 'https://host/statuses/anc_$i',
          url: 'https://host/@a/anc_$i',
          account: acct,
          inReplyToId: i == 0 ? null : 'anc_${i - 1}',
          contentHtml:
              '<p>Ancestor message number $i with enough text to occupy vertical space in the thread.</p>',
          createdAt: now.subtract(Duration(minutes: 20 - i)),
        ),
      );
      final focal = Status(
        id: 'focal_msg',
        uri: 'https://host/statuses/focal_msg',
        url: 'https://host/@a/focal_msg',
        account: acct,
        inReplyToId: 'anc_5',
        contentHtml: '<p>Target focal message!</p>',
        createdAt: now,
      );

      final tree = buildThreadTree(
        focalStatus: focal,
        context: StatusContext(ancestors: ancestors, descendants: const []),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(),
          home: Scaffold(body: ThreadTreeView(tree: tree, sanitizeLinks: true)),
        ),
      );
      await tester.pumpAndSettle();

      // Focal post must be anchored directly at the top of the viewport (y == 0).
      final focalFinder = find.byKey(const Key('thread_focal_post'));
      expect(focalFinder, findsOneWidget);
      expect(tester.getTopLeft(focalFinder).dy, equals(0.0));

      // Scrolling up (dragging downward) reveals the direct parent ancestor above it.
      await tester.drag(focalFinder, const Offset(0, 260));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ancestor message number 5'), findsOneWidget);
    },
  );

  testWidgets(
    'AmicHubScreen pre-fills Person of Interest with active account and updates on switch',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();

      const first = Account(
        id: 'mastodon:alice@mastodon.social',
        kind: ServerKind.mastodon,
        instanceUrl: 'https://mastodon.social',
        username: 'alice',
        acct: 'alice@mastodon.social',
        displayName: 'Alice',
        accessToken: 'tok1',
      );
      const second = Account(
        id: 'mastodon:bob@mastodon.ml',
        kind: ServerKind.mastodon,
        instanceUrl: 'https://mastodon.ml',
        username: 'bob',
        acct: 'bob@mastodon.ml',
        displayName: 'Bob',
        accessToken: 'tok2',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(),
          home: Scaffold(body: AmicHubScreen(appState: appState)),
        ),
      );

      // Adding the first account after mount pre-fills Person of Interest.
      await appState.addOrUpdateAccount(first);
      await tester.pump();
      final poiField = tester.widget<TextField>(find.byType(TextField).first);
      expect(poiField.controller?.text, first.amicIdentity);

      // Switching the active account updates the pre-filled Person of Interest.
      await appState.addOrUpdateAccount(second, setActive: false);
      await appState.switchAccount(second.id);
      await tester.pump();
      expect(poiField.controller?.text, second.amicIdentity);
    },
  );
}
