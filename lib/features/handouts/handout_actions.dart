import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../data/providers.dart';
import '../../services/import_service.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/feedback.dart';
import '../../widgets/glass.dart';
import '../reader/reader_screen.dart';

// Handout actions used by more than one screen: the module's handout list
// and search both open handouts, and both must handle a missing file the
// same way (SPEC §6).
//
// Each action takes the handout's full [name], e.g. "Math – Limits" (D30),
// for its messages: the row itself only holds the student's own part.

/// Opens the reader, or offers Replace file / Remove if the file is gone.
/// Checks the file right now rather than trusting a list label, which may
/// still be loading.
Future<void> openHandout(
  BuildContext context,
  WidgetRef ref,
  Handout h,
  String name,
) async {
  bool exists;
  try {
    exists =
        await ref
            .read(storageServiceProvider)
            .existingHandoutFile(h.storedFilename) !=
        null;
  } catch (_) {
    exists = false;
  }
  if (!context.mounted) return;
  if (!exists) {
    // Refresh the "File missing" label of that module's list.
    ref.invalidate(missingHandoutsProvider(h.moduleId));
    await _fixMissing(context, ref, h, name);
    return;
  }
  await Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => ReaderScreen(handoutId: h.id)),
  );
}

/// Asks, then deletes the handout: the row first, its app copy only after
/// that committed (SPEC §6). The student's original download is untouched.
Future<void> deleteHandout(
  BuildContext context,
  WidgetRef ref,
  Handout h,
  String name,
) async {
  final repo = ref.read(handoutRepoProvider);
  final storage = ref.read(storageServiceProvider);
  final confirmed = await showConfirmDialog(
    context,
    title: 'Delete handout?',
    // Wording from SPEC §6.
    message:
        'Removes “$name” from SHELMS. '
        'Your original download is not affected.',
    confirmLabel: 'Delete',
  );
  if (!confirmed || !context.mounted) return;

  final ok = await tryAction(context, 'Couldn’t delete “$name”.', () async {
    final stored = await repo.delete(h.id);
    if (stored != null) await storage.deleteHandoutFiles([stored]);
  });
  if (ok && context.mounted) {
    showMessage(context, 'Deleted “$name”.');
  }
}

enum _MissingAction { replace, remove }

/// "File missing" (SPEC §6): Replace file (keeps name and place) or Remove.
Future<void> _fixMissing(
  BuildContext context,
  WidgetRef ref,
  Handout h,
  String name,
) async {
  final action = await showModalBottomSheet<_MissingAction>(
    context: context,
    // A floating frosted panel with margins, like an iOS action sheet.
    builder: (context) {
      final theme = Theme.of(context);
      final error = theme.colorScheme.error;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          child: GlassPanel(
            blur: true,
            radius: 30,
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 22, 22, 6),
                    child: Row(
                      children: [
                        Icon(Icons.error_outline_rounded, color: error),
                        const SizedBox(width: 10),
                        Text('File missing', style: theme.textTheme.titleLarge),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
                    child: Text(
                      'SHELMS can’t find its copy of “$name”. '
                      'Pick the PDF again (it was “${h.originalFilename}”) to '
                      'replace it, or remove the handout.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 22),
                    leading: Icon(
                      Icons.find_replace_rounded,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Replace file'),
                    subtitle: const Text('Keeps the name and where it is'),
                    onTap: () => Navigator.pop(context, _MissingAction.replace),
                  ),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 22),
                    leading: Icon(Icons.delete_outline_rounded, color: error),
                    title: Text('Remove', style: TextStyle(color: error)),
                    onTap: () => Navigator.pop(context, _MissingAction.remove),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
  if (!context.mounted) return;
  switch (action) {
    case _MissingAction.replace:
      await _replaceFile(context, ref, h, name);
    case _MissingAction.remove:
      await deleteHandout(
        context,
        ref,
        h,
        name,
      ); // still asks to confirm (rule 6)
    case null:
      break;
  }
}

Future<void> _replaceFile(
  BuildContext context,
  WidgetRef ref,
  Handout h,
  String name,
) async {
  final service = ref.read(importServiceProvider);
  final PickedPdf? picked;
  try {
    picked = await ref.read(pickOnePdfProvider)();
  } catch (_) {
    if (context.mounted) showMessage(context, 'Couldn’t open the file picker.');
    return;
  }
  if (picked == null || !context.mounted) return; // cancelled

  final ReplaceResult result;
  try {
    result = await runWithProgress(
      context,
      'Replacing file…',
      () => service.replaceFile(h.id, picked!),
    );
  } catch (_) {
    // replaceFile reports expected failures in its result; this is for the
    // unexpected (e.g. the database can't be read). The handout is unchanged.
    if (context.mounted) {
      showMessage(context, 'Couldn’t replace the file of “$name”.');
    }
    return;
  }
  if (!context.mounted) return;
  final problem = result.problem;
  showMessage(
    context,
    problem != null
        ? '${picked.name} ${problem.sentence}. “$name” wasn’t changed.'
        : result.sameFileAsBefore
        ? 'Replaced the file of “$name”.'
        : 'Replaced the file of “$name”. '
              'Note: it’s a different PDF from the one first imported.',
  );
}
