import 'package:flutter_test/flutter_test.dart';
import 'package:mammoth/models/feed_thread_group.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/feed_thread_card.dart';
import 'package:material_ui/material_ui.dart';

Status _status(
  String id, {
  String author = 'Alice',
  String? inReplyToId,
  required int minuteOffset,
  String text = '',
}) {
  return Status(
    id: id,
    uri: 'https://mastodon.social/statuses/$id',
    url: 'https://mastodon.social/@$author/$id',
    account: StatusAccount(
      id: 'u_$author',
      username: author.toLowerCase(),
      acct: '${author.toLowerCase()}@mastodon.social',
      displayName: author,
    ),
    contentHtml: '<p>${text.isNotEmpty ? text : "Message $id"}</p>',
    createdAt: DateTime.utc(2026, 12, 28, 9, minuteOffset),
    inReplyToId: inReplyToId,
  );
}

void main() {
  group('buildFeedThreadGroups', () {
    test(
      'places single reply at true nesting depth with top and bottom expanders',
      () {
        final root = _status('root', author: 'Root', minuteOffset: 0);
        final r1 = _status(
          'r1',
          author: 'Rachel',
          inReplyToId: 'root',
          minuteOffset: 1,
        );
        final r2 = _status(
          'r2',
          author: 'Aleksei',
          inReplyToId: 'r1',
          minuteOffset: 2,
        );
        final r3 = _status(
          'r3',
          author: 'Bob',
          inReplyToId: 'r2',
          minuteOffset: 3,
        );

        // Feed contains only r2.
        final groups = buildFeedThreadGroups(
          statuses: [r2],
          contextsByStatusId: {
            'r2': StatusContext(ancestors: [root, r1], descendants: [r3]),
          },
        );

        expect(groups.length, 1);
        final group = groups.first;
        expect(group.rootId, 'root');
        expect(group.initialVisibleIds, {'r2'});

        final slots = group.buildSlots(const {});
        expect(slots.length, 3);
        expect(slots[0], isA<FeedExpanderSlot>());
        expect((slots[0] as FeedExpanderSlot).position, ExpanderPosition.top);
        expect((slots[0] as FeedExpanderSlot).hiddenCount, 2);

        expect(slots[1], isA<FeedVisibleNodeSlot>());
        final visible = (slots[1] as FeedVisibleNodeSlot).node;
        expect(visible.status.id, 'r2');
        expect(visible.depth, 2);

        expect(slots[2], isA<FeedExpanderSlot>());
        expect(
          (slots[2] as FeedExpanderSlot).position,
          ExpanderPosition.bottom,
        );
        expect((slots[2] as FeedExpanderSlot).hiddenCount, 1);
      },
    );

    test(
      'collapses consecutive same-thread feed messages into one thread group',
      () {
        final root = _status('root', author: 'Root', minuteOffset: 0);
        final rachel = _status(
          'r1',
          author: 'Rachel',
          inReplyToId: 'root',
          minuteOffset: 1,
          text: 'Rahelkodon или Rahelkadon?',
        );
        final aleksei = _status(
          'r2',
          author: 'Aleksei',
          inReplyToId: 'r1',
          minuteOffset: 3,
          text: 'пока рабочее название mammoth',
        );
        final followUp = _status(
          'r3',
          author: 'Rachel',
          inReplyToId: 'r2',
          minuteOffset: 5,
        );

        // Mastodon feed is newest-first: Aleksei then Rachel consecutively.
        final groups = buildFeedThreadGroups(
          statuses: [aleksei, rachel],
          contextsByStatusId: {
            'r2': StatusContext(
              ancestors: [root, rachel],
              descendants: [followUp],
            ),
            'r1': StatusContext(
              ancestors: [root],
              descendants: [aleksei, followUp],
            ),
          },
        );

        expect(groups.length, 1);
        final group = groups.first;
        expect(group.initialVisibleIds, {'r1', 'r2'});

        final slots = group.buildSlots(const {});
        // Top expander (root) -> Rachel (depth 1) -> Aleksei (depth 2) -> Bottom expander (r3)
        expect(slots.length, 4);
        expect((slots[0] as FeedExpanderSlot).position, ExpanderPosition.top);
        expect((slots[0] as FeedExpanderSlot).hiddenCount, 1);
        expect((slots[1] as FeedVisibleNodeSlot).node.status.id, 'r1');
        expect((slots[1] as FeedVisibleNodeSlot).node.depth, 1);
        expect((slots[2] as FeedVisibleNodeSlot).node.status.id, 'r2');
        expect((slots[2] as FeedVisibleNodeSlot).node.depth, 2);
        expect(
          (slots[3] as FeedExpanderSlot).position,
          ExpanderPosition.bottom,
        );
        expect((slots[3] as FeedExpanderSlot).hiddenCount, 1);
      },
    );

    test('keeps non-consecutive same-thread messages separate', () {
      final root = _status('root', author: 'Root', minuteOffset: 0);
      final r1 = _status(
        'r1',
        author: 'Rachel',
        inReplyToId: 'root',
        minuteOffset: 1,
      );
      final unrelated = _status('other', author: 'Charlie', minuteOffset: 2);
      final r2 = _status(
        'r2',
        author: 'Aleksei',
        inReplyToId: 'r1',
        minuteOffset: 3,
      );

      final groups = buildFeedThreadGroups(
        statuses: [r2, unrelated, r1],
        contextsByStatusId: {
          'r2': StatusContext(ancestors: [root, r1], descendants: const []),
          'r1': StatusContext(ancestors: [root], descendants: [r2]),
        },
      );

      expect(groups.length, 3);
      expect(groups[0].initialVisibleIds, {'r2'});
      expect(groups[1].initialVisibleIds, {'other'});
      expect(groups[2].initialVisibleIds, {'r1'});
    });

    test('renders middle gap expander when visible feed messages skip intermediate replies', () {
      final root = _status('root', author: 'Root', minuteOffset: 0);
      final mid = _status(
        'mid',
        author: 'Mid',
        inReplyToId: 'root',
        minuteOffset: 1,
      );
      final leaf = _status(
        'leaf',
        author: 'Leaf',
        inReplyToId: 'mid',
        minuteOffset: 2,
      );

      final groups = buildFeedThreadGroups(
        statuses: [leaf, root],
        contextsByStatusId: {
          'leaf': StatusContext(ancestors: [root, mid], descendants: const []),
          'root': StatusContext(ancestors: const [], descendants: [mid, leaf]),
        },
      );

      expect(groups.length, 1);
      final slots = groups.first.buildSlots(const {});
      expect(slots.length, 3);
      expect((slots[0] as FeedVisibleNodeSlot).node.status.id, 'root');
      expect((slots[1] as FeedExpanderSlot).position, ExpanderPosition.middle);
      expect((slots[1] as FeedExpanderSlot).hiddenCount, 1);
      expect((slots[2] as FeedVisibleNodeSlot).node.status.id, 'leaf');
    });
  });

  testWidgets(
    'FeedThreadCard expands top and bottom hidden messages and collapses back',
    (tester) async {
      final root = _status(
        'root',
        author: 'RootAuthor',
        minuteOffset: 0,
        text: 'Root post',
      );
      final r1 = _status(
        'r1',
        author: 'Rachel',
        inReplyToId: 'root',
        minuteOffset: 1,
        text: 'Rachel reply',
      );
      final r2 = _status(
        'r2',
        author: 'Aleksei',
        inReplyToId: 'r1',
        minuteOffset: 2,
        text: 'Aleksei reply',
      );
      final r3 = _status(
        'r3',
        author: 'BottomAuthor',
        inReplyToId: 'r2',
        minuteOffset: 3,
        text: 'Later reply',
      );

      final groups = buildFeedThreadGroups(
        statuses: [r2, r1],
        contextsByStatusId: {
          'r2': StatusContext(ancestors: [root, r1], descendants: [r3]),
          'r1': StatusContext(ancestors: [root], descendants: [r2, r3]),
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: FeedThreadCard(
                group: groups.first,
                sanitizeLinks: true,
                onOpenThread: (_) {},
              ),
            ),
          ),
        ),
      );

      // Initially Rachel & Aleksei are visible; root & later reply are behind expanders.
      expect(find.text('Rachel'), findsOneWidget);
      expect(find.text('Aleksei'), findsOneWidget);
      expect(find.text('Root post'), findsNothing);
      expect(find.text('Later reply'), findsNothing);
      expect(find.text('Show 1 earlier message in thread'), findsOneWidget);
      expect(find.text('Show 1 more reply'), findsOneWidget);

      // Tap top expander -> root appears inline.
      await tester.tap(find.text('Show 1 earlier message in thread'));
      await tester.pumpAndSettle();
      expect(find.text('Root post'), findsOneWidget);

      // Tap bottom expander -> later reply appears inline.
      await tester.tap(find.text('Show 1 more reply'));
      await tester.pumpAndSettle();
      expect(find.text('Later reply'), findsOneWidget);

      // Tap Collapse -> returns to compact feed slice.
      await tester.tap(find.byKey(const Key('collapse_feed_thread_root')));
      await tester.pumpAndSettle();
      expect(find.text('Root post'), findsNothing);
      expect(find.text('Later reply'), findsNothing);
      expect(find.text('Show 1 earlier message in thread'), findsOneWidget);
    },
  );
}
