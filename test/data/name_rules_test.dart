import 'package:flutter_test/flutter_test.dart';
import 'package:shelms/data/repositories/name_rules.dart';

void main() {
  test('handoutName: subject, dash, own part; just the subject if empty', () {
    expect(handoutName('Math', 'Limits'), 'Math – Limits');
    expect(handoutName('Math', ''), 'Math');
  });

  test('validateOwnName: trims, allows empty, caps at 100', () {
    expect(validateOwnName('  Limits '), 'Limits');
    expect(validateOwnName('   '), '');
    expect(validateOwnName('x' * maxNameLength), 'x' * maxNameLength);
    expect(
      () => validateOwnName('x' * (maxNameLength + 1)),
      throwsA(isA<InvalidNameException>()),
    );
  });

  test('stripSubjectPrefix: removes the subject only as a whole word', () {
    expect(stripSubjectPrefix('Math', 'Math'), '');
    expect(stripSubjectPrefix('Math Limits', 'Math'), 'Limits');
    expect(stripSubjectPrefix('math_limits', 'Math'), 'limits');
    expect(stripSubjectPrefix('MATH – Limits', 'Math'), 'Limits');
    expect(stripSubjectPrefix('Math-1', 'Math'), '1');
    // Not the subject as a word, or not at the start: kept word for word.
    expect(stripSubjectPrefix('Mathematics 1', 'Math'), 'Mathematics 1');
    expect(stripSubjectPrefix('02 Handout 01', 'Math'), '02 Handout 01');
    expect(stripSubjectPrefix('Limits (Math)', 'Math'), 'Limits (Math)');
    expect(stripSubjectPrefix('Ma', 'Math'), 'Ma');
  });
}
