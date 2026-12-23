import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../data/providers.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/empty_state.dart';
import '../../theme.dart';
import '../../widgets/feedback.dart';
import '../../widgets/glass.dart';
import '../../widgets/name_dialog.dart';
import '../../widgets/reorderable_items.dart';
import '../handouts/handouts_screen.dart';
import '../subjects/subject_look.dart';

/// The modules of one subject.
class ModulesScreen extends ConsumerWidget {
  const ModulesScreen({super.key, required this.subjectId});
  final int subjectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final modules = ref.watch(modulesProvider(subjectId));
    final counts = ref.watch(moduleHandoutCountsProvider(subjectId)).value;
    // The subject list is already loaded on the home screen; reading the
    // name from it also keeps the title correct after a rename.
    final subject = ref
        .watch(subjectsProvider)
        .value
        ?.where((s) => s.id == subjectId)
        .firstOrNull;
    final accent = AppColors.subject(
      subjectId,
      Theme.of(context).brightness,
      subject?.color,
    );

    return GlassPage(
      // Level cues (D29): "‹ Subjects" says where you came from, and the
      // background takes the subject's colour while you're inside it.
      backLabel: 'Subjects',
      tint: accent,
      title: subject?.name ?? '',
      eyebrow: 'Modules',
      eyebrowColor: accent,
      // The subject's display image beside its name (D27).
      titleLeading: subject == null
          ? null
          : SubjectBadge(subject: subject, size: 46),
      floatingButton: GlassPillButton(
        icon: Icons.add_rounded,
        label: 'Module',
        onPressed: () => _add(context, ref),
      ),
      body: (_, scroll, header, padding) => modules.when(
        loading: () => const Center(child: CupertinoActivityIndicator()),
        error: (e, _) => LoadError(what: 'modules', error: e),
        data: (list) => list.isEmpty
            ? EmptyList(
                scroll: scroll,
                padding: padding,
                header: header,
                child: EmptyState(
                  icon: Icons.folder_rounded,
                  title: 'No modules yet',
                  message: 'Add a module, then import its handouts into it.',
                  actionLabel: 'Add a module',
                  onAction: () => _add(context, ref),
                ),
              )
            : ReorderableItems<Module>(
                items: list,
                idOf: (m) => m.id,
                header: header,
                scrollController: scroll,
                padding: padding,
                onReorder: (ids) =>
                    ref.read(moduleRepoProvider).reorder(subjectId, ids),
                // `_`: actions use the screen's context, which outlives the row
                // (a deleted row's context is gone before its message shows).
                // Modules are slimmer rows with a round badge, unlike the
                // big subject cards (D29).
                tileBuilder: (_, module, handle) => GlassTile(
                  radius: 16,
                  child: ListTile(
                    leading: IconBadge(
                      icon: Icons.folder_rounded,
                      color: accent,
                      circle: true,
                    ),
                    title: Text(module.name),
                    subtitle: switch (counts?[module.id]) {
                      final n? => Text(moduleContents(n)),
                      null => null,
                    },
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => HandoutsScreen(
                          subjectId: subjectId,
                          moduleId: module.id,
                        ),
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PopupMenuButton<_Action>(
                          tooltip: 'Module options',
                          icon: moreIcon,
                          onSelected: (action) => switch (action) {
                            _Action.rename => _rename(context, ref, module),
                            _Action.move => _move(context, ref, module),
                            _Action.delete => _delete(context, ref, module),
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
                              'Move to subject…',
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

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(moduleRepoProvider);
    final name = await showNameDialog(
      context,
      title: 'New module',
      confirmLabel: 'Add',
      isDuplicate: (n) => repo.nameExistsInSubject(subjectId, n),
      duplicateWarning: _duplicateWarning,
    );
    if (name == null || !context.mounted) return;
    await tryAction(
      context,
      'Couldn’t add “$name”.',
      () => repo.create(subjectId, name),
    );
  }

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    Module module,
  ) async {
    final repo = ref.read(moduleRepoProvider);
    final name = await showNameDialog(
      context,
      title: 'Rename module',
      confirmLabel: 'Save',
      initialName: module.name,
      isDuplicate: (n) =>
          repo.nameExistsInSubject(subjectId, n, excludeId: module.id),
      duplicateWarning: _duplicateWarning,
    );
    if (name == null || name == module.name || !context.mounted) return;
    await tryAction(
      context,
      'Couldn’t rename “${module.name}”.',
      () => repo.rename(module.id, name),
    );
  }

  Future<void> _move(BuildContext context, WidgetRef ref, Module module) async {
    final repo = ref.read(moduleRepoProvider);
    final others = (await ref.read(subjectRepoProvider).getAll())
        .where((s) => s.id != subjectId)
        .toList();
    if (!context.mounted) return;
    if (others.isEmpty) {
      showMessage(context, 'Add another subject first.');
      return;
    }

    final target = await showGlassDialog<Subject>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('Move “${module.name}” to'),
        children: [
          for (final s in others)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, s),
              child: Text(s.name),
            ),
        ],
      ),
    );
    if (target == null || !context.mounted) return;

    // Handouts follow the module automatically (they belong to the module).
    final ok = await tryAction(
      context,
      'Couldn’t move “${module.name}”.',
      () => repo.moveToSubject(module.id, target.id),
    );
    if (ok && context.mounted) {
      showMessage(context, 'Moved “${module.name}” to “${target.name}”.');
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    Module module,
  ) async {
    final repo = ref.read(moduleRepoProvider);
    final storage = ref.read(storageServiceProvider);
    final handouts = await repo.countHandouts(module.id);
    if (!context.mounted) return;

    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete module?',
      message:
          'Deletes “${module.name}” and its '
          '${countOf(handouts, 'handout')}.'
          '${handouts > 0 ? '\n\nYour original downloads are not affected.' : ''}',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !context.mounted) return;

    // DB first; files only after the delete committed (SPEC §6).
    final ok = await tryAction(
      context,
      'Couldn’t delete “${module.name}”.',
      () async => storage.deleteHandoutFiles(await repo.delete(module.id)),
    );
    if (ok && context.mounted) {
      showMessage(context, 'Deleted “${module.name}”.');
    }
  }
}

enum _Action { rename, move, delete }

String _duplicateWarning(String name) =>
    'This subject already has a module named “$name”. You can still use it.';
