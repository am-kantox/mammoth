import 'package:material_ui/material_ui.dart';

import '../models/feed_thread_group.dart';
import '../state/feed_read_tracker.dart';
import '../theme/mammoth_theme.dart';

/// The banner that folds a contiguous run of previously-read feed groups into
/// a single "Read 12 minutes ago · 3 posts" row, expandable on tap.
///
/// Extracted from `timeline_screen.dart` so the count/label logic can be
/// tested directly rather than only through a full timeline widget test.
class CollapsedReadBlockTile extends StatelessWidget {
  const CollapsedReadBlockTile({
    super.key,
    required this.block,
    required this.expanded,
    required this.onToggle,
    required this.groupBuilder,
  });

  final CollapsedReadBlockEntry block;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget Function(FeedThreadGroup group, int index) groupBuilder;

  /// The banner's text, e.g. `Read 12 minutes ago · 3 posts`.
  String get label {
    final ago = formatReadAgoLabel(block.readAt);
    final count = block.postCount;
    final countLabel = count == 1 ? '1 post' : '$count posts';
    return '$ago · $countLabel';
  }

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: onToggle,
          child: Container(
            color: palette.surfaceElevated.withValues(alpha: 0.65),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(
                  Icons.done_all_rounded,
                  size: 16,
                  color: palette.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: palette.textSecondary,
                    ),
                  ),
                ),
                Icon(
                  expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: palette.textSecondary,
                ),
              ],
            ),
          ),
        ),
        if (expanded)
          for (var i = 0; i < block.groups.length; i++) ...[
            const Divider(height: 1),
            groupBuilder(block.groups[i], i),
          ],
      ],
    );
  }
}
