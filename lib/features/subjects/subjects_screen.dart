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
import '../../widgets/reorderable_items.dart';
import '../modules/modules_screen.dart';
import 'subject_editor_screen.dart';
import 'subject_look.dart';
import '../search/search_screen.dart';
import '../settings/settings_screen.dart';

/// Home screen: the student's subjects.
class SubjectsScreen extends ConsumerWidget {
  const SubjectsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subjects = ref.watch(subjectsProvider);
    // Null while loading: rows then show no count rather than "Empty".
    final counts = ref.watch(subjectCountsProvider).value;
    return GlassPage(
      title: 'Subjects',
      eyebrow: 'SHELMS',
      actions: [
        IconButton(
          tooltip: 'Settings',
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const SettingsScreen()),
          ),
        ),
        IconButton(
          tooltip: 'Search handouts',
          icon: const Icon(Icons.search_rounded),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const SearchScreen()),
          ),
        ),
      ],
      floatingButton: GlassPillButton(
        icon: Icons.add_rounded,
        label: 'Subject',
        onPressed: () => _add(context, ref),
      ),
      body: (_, scroll, header, padding) => subjects.when(
        loading: () => const Center(child: CupertinoActivityIndicator()),
        error: (e, _) => LoadError(what: 'subjects', error: e),
        data: (list) => list.isEmpty
            ? EmptyList(
                scroll: scroll,
                padding: padding,
                header: header,
                child: EmptyState(
                  icon: Icons.school_rounded,
                  title: 'No subjects yet',
                  message: 'Subjects hold modules, and modules hold handouts.',
                  actionLabel: 'Add your first subject',
                  onAction: () => _add(context, ref),
                ),
              )
            : ReorderableItems<Subject>(
                items: list,
                idOf: (s) => s.id,
                header: header,
                scrollController: scroll,
                padding: padding,
                onReorder: ref.read(subjectRepoProvider).reorder,
                // `_`: actions use the screen's context, which outlives the row
                // (a deleted row's context is gone before its message shows).
                // Subjects are big cards with a large badge and say what
                // they hold, so they don't look like module rows (D29).
                tileBuilder: (_, subject, handle) => GlassTile(
                  radius: 24,
                  child: ListTile(
                    minVerticalPadding: 16,
                    leading: SubjectBadge(subject: subject, size: 46),
                    title: Text(
                      subject.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: switch (counts?[subject.id]) {
                      final c? => Text(subjectContents(c.modules, c.handouts)),
                      null => null,
                    },
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ModulesScreen(subjectId: subject.id),
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PopupMenuButton<_Action>(
                          tooltip: 'Subject options',
                          icon: moreIcon,
                          onSelected: (action) => switch (action) {
                            _Action.edit => showSubjectEditor(
                              context,
                              subject: subject,
                            ),
                            _Action.delete => _delete(context, ref, subject),
                          },
                          itemBuilder: (_) => [
                            menuItem(_Action.edit, Icons.edit_outlined, 'Edit'),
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

  /// New subject: the editor, with a colour that differs from the last
  /// few subjects so the list stays easy to tell apart.
  void _add(BuildContext context, WidgetRef ref) {
    final count = ref.read(subjectsProvider).value?.length ?? 0;
    showSubjectEditor(
      context,
      suggestedColor: AppColors.subjectColorKey(count + 1, null),
    );
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    Subject subject,
  ) async {
    final repo = ref.read(subjectRepoProvider);
    final storage = ref.read(storageServiceProvider);
    final counts = await repo.countContents(subject.id);
    if (!context.mounted) return;

    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete subject?',
      message:
          'Deletes “${subject.name}”, its '
          '${countOf(counts.modules, 'module')} and '
          '${countOf(counts.handouts, 'handout')}.'
          '${counts.handouts > 0 ? '\n\nYour original downloads are not affected.' : ''}',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !context.mounted) return;

    // DB first; files only after the delete committed (SPEC §6).
    final ok = await tryAction(
      context,
      'Couldn’t delete “${subject.name}”.',
      () async {
        await storage.deleteHandoutFiles(await repo.delete(subject.id));
        // Its photo too (D27), also only after the delete committed.
        await storage.deleteSubjectImages([subject.imageFilename]);
      },
    );
    if (ok && context.mounted) {
      showMessage(context, 'Deleted “${subject.name}”.');
    }
  }
}

enum _Action { edit, delete }
