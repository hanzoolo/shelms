import 'package:flutter/material.dart';

import '../data/repositories/name_rules.dart';
import 'glass.dart';

/// Dialog with one name field, used for add and rename.
/// Returns the trimmed name, or null if cancelled.
///
/// [isDuplicate] powers the soft warning (SPEC §4): duplicate names are
/// allowed, the student is only told about them.
///
/// [prefix] is for handouts (D30): a fixed start such as "Math – " that is
/// shown in the field but can't be edited. The dialog then edits and returns
/// only the part after it, which may be empty.
Future<String?> showNameDialog(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  String initialName = '',
  String? prefix,
  Future<bool> Function(String name)? isDuplicate,
  String Function(String name)? duplicateWarning,
}) {
  return showGlassDialog<String>(
    context: context,
    builder: (_) => _NameDialog(
      title: title,
      confirmLabel: confirmLabel,
      initialName: initialName,
      prefix: prefix,
      isDuplicate: isDuplicate,
      duplicateWarning: duplicateWarning,
    ),
  );
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.confirmLabel,
    required this.initialName,
    this.prefix,
    this.isDuplicate,
    this.duplicateWarning,
  });

  final String title;
  final String confirmLabel;
  final String initialName;
  final String? prefix;
  final Future<bool> Function(String name)? isDuplicate;
  final String Function(String name)? duplicateWarning;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.initialName)
    // Select the old name so typing replaces it.
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initialName.length,
    );

  String? _error; // blocks saving
  bool _duplicate = false; // only warns
  bool _edited = false;
  int _checkId = 0; // ignores answers to outdated duplicate checks

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String? _validate(String text) {
    try {
      // With a prefix the student's part may be empty (D30).
      widget.prefix == null ? validateName(text) : validateOwnName(text);
      return null;
    } on InvalidNameException catch (e) {
      return e.message;
    }
  }

  Future<void> _onChanged(String text) async {
    setState(() {
      _edited = true;
      _error = _validate(text);
      _duplicate = false;
    });
    final check = widget.isDuplicate;
    if (check == null || _error != null) return;
    // Unchanged name on rename isn't a duplicate of itself.
    if (text.trim() == widget.initialName.trim()) return;

    final id = ++_checkId;
    final duplicate = await check(text);
    if (mounted && id == _checkId) setState(() => _duplicate = duplicate);
  }

  void _submit() {
    final error = _validate(_controller.text);
    if (error != null) {
      setState(() {
        _edited = true;
        _error = error;
      });
      return;
    }
    Navigator.pop(context, _controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final canSave = _validate(_controller.text) == null;
    final warning = _duplicate && widget.duplicateWarning != null
        ? widget.duplicateWarning!(_controller.text.trim())
        : null;

    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: maxNameLength,
        buildCounter: nameCounter,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: 'Name',
          prefixText: widget.prefix,
          // Keep the label above the field so the prefix is always visible,
          // even while the part after it is empty.
          floatingLabelBehavior: widget.prefix == null
              ? null
              : FloatingLabelBehavior.always,
          // Don't scold an empty field before the student typed anything.
          errorText: _edited ? _error : null,
          helperText: warning,
          helperMaxLines: 3,
        ),
        onChanged: _onChanged,
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: canSave ? _submit : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

/// Character counter for name fields, shown only near the 100-character
/// limit; a "12/100" under every field was just clutter.
Widget? nameCounter(
  BuildContext context, {
  required int currentLength,
  required int? maxLength,
  required bool isFocused,
}) {
  if (maxLength == null || currentLength < maxLength - 20) return null;
  return Text(
    '$currentLength/$maxLength',
    style: Theme.of(context).inputDecorationTheme.counterStyle,
  );
}
