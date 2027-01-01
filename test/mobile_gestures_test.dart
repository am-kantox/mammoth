import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/models/thread_node.dart';
import 'package:mammoth/screens/home_shell.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/image_viewer_dialog.dart';
import 'package:mammoth/widgets/mobile_gestures.dart';
import 'package:mammoth/widgets/thread_tree_view.dart';

Status _status(String id, {String? inReplyToId, String text = 'Hello'}) {
  return Status(
    id: id,
    uri: 'https://mastodon.social/@user/$id',
    url: 'https://mastodon.social/@user/$id',
    account: StatusAccount(
      id: 'u_$id',
      username: 'user$id',
      acct: 'user$id@mastodon.social',
      displayName: 'User $id',
    ),
    contentHtml: '<p>$text</p>',
    createdAt: DateTime.utc(2026, 6, 1, 12, 0),
    inReplyToId: inReplyToId,
  );
}

void main() {
  testWidgets('SwipeActionTile triggers bounce-back start and end callbacks', (
    tester,
  ) async {
    var startCount = 0;
    var endCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMammothTheme(brightness: Brightness.dark),
        home: Scaffold(
          body: SwipeActionTile(
            itemKey: const ValueKey('swipe_item'),
            startAction: const SwipeActionConfig(
              icon: Icons.reply_rounded,
              color: Colors.blue,
              label: 'Reply',
            ),
            onStartAction: () async => startCount++,
            endAction: const SwipeActionConfig(
              icon: Icons.bookmark_add_outlined,
              color: Colors.amber,
              label: 'Bookmark',
            ),
            onEndAction: () async => endCount++,
            child: const SizedBox(
              height: 64,
              width: double.infinity,
              child: Center(child: Text('Swipeable post')),
            ),
          ),
        ),
      ),
    );

    await tester.drag(find.text('Swipeable post'), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(startCount, 1);
    expect(endCount, 0);
    // Non-dismissing tile stays mounted.
    expect(find.text('Swipeable post'), findsOneWidget);

    await tester.drag(find.text('Swipeable post'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(endCount, 1);
    expect(find.text('Swipeable post'), findsOneWidget);
  });

  testWidgets('DoubleTapHeartOverlay fires double-tap and long-press', (
    tester,
  ) async {
    var doubleTapped = 0;
    var longPressed = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMammothTheme(brightness: Brightness.dark),
        home: Scaffold(
          body: DoubleTapHeartOverlay(
            onDoubleTap: () => doubleTapped++,
            onLongPress: () => longPressed++,
            child: const SizedBox(
              height: 80,
              width: 240,
              child: Center(child: Text('Heart target')),
            ),
          ),
        ),
      ),
    );

    final target = find.text('Heart target');
    await tester.tap(target);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(doubleTapped, 1);

    await tester.longPress(target);
    await tester.pumpAndSettle();
    expect(longPressed, 1);
  });

  testWidgets('showPostActionsSheet and showAccountActionPickerSheet work', (
    tester,
  ) async {
    final s = _status('42', text: 'Check this post');
    var quoted = false;
    Account? pickedAccount;

    const acct1 = Account(
      id: 'mastodon:a@example.social',
      kind: ServerKind.mastodon,
      instanceUrl: 'https://example.social',
      username: 'a',
      acct: 'a@example.social',
      displayName: 'Alice',
      accessToken: 'tok1',
    );
    const acct2 = Account(
      id: 'mastodon:b@example.social',
      kind: ServerKind.mastodon,
      instanceUrl: 'https://example.social',
      username: 'b',
      acct: 'b@example.social',
      displayName: 'Bob',
      accessToken: 'tok2',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMammothTheme(brightness: Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                ElevatedButton(
                  onPressed: () => showPostActionsSheet(
                    context: context,
                    status: s,
                    onQuote: () => quoted = true,
                  ),
                  child: const Text('Open post sheet'),
                ),
                ElevatedButton(
                  onPressed: () => showAccountActionPickerSheet(
                    context: context,
                    title: 'Boost',
                    accounts: const [acct1, acct2],
                    onSelectAccount: (a) => pickedAccount = a,
                    extraActionLabel: 'Quote post',
                    onExtraAction: () => quoted = true,
                  ),
                  child: const Text('Open account picker'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open post sheet'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('post_sheet_copy_text')), findsOneWidget);
    expect(find.byKey(const Key('post_sheet_copy_link')), findsOneWidget);
    await tester.tap(find.byKey(const Key('post_sheet_quote')));
    await tester.pumpAndSettle();
    expect(quoted, isTrue);

    await tester.tap(find.text('Open account picker'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('account_picker_extra_action')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const Key('account_picker_mastodon:b@example.social')),
    );
    await tester.pumpAndSettle();
    expect(pickedAccount?.id, acct2.id);
  });

  testWidgets('ImageViewer supports vertical swipe-to-dismiss', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMammothTheme(brightness: Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showImageViewer(
                context,
                attachments: const [
                  MediaAttachment(
                    id: 'm1',
                    type: 'image',
                    url: 'https://example.social/photo.png',
                    previewUrl: 'https://example.social/photo.png',
                  ),
                ],
              ),
              child: const Text('Open viewer'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open viewer'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('image_viewer_swipe_dismiss')), findsOneWidget);

    await tester.drag(
      find.byKey(const Key('image_viewer_swipe_dismiss')),
      const Offset(0, 220),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('image_viewer_swipe_dismiss')), findsNothing);
  });

  testWidgets(
    'HomeShell long-pressing AppBar avatar cycles account and Compose FAB opens Quick Compose',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();

      const acct1 = Account(
        id: 'mastodon:alice@mastodon.social',
        kind: ServerKind.mastodon,
        instanceUrl: 'https://mastodon.social',
        username: 'alice',
        acct: 'alice@mastodon.social',
        displayName: 'Alice',
        accessToken: 'tok1',
      );
      const acct2 = Account(
        id: 'mastodon:bob@mastodon.ml',
        kind: ServerKind.mastodon,
        instanceUrl: 'https://mastodon.ml',
        username: 'bob',
        acct: 'bob@mastodon.ml',
        displayName: 'Bob',
        accessToken: 'tok2',
      );
      await appState.addOrUpdateAccount(acct1, setActive: true);
      await appState.addOrUpdateAccount(acct2, setActive: false);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: HomeShell(appState: appState),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(appState.activeAccount?.id, acct1.id);

      await tester.longPress(find.byKey(const Key('appbar_account_avatar')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(appState.activeAccount?.id, acct2.id);

      await tester.longPress(find.byKey(const Key('compose_fab_gesture')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('quick_compose_new_post')), findsOneWidget);
      expect(find.byKey(const Key('quick_compose_dm')), findsOneWidget);
    },
  );

  testWidgets(
    'ThreadTreeView long-pressing a reply node collapses its branch',
    (tester) async {
      final root = _status('root', text: 'Root focal post');
      final reply = _status('r1', inReplyToId: 'root', text: 'Parent reply');
      final child = _status(
        'r2',
        inReplyToId: 'r1',
        text: 'Nested child reply',
      );

      final tree = buildThreadTree(
        focalStatus: root,
        context: StatusContext(
          ancestors: const [],
          descendants: [reply, child],
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: Scaffold(
            body: ThreadTreeView(tree: tree, sanitizeLinks: false),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Nested child reply'), findsOneWidget);

      await tester.longPress(find.text('Parent reply'));
      await tester.pumpAndSettle();

      expect(find.text('Nested child reply'), findsNothing);
    },
  );
}
