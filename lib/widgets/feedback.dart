import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'glass.dart';

/// Short message at the bottom of the screen ("Deleted “Math”.").
void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Error body for a list that failed to load.
class LoadError extends StatelessWidget {
  const LoadError({super.key, required this.what, required this.error});
  final String what;
  final Object error;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(
        'Couldn’t load $what.\n\n$error',
        textAlign: TextAlign.center,
      ),
    ),
  );
}

/// One entry of a row's "⋯" menu. [destructive] entries (Delete) are red,
/// as on iOS.
PopupMenuItem<T> menuItem<T>(
  T value,
  IconData icon,
  String label, {
  bool destructive = false,
}) => PopupMenuItem(
  value: value,
  height: 48,
  child: Builder(
    builder: (context) {
      final color = destructive ? Theme.of(context).colorScheme.error : null;
      return Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 16,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
          const SizedBox(width: 24),
          Icon(icon, size: 20, color: color),
        ],
      );
    },
  ),
);

/// The "⋯" button that opens a row's menu. Secondary colour, so it
/// doesn't compete with the row's title.
const moreIcon = _MoreIcon();

class _MoreIcon extends StatelessWidget {
  const _MoreIcon();

  @override
  Widget build(BuildContext context) => Icon(
    Icons.more_horiz_rounded,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
  );
}

/// Runs [task] behind a dialog with a spinner and [label] that can't be
/// dismissed, so the student can't tap anything else while files are being
/// copied. Returns the task's result (or rethrows its error).
Future<T> runWithProgress<T>(
  BuildContext context,
  String label,
  Future<T> Function() task,
) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  showGlassDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            const CupertinoActivityIndicator(radius: 12),
            const SizedBox(width: 18),
            Expanded(child: Text(label)),
          ],
        ),
      ),
    ),
  );
  try {
    return await task();
  } finally {
    navigator.pop();
  }
}

/// Runs a save/delete and, if it throws, tells the student [failure]
/// ("Couldn’t rename “Math”.") instead of failing silently. Returns true if
/// it worked. Used for every change the student makes, so failures always
/// look the same.
Future<bool> tryAction(
  BuildContext context,
  String failure,
  Future<void> Function() action,
) async {
  try {
    await action();
    return true;
  } catch (_) {
    if (context.mounted) showMessage(context, failure);
    return false;
  }
}
