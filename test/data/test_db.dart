import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:shelms/data/database.dart';
import 'package:shelms/data/repositories/handout_repo.dart';

/// A fresh in-memory database per test: nothing touches the disk and tests
/// can't affect each other.
AppDatabase openTestDb() {
  // Tests open several databases one after another; this silences drift's
  // "multiple databases" debug warning, which is about app code, not tests.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return AppDatabase(NativeDatabase.memory());
}

/// Inserts a handout with filler values; only the parts a test cares about
/// need to be given.
Future<int> addHandout(
  HandoutRepo repo,
  int moduleId,
  String name, {
  String? stored,
}) {
  return repo.insert(
    moduleId: moduleId,
    ownName: name,
    originalFilename: '02 Handout 01.pdf',
    storedFilename:
        stored ?? '$name-${DateTime.now().microsecondsSinceEpoch}.pdf',
    sha256: 'hash-$name',
    sizeBytes: 1000,
  );
}
