/// Checks that a reorder request lists exactly the current siblings,
/// each once. Prevents a stale or buggy UI list from giving two items the
/// same position or dropping one from the ordering.
void checkReorderIds(Iterable<int> currentIds, List<int> orderedIds) {
  final current = currentIds.toSet();
  final ordered = orderedIds.toSet();
  final sameItems =
      ordered.length == orderedIds.length &&
      current.length == ordered.length &&
      current.containsAll(ordered);
  if (!sameItems) {
    throw ArgumentError.value(
      orderedIds,
      'orderedIds',
      'must list every sibling exactly once',
    );
  }
}

/// `sort_order` for a new item: max + 1, or 0 if there are no siblings yet.
/// New items appear at the bottom (SPEC §4).
int nextSortOrder(int? currentMax) => currentMax == null ? 0 : currentMax + 1;
