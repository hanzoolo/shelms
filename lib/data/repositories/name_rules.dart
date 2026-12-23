/// Name rules from docs/SPEC.md §4: trimmed, 1–100 characters.
/// Used for subject, module, and handout display names.
const int maxNameLength = 100;

class InvalidNameException implements Exception {
  InvalidNameException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Returns the trimmed name, or throws [InvalidNameException].
String validateName(String raw) {
  final name = raw.trim();
  if (name.isEmpty) {
    throw InvalidNameException('Name can’t be empty.');
  }
  // `.characters` would be more exact for emoji, but needs the `characters`
  // package; runes (Unicode code points) are close enough for a length cap.
  if (name.runes.length > maxNameLength) {
    throw InvalidNameException(
      'Name can’t be longer than $maxNameLength characters.',
    );
  }
  return name;
}

/// Between a handout's subject and the student's own part (D30).
const String handoutNameSeparator = ' – ';

/// A handout's full name (D30): its subject's name, then the student's own
/// part, e.g. "Math – Limits". With no own part it is just "Math".
///
/// Only the own part is stored; the subject part is added here every time a
/// handout is shown. So after a move, a module move or a subject rename the
/// name follows the new subject on its own and can never be out of date.
String handoutName(String subjectName, String ownName) =>
    ownName.isEmpty ? subjectName : '$subjectName$handoutNameSeparator$ownName';

/// Returns the trimmed own part of a handout name, or throws
/// [InvalidNameException]. Unlike [validateName] it may be empty: the
/// handout is then called just by its subject's name (D30).
String validateOwnName(String raw) {
  final name = raw.trim();
  if (name.runes.length > maxNameLength) {
    throw InvalidNameException(
      'Name can’t be longer than $maxNameLength characters.',
    );
  }
  return name;
}

/// Removes a leading copy of [subjectName] from an old full handout name,
/// for the v3 upgrade (D30): "Math" → "", "Math Limits" → "Limits",
/// "math_x" → "x". The subject only counts as a whole word: in Math,
/// "Mathematics 1" is kept as it is.
String stripSubjectPrefix(String name, String subjectName) {
  final trimmed = name.trim();
  final subject = subjectName.trim();
  if (subject.isEmpty ||
      trimmed.length < subject.length ||
      trimmed.substring(0, subject.length).toLowerCase() !=
          subject.toLowerCase()) {
    return trimmed;
  }
  final rest = trimmed.substring(subject.length);
  if (rest.isNotEmpty && !RegExp(r'^[\s_\-–—:]').hasMatch(rest)) {
    return trimmed; // e.g. "Mathematics" in subject "Math"
  }
  return rest.replaceFirst(RegExp(r'^[\s_\-–—:]+'), '').trim();
}
