import 'package:material_ui/material_ui.dart';

import '../models/feed_thread_group.dart';

/// Reports the [BuildContext] of a mounted feed entry to a parent so the parent
/// can measure its position in the viewport.
///
/// **Mount/unmount ordering contract.** The parent keeps a map keyed by
/// [entryKey]. On a key change, `didUpdateWidget` calls `onUnmount(oldKey)`
/// *before* `onMount(newKey)`, and `onMount` overwrites the map slot. If two
/// entries transiently share a key during a rebuild, the map would lose one —
/// callers must therefore guard their `onUnmount` with an identity check on
/// the stored context (see `TimelineScreenState.buildDisplayEntry`).
class EntryViewportReporter extends StatefulWidget {
  const EntryViewportReporter({
    super.key,
    required this.entryKey,
    required this.statusIds,
    required this.onMount,
    required this.onUnmount,
    required this.child,
  });

  final String entryKey;
  final Set<String> statusIds;
  final void Function(String key, Set<String> statusIds, BuildContext context)
  onMount;
  final void Function(String key, BuildContext context) onUnmount;
  final Widget child;

  @override
  State<EntryViewportReporter> createState() => _EntryViewportReporterState();
}

class _EntryViewportReporterState extends State<EntryViewportReporter> {
  @override
  void initState() {
    super.initState();
    widget.onMount(widget.entryKey, widget.statusIds, context);
  }

  @override
  void didUpdateWidget(covariant EntryViewportReporter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entryKey != widget.entryKey) {
      oldWidget.onUnmount(oldWidget.entryKey, context);
    }
    widget.onMount(widget.entryKey, widget.statusIds, context);
  }

  @override
  void dispose() {
    widget.onUnmount(widget.entryKey, context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Reports the [BuildContext] of a mounted [FeedThreadGroup] card so the parent
/// can mark it read when it enters the viewport.
///
/// Follows the same mount/unmount ordering contract as [EntryViewportReporter].
class VisibleGroupReporter extends StatefulWidget {
  const VisibleGroupReporter({
    super.key,
    required this.trackingKey,
    required this.group,
    required this.onMount,
    required this.onUnmount,
    required this.child,
  });

  final String trackingKey;
  final FeedThreadGroup group;
  final void Function(String key, FeedThreadGroup group, BuildContext context)
  onMount;
  final void Function(String key, BuildContext context) onUnmount;
  final Widget child;

  @override
  State<VisibleGroupReporter> createState() => _VisibleGroupReporterState();
}

class _VisibleGroupReporterState extends State<VisibleGroupReporter> {
  @override
  void initState() {
    super.initState();
    widget.onMount(widget.trackingKey, widget.group, context);
  }

  @override
  void didUpdateWidget(covariant VisibleGroupReporter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trackingKey != widget.trackingKey) {
      oldWidget.onUnmount(oldWidget.trackingKey, context);
    }
    widget.onMount(widget.trackingKey, widget.group, context);
  }

  @override
  void dispose() {
    widget.onUnmount(widget.trackingKey, context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
