import 'package:flutter_test/flutter_test.dart';
import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/feed_thread_group.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/state/feed_read_tracker.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _acct = Account(
  id: 'mastodon:alice@mastodon.social',
  kind: ServerKind.mastodon,
  instanceUrl: 'https://mastodon.social',
  username: 'alice',
  acct: 'alice@mastodon.social',
  displayName: 'Alice',
  accessToken: 'tok',
);

const _author = StatusAccount(
  id: 'u1',
  username: 'bob',
  acct: 'bob@mastodon.social',
  displayName: 'Bob',
);

FeedThreadGroup _singleGroup(String id, DateTime createdAt) {
  final status = Status(
    id: id,
    uri: 'https://mastodon.social/statuses/$id',
    url: 'https://mastodon.social/@bob/$id',
    account: _author,
    contentHtml: '<p>Post $id</p>',
    createdAt: createdAt,
  );
  final items = mergeUnifiedFeedItems([
    AccountStatusRef(account: _acct, status: status),
  ]);
  return buildUnifiedFeedThreadGroups(
    items: items,
    contextsByKey: const {},
  ).single;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('formatReadAgoLabel formats relative read durations clearly', () {
    final now = DateTime.utc(2026, 12, 28, 15, 0);
    expect(
      formatReadAgoLabel(now.subtract(const Duration(seconds: 20)), now: now),
      'Read just now',
    );
    expect(
      formatReadAgoLabel(now.subtract(const Duration(minutes: 1)), now: now),
      'Read 1 minute ago',
    );
    expect(
      formatReadAgoLabel(now.subtract(const Duration(minutes: 15)), now: now),
      'Read 15 minutes ago',
    );
    expect(
      formatReadAgoLabel(now.subtract(const Duration(hours: 2)), now: now),
      'Read 2 hours ago',
    );
    expect(
      formatReadAgoLabel(now.subtract(const Duration(days: 1)), now: now),
      'Read yesterday',
    );
    expect(
      formatReadAgoLabel(now.subtract(const Duration(days: 3)), now: now),
      'Read 3 days ago',
    );
  });

  test('FeedReadTracker preserves read state, collapses only on idle/background, and skips redundant runs', () async {
    var now = DateTime.utc(2026, 12, 28, 12, 0);
    final tracker = FeedReadTracker(clock: () => now);
    await tracker.init();

    final g1 = _singleGroup('1', DateTime.utc(2026, 12, 28, 11, 55));
    final g2 = _singleGroup('2', DateTime.utc(2026, 12, 28, 11, 50));
    final g3 = _singleGroup('3', DateTime.utc(2026, 12, 28, 11, 45));
    final g4 = _singleGroup('4', DateTime.utc(2026, 12, 28, 11, 40));

    // Mark g2 and g3 read during active session -> NOT collapsed yet.
    expect(tracker.markGroupRead(g2), isTrue);
    expect(tracker.markGroupRead(g3), isTrue);
    final activeEntries = tracker.buildDisplayEntries([g1, g2, g3, g4]);
    expect(activeEntries.every((e) => e is ActiveFeedGroupEntry), isTrue);

    // App goes to background -> collapses read posts once.
    now = now.add(const Duration(minutes: 1));
    expect(await tracker.collapseIfIdle(), isTrue);

    // Repeated background/idle trigger with NO new activity -> no-op!
    now = now.add(const Duration(minutes: 5));
    expect(await tracker.collapseIfIdle(), isFalse);

    // Display entries fold contiguous read posts g2+g3 into one collapsed block.
    final collapsedEntries = tracker.buildDisplayEntries([g1, g2, g3, g4]);
    expect(collapsedEntries.length, 3);
    expect(collapsedEntries[0], isA<ActiveFeedGroupEntry>());
    expect(collapsedEntries[1], isA<CollapsedReadBlockEntry>());
    expect(collapsedEntries[2], isA<ActiveFeedGroupEntry>());

    final block = collapsedEntries[1] as CollapsedReadBlockEntry;
    expect(block.groups.map((g) => g.rootId), ['2', '3']);
    expect(block.postCount, 2);

    // Cold restart restores persisted read state & collapsed watermark.
    final restored = FeedReadTracker(clock: () => now);
    await restored.init();
    final restoredEntries = restored.buildDisplayEntries([g1, g2, g3, g4]);
    expect(restoredEntries.length, 3);
    expect(restoredEntries[1], isA<CollapsedReadBlockEntry>());

    tracker.dispose();
    restored.dispose();
  });
}
