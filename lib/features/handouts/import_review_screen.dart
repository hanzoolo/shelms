import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/repositories/name_rules.dart';
import '../../services/import_service.dart';
import '../../theme.dart';
import '../../widgets/format.dart';
import '../../widgets/glass.dart';
import '../../widgets/name_dialog.dart';

/// Import review (SPEC §7 screen 4): checks the picked files, lets the
/// student name each one, then imports. Pops with an [ImportSummary], or
/// null if the student backed out before importing.
class ImportReviewScreen extends ConsumerStatefulWidget {
  const ImportReviewScreen({
    super.key,
    required this.moduleId,
    required this.files,
    required this.subjectName,
  });

  final int moduleId;
  final List<PickedPdf> files;

  /// The module's subject. Every name starts with it, locked, e.g.
  /// "Math – " (D30); the student only types the part after it.
  final String subjectName;

  @override
  ConsumerState<ImportReviewScreen> createState() => _ImportReviewScreenState();
}

enum _Phase { checking, review, importing }

class _ImportReviewScreenState extends ConsumerState<ImportReviewScreen> {
  late final ImportService _service = ref.read(importServiceProvider);

  _Phase _phase = _Phase.checking;
  int _done = 0;
  int _total = 0;
  List<ImportCandidate> _candidates = [];
  final _nameFields = <ImportCandidate, TextEditingController>{};
  final _focusNodes = <ImportCandidate, FocusNode>{};

  /// Duplicates the student chose to import anyway. Default is Skip (SPEC §5).
  final _importAnyway = <ImportCandidate>{};
  bool _committed = false;

  @override
  void initState() {
    super.initState();
    _total = widget.files.length;
    _check();
  }

  Future<void> _check() async {
    final candidates = await _service.checkAll(
      widget.files,
      onProgress: (done, total) {
        if (mounted) setState(() => _done = done);
      },
    );
    if (!mounted) return;
    setState(() {
      _candidates = candidates;
      for (final c in candidates.where((c) => c.problem == null)) {
        // Empty: left as is, the handout is just called "Math" (D30).
        _nameFields[c] = TextEditingController();
        _focusNodes[c] = FocusNode();
      }
      _phase = _Phase.review;
    });
  }

  @override
  void dispose() {
    for (final field in _nameFields.values) {
      field.dispose();
    }
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    // Backed out without importing: still clear the picker's temp copies
    // (commit does this itself otherwise).
    if (!_committed) _service.discardPickedFiles();
    super.dispose();
  }

  bool _willImport(ImportCandidate c) =>
      c.problem == null && (!c.isDuplicate || _importAnyway.contains(c));

  /// The next name field the student can type in after [c], if any.
  /// Lets the keyboard's ✓ go from one name to the next when naming a batch.
  ImportCandidate? _nextEditable(ImportCandidate c) => _candidates
      .skip(_candidates.indexOf(c) + 1)
      .where((n) => _nameFields.containsKey(n) && _willImport(n))
      .firstOrNull;

  String? _nameError(ImportCandidate c) {
    try {
      validateOwnName(_nameFields[c]!.text);
      return null;
    } on InvalidNameException catch (e) {
      return e.message;
    }
  }

  Future<void> _import() async {
    setState(() {
      _phase = _Phase.importing;
      _done = 0;
      _total = _candidates.where(_willImport).length;
    });
    _committed = true;
    final summary = await _service.commit(
      widget.moduleId,
      [
        for (final c in _candidates)
          ImportChoice(
            c,
            ownName: _nameFields[c]?.text.trim() ?? '',
            import: _willImport(c),
          ),
      ],
      onProgress: (done, total) {
        if (mounted) setState(() => _done = done);
      },
    );
    if (mounted) Navigator.pop(context, summary);
  }

  @override
  Widget build(BuildContext context) {
    final toImport = _candidates.where(_willImport).toList();
    final namesOk = toImport.every((c) => _nameError(c) == null);

    return PopScope(
      // Don't allow backing out halfway through copying files.
      canPop: _phase != _Phase.importing,
      child: GlassPage(
        title: 'Import handouts',
        eyebrow: _phase == _Phase.review ? 'Name each handout' : null,
        body: (_, scroll, header, padding) => switch (_phase) {
          _Phase.checking => _Progress('Checking $_done of $_total…'),
          _Phase.importing => _Progress('Importing $_done of $_total…'),
          _Phase.review => ListView(
            controller: scroll,
            padding: padding,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              header,
              for (final c in _candidates)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: c.problem == null
                      ? _ReviewCard(
                          candidate: c,
                          prefix: widget.subjectName.isEmpty
                              ? null
                              : '${widget.subjectName}$handoutNameSeparator',
                          nameField: _nameFields[c]!,
                          focusNode: _focusNodes[c]!,
                          hasNext: _nextEditable(c) != null,
                          onSubmitted: () =>
                              _focusNodes[_nextEditable(c)]?.requestFocus(),
                          nameError: _nameError(c),
                          // A single file: put the cursor in its name right away.
                          autofocus: _candidates.length == 1,
                          importAnyway: _importAnyway.contains(c),
                          onNameChanged: () => setState(() {}),
                          onImportAnywayChanged: (v) => setState(
                            () => v
                                ? _importAnyway.add(c)
                                : _importAnyway.remove(c),
                          ),
                        )
                      : _RejectedCard(candidate: c),
                ),
            ],
          ),
        },
        bottomBar: _phase != _Phase.review
            ? null
            : GlassBar(
                top: true,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: FilledButton(
                      onPressed: toImport.isNotEmpty && namesOk
                          ? _import
                          : null,
                      child: Text(
                        toImport.isEmpty
                            ? 'Nothing to import'
                            : 'Import ${toImport.length}',
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CupertinoActivityIndicator(radius: 14),
        const SizedBox(height: 16),
        Text(
          label,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}

/// One importable file: the name field is the main thing (renaming is the
/// point of the app), with the original filename and details under it.
class _ReviewCard extends StatelessWidget {
  const _ReviewCard({
    required this.candidate,
    required this.prefix,
    required this.nameField,
    required this.focusNode,
    required this.hasNext,
    required this.onSubmitted,
    required this.nameError,
    required this.autofocus,
    required this.importAnyway,
    required this.onNameChanged,
    required this.onImportAnywayChanged,
  });

  final ImportCandidate candidate;

  /// The locked start of the name, e.g. "Math – " (D30).
  final String? prefix;
  final TextEditingController nameField;
  final FocusNode focusNode;

  /// Another name field follows: the keyboard shows "next" instead of "done".
  final bool hasNext;
  final VoidCallback onSubmitted;
  final String? nameError;
  final bool autofocus;
  final bool importAnyway;
  final VoidCallback onNameChanged;
  final ValueChanged<bool> onImportAnywayChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = candidate;
    final skipped = c.isDuplicate && !importAnyway;
    final existing = c.alreadyImportedAs;

    return GlassPanel(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: nameField,
              focusNode: focusNode,
              textInputAction: hasNext
                  ? TextInputAction.next
                  : TextInputAction.done,
              onSubmitted: (_) => onSubmitted(),
              autofocus: autofocus,
              enabled: !skipped,
              maxLength: maxNameLength,
              buildCounter: nameCounter,
              textCapitalization: TextCapitalization.sentences,
              // Dimmed while skipped, so it's clear it won't be imported.
              style: theme.textTheme.titleMedium?.copyWith(
                color: skipped ? theme.colorScheme.onSurfaceVariant : null,
              ),
              decoration: InputDecoration(
                labelText: 'Name',
                // Shown in the field but not part of its text, so it can't
                // be deleted. The label stays up so the prefix is always
                // visible, even while the part after it is empty.
                prefixText: prefix,
                floatingLabelBehavior: FloatingLabelBehavior.always,
                hintText: 'Add a topic (optional)',
                errorText: skipped ? null : nameError,
                suffixIcon: skipped
                    ? null
                    : IconButton(
                        // Clears only the student's part, not the subject.
                        tooltip: 'Clear name',
                        icon: const Icon(Icons.cancel_rounded, size: 20),
                        onPressed: () {
                          nameField.clear();
                          onNameChanged();
                          // Open the keyboard so the student can type the new name.
                          focusNode.requestFocus();
                        },
                      ),
              ),
              onChanged: (_) => onNameChanged(),
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Icon(
                  Icons.description_outlined,
                  size: 15,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${c.file.name} · ${formatPages(c.pageCount!)} · '
                    '${formatSize(c.sizeBytes!)}',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            if (c.isDuplicate) ...[
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_rounded,
                    size: 20,
                    color: AppColors.pick(AppColors.orange, theme.brightness),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      existing != null
                          ? 'Already in SHELMS as “${existing.displayName}” '
                                '(${existing.subjectName} › ${existing.moduleName}).'
                          : 'Same file as “${c.sameAsEarlierInBatch}” above.',
                    ),
                  ),
                ],
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Import anyway'),
                subtitle: Text(
                  skipped ? 'Will be skipped' : 'Will be imported again',
                ),
                // iOS-style switch; tapping the whole row toggles it too.
                trailing: CupertinoSwitch(
                  value: importAnyway,
                  activeTrackColor: AppColors.pick(
                    AppColors.green,
                    theme.brightness,
                  ),
                  onChanged: onImportAnywayChanged,
                ),
                onTap: () => onImportAnywayChanged(!importAnyway),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RejectedCard extends StatelessWidget {
  const _RejectedCard({required this.candidate});
  final ImportCandidate candidate;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return GlassTile(
      child: ListTile(
        leading: Icon(Icons.error_outline_rounded, color: error),
        title: Text(candidate.file.name),
        subtitle: Text(
          'This file ${candidate.problem!.sentence}. It won’t be imported.',
        ),
      ),
    );
  }
}
