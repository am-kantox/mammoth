import 'package:flutter_test/flutter_test.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/models/thread_node.dart';
import 'package:mammoth/state/app_state.dart';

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
}
