import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../data/providers.dart';
import '../../data/repositories/name_rules.dart';
import '../../services/subject_image.dart';
import '../../theme.dart';
import '../../widgets/feedback.dart';
import '../../widgets/glass.dart';
import '../../widgets/name_dialog.dart';
import 'subject_look.dart';

/// Opens the subject editor: a new subject when [subject] is null, else
/// that subject's name and display image (D27). Saves by itself.
Future<void> showSubjectEditor(
  BuildContext context, {
  Subject? subject,
  String? suggestedColor,
}) => Navigator.push(
  context,
  MaterialPageRoute(
    // Slides up from the bottom, like an iOS modal sheet.
    fullscreenDialog: true,
    builder: (_) =>
        SubjectEditorScreen(subject: subject, suggestedColor: suggestedColor),
  ),
);

class SubjectEditorScreen extends ConsumerStatefulWidget {
  const SubjectEditorScreen({super.key, this.subject, this.suggestedColor});

  /// Null: creating a new subject.
  final Subject? subject;

  /// Colour preselected for a new subject (varies so subjects differ).
  final String? suggestedColor;

  @override
  ConsumerState<SubjectEditorScreen> createState() =>
      _SubjectEditorScreenState();
}

class _SubjectEditorScreenState extends ConsumerState<SubjectEditorScreen> {
  // Read once: dispose() may need them after the widget is unmounted.
  late final _repo = ref.read(subjectRepoProvider);
  late final _images = ref.read(subjectImageServiceProvider);

  late final _name = TextEditingController(text: widget.subject?.name ?? '');
  late String _icon = widget.subject?.icon ?? 'book';
  late String _color = widget.subject == null
      ? (widget.suggestedColor ?? 'blue')
      : AppColors.subjectColorKey(widget.subject!.id, widget.subject!.color);
  late String? _photo = widget.subject?.imageFilename;

  /// A photo picked in this editor and not saved yet. If the editor closes
  /// without saving, this file is deleted so nothing is left behind.
  String? _unsavedPhoto;
  bool _saved = false;
  bool _saving = false;

  String? _error; // blocks saving
  bool _edited = false;
  bool _duplicate = false; // only warns
  int _checkId = 0;

  bool get _isNew => widget.subject == null;

  @override
  void dispose() {
    _name.dispose();
    // A picked photo that was never saved is not needed. While a save is
    // still running it may be about to be stored, so it's left alone then
    // (_save cleans up itself if that save fails).
    if (!_saved && !_saving && _unsavedPhoto != null) {
      _images.delete([_unsavedPhoto]);
    }
    super.dispose();
  }

  String? _validate(String text) {
    try {
      validateName(text);
      return null;
    } on InvalidNameException catch (e) {
      return e.message;
    }
  }

  Future<void> _onNameChanged(String text) async {
    setState(() {
      _edited = true;
      _error = _validate(text);
      _duplicate = false;
    });
    if (_error != null) return;
    if (!_isNew && text.trim() == widget.subject!.name) return;
    final id = ++_checkId;
    final dup = await _repo.nameExists(text, excludeId: widget.subject?.id);
    if (mounted && id == _checkId) setState(() => _duplicate = dup);
  }

  Future<void> _choosePhoto() async {
    final String? path;
    try {
      path = await ref.read(pickImageProvider)();
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Couldn’t get a photo from the picker.');
      }
      return;
    }
    if (path == null || !mounted) return; // cancelled

    String? stored;
    try {
      stored = await runWithProgress(
        context,
        'Adding photo…',
        () => _images.importPhoto(path!),
      );
    } on NotAnImage {
      if (mounted) {
        showMessage(context, 'That file isn’t a picture SHELMS can use.');
      }
    } catch (_) {
      if (mounted) showMessage(context, 'Couldn’t add the photo.');
    }
    if (stored == null) return;
    if (!mounted) {
      _images.delete([stored]);
      return;
    }
    // A photo picked earlier in this editor is replaced: drop its file now.
    if (_unsavedPhoto != null) _images.delete([_unsavedPhoto]);
    setState(() {
      _unsavedPhoto = stored;
      _photo = stored;
    });
  }

  void _removePhoto() => setState(() => _photo = null);

  Future<void> _save() async {
    final name = _name.text;
    final error = _validate(name);
    if (error != null) {
      setState(() {
        _edited = true;
        _error = error;
      });
      return;
    }
    setState(() => _saving = true);
    try {
      if (_isNew) {
        await _repo.create(
          name,
          icon: _icon,
          color: _color,
          imageFilename: _photo,
        );
      } else {
        final previous = await _repo.updateLook(
          widget.subject!.id,
          name: name,
          icon: _icon,
          color: _color,
          imageFilename: _photo,
        );
        // Old photo replaced or removed: delete its file, now that the
        // change is saved (files only after the DB commit, SPEC §6).
        if (previous != null && previous != _photo) {
          await _images.delete([previous]);
        }
      }
      _saved = true;
      // A new photo that was then removed again is no longer needed.
      if (_unsavedPhoto != null && _unsavedPhoto != _photo) {
        await _images.delete([_unsavedPhoto]);
      }
      // Close the editor — only if it is still the screen on top. A plain
      // Navigator.pop would close whatever screen is on top instead.
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
        Navigator.pop(context);
      }
    } catch (_) {
      if (!mounted) {
        // Editor already gone: its unsaved photo is no longer needed.
        if (_unsavedPhoto != null) await _images.delete([_unsavedPhoto]);
        return;
      }
      setState(() => _saving = false);
      showMessage(context, 'Couldn’t save “${name.trim()}”.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final accent = AppColors.pick(AppColors.subjectColors[_color]!, brightness);
    final canSave = _validate(_name.text) == null && !_saving;
    final trimmed = _name.text.trim();

    // No leaving halfway through a save (its new photo must stay).
    return PopScope(
      canPop: !_saving,
      child: GlassPage(
        title: _isNew ? 'New subject' : 'Edit subject',
        leadingWidth: barTextButtonWidth(context, 'Cancel'),
        // maybePop respects the PopScope above, and the button is off while
        // saving, so Cancel can't close the editor in the middle of a save.
        leading: TextButton(
          onPressed: _saving ? null : () => Navigator.maybePop(context),
          child: const Text('Cancel', maxLines: 1, softWrap: false),
        ),
        actions: [
          TextButton(
            onPressed: canSave ? _save : null,
            child: Text(
              _isNew ? 'Add' : 'Save',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
        body: (_, scroll, header, padding) => FormScrollView(
          controller: scroll,
          padding: padding,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            header,
            // Live preview of how the subject will look in the list.
            GlassPanel(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  SubjectLookBadge(
                    icon: _icon,
                    color: accent,
                    imageFilename: _photo,
                    size: 64,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      trimmed.isEmpty ? 'Subject name' : trimmed,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: trimmed.isEmpty
                            ? theme.colorScheme.onSurfaceVariant
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const _SectionLabel('Name'),
            TextField(
              controller: _name,
              autofocus: _isNew,
              maxLength: maxNameLength,
              buildCounter: nameCounter,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                hintText: 'e.g. Databases',
                // Don't scold an empty field before the student typed.
                errorText: _edited ? _error : null,
                helperText: _duplicate
                    ? 'You already have a subject named “$trimmed”. '
                          'You can still use it.'
                    : null,
                helperMaxLines: 3,
              ),
              onChanged: _onNameChanged,
              onSubmitted: (_) => canSave ? _save() : null,
            ),
            const _SectionLabel('Color'),
            GlassPanel(
              padding: const EdgeInsets.all(14),
              child: ColorDotRows(
                perRow: 6,
                dots: [
                  for (final key in AppColors.subjectColors.keys)
                    ColorDot(
                      label: AppColors.label(key),
                      color: AppColors.pick(
                        AppColors.subjectColors[key]!,
                        brightness,
                      ),
                      selected: key == _color,
                      onTap: () => setState(() => _color = key),
                    ),
                ],
              ),
            ),
            const _SectionLabel('Icon'),
            GlassPanel(
              padding: const EdgeInsets.all(10),
              child: Opacity(
                // The photo is shown instead of the icon while one is set.
                opacity: _photo == null ? 1 : 0.45,
                child: GridView.count(
                  crossAxisCount: 6,
                  // Without this the grid adds the screen's top inset (the
                  // glass bar's height) as an empty gap above the icons.
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                  children: [
                    for (final entry in subjectIcons.entries)
                      _IconChoice(
                        label: AppColors.label(entry.key),
                        icon: entry.value,
                        color: accent,
                        selected: entry.key == _icon,
                        onTap: () => setState(() => _icon = entry.key),
                      ),
                  ],
                ),
              ),
            ),
            const _SectionLabel('Photo'),
            GlassPanel(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _photo == null
                        ? 'Use a picture from your phone instead of the icon. '
                              'SHELMS keeps a small copy; your photo isn’t changed.'
                        : 'The photo is shown instead of the icon.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Stacked, not side by side: at large text sizes two buttons in a
                  // row squeezed "Change photo" onto two lines.
                  FilledButton.tonalIcon(
                    onPressed: _saving ? null : _choosePhoto,
                    icon: const Icon(Icons.photo_library_rounded),
                    label: Text(
                      _photo == null ? 'Choose photo' : 'Change photo',
                    ),
                  ),
                  if (_photo != null)
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.error,
                      ),
                      onPressed: _saving ? null : _removePhoto,
                      child: const Text('Remove photo'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small grey caps above a group, like iOS Settings.
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 22, 6, 8),
      child: Text(
        text.toUpperCase(),
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class _IconChoice extends StatelessWidget {
  const _IconChoice({
    required this.label,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: selected
                  ? color
                  : scheme.onSurface.withValues(alpha: 0.05),
            ),
            child: Icon(
              icon,
              size: 22,
              color: selected ? Colors.white : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
