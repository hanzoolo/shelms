import 'package:flutter/material.dart';

import 'glass.dart';

/// Asks before something destructive. Returns true only if the student
/// pressed the confirm button (tapping outside or Cancel → false).
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  final confirmed = await showGlassDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// "1 handout", "3 handouts", "0 handouts".
String countOf(int n, String singular) => '$n $singular${n == 1 ? '' : 's'}';

/// What a subject holds, under its name (D29): "2 modules · 5 handouts",
/// or "Empty".
String subjectContents(int modules, int handouts) => modules == 0
    ? 'Empty'
    : '${countOf(modules, 'module')} · ${countOf(handouts, 'handout')}';

/// What a module holds, under its name (D29): "3 handouts", or "Empty".
String moduleContents(int handouts) =>
    handouts == 0 ? 'Empty' : countOf(handouts, 'handout');
