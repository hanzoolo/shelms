import 'package:flutter/material.dart';

import 'feedback.dart';

/// A list the student can reorder by dragging the handle on each row.
/// Used for subjects, modules, and handouts.
///
/// After a drop, the new order is shown immediately (`_pending`) while it is
/// saved. Without this the row would jump back to its old place for a moment,
/// until the database stream sends the saved order.
class ReorderableItems<T> extends StatefulWidget {
  const ReorderableItems({
    super.key,
    required this.items,
    required this.idOf,
    required this.tileBuilder,
    required this.onReorder,
    this.header,
    this.scrollController,
    this.padding = EdgeInsets.zero,
  });

  final List<T> items;
  final int Function(T item) idOf;

  /// Builds one row. Put [dragHandle] somewhere in it.
  final Widget Function(BuildContext context, T item, Widget dragHandle)
  tileBuilder;

  /// Saves the order; receives every id in its new position.
  final Future<void> Function(List<int> orderedIds) onReorder;

  /// Shown above the rows and scrolls with them (the large title).
  final Widget? header;
  final ScrollController? scrollController;
  final EdgeInsets padding;

  @override
  State<ReorderableItems<T>> createState() => _ReorderableItemsState<T>();
}

class _ReorderableItemsState<T> extends State<ReorderableItems<T>> {
  List<T>? _pending;

  Future<void> _move(List<T> items, int oldIndex, int newIndex) async {
    final reordered = [...items];
    reordered.insert(newIndex, reordered.removeAt(oldIndex));
    setState(() => _pending = reordered);
    try {
      await widget.onReorder(reordered.map(widget.idOf).toList());
    } catch (_) {
      if (mounted) showMessage(context, 'Couldn’t save the new order.');
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _pending ?? widget.items;
    final handleColor = Theme.of(
      context,
    ).colorScheme.onSurfaceVariant.withValues(alpha: 0.5);
    return ReorderableListView.builder(
      scrollController: widget.scrollController,
      header: widget.header,
      // Drag only by the handle, so a long press doesn't start a drag
      // by accident while scrolling.
      buildDefaultDragHandles: false,
      padding: widget.padding,
      itemCount: items.length,
      // While dragged, the card lifts a little instead of getting Material's
      // square grey shadow, which didn't fit the rounded glass cards.
      proxyDecorator: (child, index, animation) => AnimatedBuilder(
        animation: animation,
        builder: (context, child) => Transform.scale(
          scale: 1 + 0.03 * Curves.easeOut.transform(animation.value),
          child: child,
        ),
        child: Material(type: MaterialType.transparency, child: child),
      ),
      // `onReorderItem` already corrects newIndex for the removed row.
      onReorderItem: (oldIndex, newIndex) => _move(items, oldIndex, newIndex),
      itemBuilder: (context, index) {
        final item = items[index];
        return Padding(
          key: ValueKey(widget.idOf(item)),
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: widget.tileBuilder(
            context,
            item,
            ReorderableDragStartListener(
              index: index,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 12, 12),
                child: Icon(
                  Icons.drag_handle_rounded,
                  color: handleColor,
                  semanticLabel: 'Drag to reorder',
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
