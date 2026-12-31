import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mammoth/models/feed_thread_group.dart';
import 'package:mammoth/state/feed_read_tracker.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/collapsed_read_block_tile.dart';

import 'helpers/fixtures.dart';

CollapsedReadBlockEntry _block({required int postCount, DateTime? readAt}) {
  final groups = <FeedThreadGroup>[
    for (var i = 0; i < postCount; i++)
      buildUnifiedFeedThreadGroups(
        items: mergeUnifiedFeedItems([
          AccountStatusRef(
            account: kTestMastodonAccount,
            status: testStatus('s$i'),
          ),
        ]),
        contextsByKey: const {},
      ).single,
  ];
  return CollapsedReadBlockEntry(
    blockKey: 'read_block_s0_s${postCount - 1}',
    groups: groups,
    readAt: readAt ?? DateTime.utc(2026, 6, 1, 12),
  );
}

Widget _wrap(Widget child) => MaterialApp(
  theme: buildMammothTheme(brightness: Brightness.dark),
  home: Scaffold(body: child),
);

void main() {
  test(
    'CollapsedReadBlockEntry.postCount sums the visible posts in the block',
    () {
      expect(_block(postCount: 1).postCount, 1);
      expect(_block(postCount: 3).postCount, 3);
    },
  );

  testWidgets('label uses the singular form for a single post', (tester) async {
    final block = _block(
      postCount: 1,
      readAt: DateTime.now().toUtc().subtract(const Duration(minutes: 15)),
    );
    final tile = CollapsedReadBlockTile(
      block: block,
      expanded: false,
      onToggle: () {},
      groupBuilder: (_, _) => const SizedBox.shrink(),
    );

    expect(tile.label, 'Read 15 minutes ago · 1 post');

    await tester.pumpWidget(_wrap(tile));
    expect(find.text('Read 15 minutes ago · 1 post'), findsOneWidget);
  });

  testWidgets('label uses the plural form for multiple posts', (tester) async {
    final block = _block(
      postCount: 4,
      readAt: DateTime.now().toUtc().subtract(const Duration(hours: 2)),
    );
    final tile = CollapsedReadBlockTile(
      block: block,
      expanded: false,
      onToggle: () {},
      groupBuilder: (_, _) => const SizedBox.shrink(),
    );

    expect(tile.label, 'Read 2 hours ago · 4 posts');
    await tester.pumpWidget(_wrap(tile));
    expect(find.text('Read 2 hours ago · 4 posts'), findsOneWidget);
  });

  testWidgets('tapping the banner invokes onToggle', (tester) async {
    var toggles = 0;
    await tester.pumpWidget(
      _wrap(
        CollapsedReadBlockTile(
          block: _block(postCount: 2),
          expanded: false,
          onToggle: () => toggles++,
          groupBuilder: (_, _) => const SizedBox.shrink(),
        ),
      ),
    );

    await tester.tap(find.byIcon(Icons.done_all_rounded));
    expect(toggles, 1);
  });

  testWidgets('collapsed block renders no groups; expanded renders each one', (
    tester,
  ) async {
    final block = _block(postCount: 3);
    var builtGroups = 0;

    await tester.pumpWidget(
      _wrap(
        CollapsedReadBlockTile(
          block: block,
          expanded: false,
          onToggle: () {},
          groupBuilder: (_, _) {
            builtGroups++;
            return const SizedBox(height: 20);
          },
        ),
      ),
    );
    expect(builtGroups, 0);

    await tester.pumpWidget(
      _wrap(
        CollapsedReadBlockTile(
          block: block,
          expanded: true,
          onToggle: () {},
          groupBuilder: (_, _) {
            builtGroups++;
            return const SizedBox(height: 20);
          },
        ),
      ),
    );
    expect(builtGroups, 3);
  });
}
