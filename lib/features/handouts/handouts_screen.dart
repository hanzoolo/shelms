import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../data/providers.dart';
import '../../data/repositories/name_rules.dart';
import '../../services/import_service.dart';
import '../../theme.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/feedback.dart';
import '../../widgets/format.dart';
import '../../widgets/glass.dart';
import '../../widgets/name_dialog.dart';
import '../../widgets/reorderable_items.dart';
import 'handout_actions.dart';
import 'import_review_screen.dart';

/// The handouts of one module (SPEC §7 screen 3): list, import, open,
/// rename, move, reorder, delete, details, and fixing a missing file
/// (open/delete/missing-file live in handout_actions.dart, shared with search).
class HandoutsScreen extends ConsumerWidget {
  const HandoutsScreen({
    super.key,
    required this.subjectId,
    required this.moduleId,
  });
  final int subjectId;
  final int moduleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handouts = ref.watch(handoutsProvider(moduleId));
    // Empty until the check finishes; rows then switch to "File missing".
    final missing = ref.watch(missingHandoutsProvider(moduleId)).value ?? {};
    final subject = ref
        .watch(subjectsProvider)
        .value
        ?.where((s) => s.id == subjectId)
        .firstOrNull;
    final subjectName = subject?.name;
    // Full name, e.g. "Math – Limits": the row only holds "Limits" (D30).
    String nameOf(Handout h) =>
        subjectName == null ? h.ownName : handoutName(subjectName, h.ownName);
    final moduleName = ref
        .watch(modulesProvider(subjectId))
        .value
        ?.where((m) => m.id == moduleId)
        .firstOrNull
        ?.name;

    final accent = AppColors.subject(
      subjectId,
      Theme.of(context).brightness,
      subject?.color,
    );

    return GlassPage(
      // Level cues (D29): back to the subject by name, subject-coloured glow.
      backLabel: subjectName,
      tint: accent,
      // Module name, with its subject above it, so the student knows
      // where they are.
      title: moduleName ?? '',
      eyebrow: subjectName,
      eyebrowColor: accent,
      floatingButton: GlassPillButton(
        icon: Icons.file_download_outlined,
        label: 'Import',
        onPressed: () => _import(context, ref),
      ),
      body: (_, scroll, header, padding) => handouts.when(
        loading: () => const Center(child: CupertinoActivityIndicator()),
        error: (e, _) => LoadError(what: 'handouts', error: e),
        data: (list) => list.isEmpty
            ? EmptyList(
                scroll: scroll,
                padding: padding,
                header: header,
                child: EmptyState(
                  icon: Icons.description_rounded,
                  title: 'No handouts yet',
                  message: 'Import PDFs you downloaded from ELMS.',
                  actionLabel: 'Import handouts',
                  onAction: () => _import(context, ref),
                ),
              )
            : ReorderableItems<Handout>(
                items: list,
                idOf: (h) => h.id,
                header: header,
                scrollController: scroll,
                padding: padding,
                onReorder: (ids) =>
                    ref.read(handoutRepoProvider).reorder(moduleId, ids),
                // `_`: actions use the screen's context, which outlives the row
                // (a deleted row's context is gone before its message shows).
                tileBuilder: (_, h, handle) => GlassTile(
                  child: ListTile(
                    leading: IconBadge(
                      icon: Icons.description_rounded,
                      color: accent,
                    ),
                    title: Text(nameOf(h)),
                    subtitle: missing.contains(h.id)
                        ? const _FileMissingLabel()
                        : Text(
                            [
                              if (h.pageCount != null)
                                formatPages(h.pageCount!),
                              formatSize(h.sizeBytes),
                            ].join(' · '),
                          ),
                    onTap: () => openHandout(context, ref, h, nameOf(h)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PopupMenuButton<_Action>(
                          tooltip: 'Handout options',
                          icon: moreIcon,
                          onSelected: (action) => switch (action) {
                            _Action.rename => _rename(
                              context,
                              ref,
                              h,
                              nameOf(h),
                              subjectName,
                            ),
                            _Action.move => _move(context, ref, h, nameOf(h)),
                            _Action.details => _details(context, ref, h),
                            _Action.delete => deleteHandout(
                              context,
                              ref,
                              h,
                              nameOf(h),
                            ),
                          },
                          itemBuilder: (_) => [
                            menuItem(
                              _Action.rename,
                              Icons.edit_outlined,
                              'Rename',
                            ),
                            menuItem(
                              _Action.move,
                              Icons.drive_file_move_outline,
                              'Move to module…',
                            ),
                            menuItem(
                              _Action.details,
                              Icons.info_outline_rounded,
                              'Details',
                            ),
                            menuItem(
                              _Action.delete,
                              Icons.delete_outline_rounded,
                              'Delete',
                              destructive: true,
                            ),
                          ],
                        ),
                        handle,
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final List<PickedPdf> files;
    try {
      files = await ref.read(pickPdfsProvider)();
    } catch (_) {
      if (context.mounted) {
        showMessage(context, 'Couldn’t open the file picker.');
      }
      return;
    }
    if (files.isEmpty || !context.mounted) return; // cancelled

    // Every handout name starts with its subject's name (D30).
    final subjectName =
        ref
            .read(subjectsProvider)
            .value
            ?.where((s) => s.id == subjectId)
            .firstOrNull
            ?.name ??
        '';
    final summary = await Navigator.push<ImportSummary>(
      context,
      MaterialPageRoute(
        builder: (_) => ImportReviewScreen(
          moduleId: moduleId,
          files: files,
          subjectName: subjectName,
        ),
      ),
    );
    if (summary != null && context.mounted) {
      showMessage(context, summary.message);
    }
  }

  /// Renames the student's own part only: the subject part ("Math – ") is
  /// shown in the field but locked (D30).
  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    Handout h,
    String name,
    String? subjectName,
  ) async {
    // No duplicate warning for handouts: SPEC §4 only asks for one among
    // sibling subjects/modules, and same-named handouts are common.
    final repo = ref.read(handoutRepoProvider);
    final ownName = await showNameDialog(
      context,
      title: 'Rename handout',
      confirmLabel: 'Save',
      initialName: h.ownName,
      prefix: subjectName == null ? null : '$subjectName$handoutNameSeparator',
    );
    if (ownName == null || ownName == h.ownName || !context.mounted) return;
    await tryAction(
      context,
      'Couldn’t rename “$name”.',
      () => repo.rename(h.id, ownName),
    );
  }

  Future<void> _move(
    BuildContext context,
    WidgetRef ref,
    Handout h,
    String name,
  ) async {
    final repo = ref.read(handoutRepoProvider);
    final targets = (await ref.read(moduleRepoProvider).getAllWithSubject())
        .where((t) => t.module.id != moduleId)
        .toList();
    if (!context.mounted) return;
    if (targets.isEmpty) {
      showMessage(context, 'Add another module first.');
      return;
    }

    final theme = Theme.of(context);
    final target = await showGlassDialog<({Module module, String subjectName})>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('Move “$name” to'),
        children: [
          // Modules grouped under their subject's name.
          for (final (i, t) in targets.indexed) ...[
            if (i == 0 || targets[i - 1].subjectName != t.subjectName)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
                child: Text(
                  t.subjectName,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            SimpleDialogOption(
              padding: const EdgeInsets.fromLTRB(40, 10, 24, 10),
              onPressed: () => Navigator.pop(context, t),
              child: Text(t.module.name),
            ),
          ],
        ],
      ),
    );
    if (target == null || !context.mounted) return;

    final ok = await tryAction(
      context,
      'Couldn’t move “$name”.',
      () => repo.moveToModule(h.id, target.module.id),
    );
    if (ok && context.mounted) {
      showMessage(
        context,
        // Old name: it has just become "<new subject> – …" (D30).
        'Moved “$name” to '
        '${target.subjectName} › ${target.module.name}.',
      );
    }
  }

  Future<void> _details(BuildContext context, WidgetRef ref, Handout h) async {
    final details = await ref.read(handoutRepoProvider).getDetails(h.id);
    if (!context.mounted || details == null) return;
    final d = details.handout;
    final fileMissing = ref
        .read(missingHandoutsProvider(moduleId))
        .value
        ?.contains(h.id);

    await showGlassDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(handoutName(details.subjectName, d.ownName)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DetailRow('Original file', d.originalFilename),
              _DetailRow(
                'Location',
                '${details.subjectName} › ${details.moduleName}',
              ),
              _DetailRow(
                'Pages',
                d.pageCount == null ? 'Not known yet' : '${d.pageCount}',
              ),
              _DetailRow('Size', formatSize(d.sizeBytes)),
              _DetailRow('Imported', formatDateTime(d.importedAt)),
              _DetailRow(
                'Last opened',
                d.lastOpenedAt == null
                    ? 'Never'
                    : formatDateTime(d.lastOpenedAt!),
              ),
              if (fileMissing == true) const _DetailRow('File', 'Missing'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

enum _Action { rename, move, details, delete }

class _FileMissingLabel extends StatelessWidget {
  const _FileMissingLabel();

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return Row(
      children: [
        Icon(Icons.error_outline_rounded, size: 16, color: error),
        const SizedBox(width: 4),
        Text('File missing · tap to fix', style: TextStyle(color: error)),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelMedium),
          Text(value, style: theme.textTheme.bodyLarge),
        ],
      ),
    );
  }
}
