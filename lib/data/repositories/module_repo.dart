import 'package:drift/drift.dart';

import '../database.dart';
import 'name_rules.dart';
import 'sort_order.dart';

class ModuleRepo {
  ModuleRepo(this._db);
  final AppDatabase _db;

  /// Modules of one subject, in the student's order.
  Stream<List<Module>> watchForSubject(int subjectId) {
    return (_db.select(_db.modules)
          ..where((m) => m.subjectId.equals(subjectId))
          ..orderBy([(m) => OrderingTerm(expression: m.sortOrder)]))
        .watch();
  }

  /// Every module with its subject's name, in the order the student sees
  /// them (subjects in order, then modules in order). Used to pick where a
  /// handout moves to.
  Future<List<({Module module, String subjectName})>> getAllWithSubject() {
    final query =
        _db.select(_db.modules).join([
          innerJoin(
            _db.subjects,
            _db.subjects.id.equalsExp(_db.modules.subjectId),
          ),
        ])..orderBy([
          OrderingTerm(expression: _db.subjects.sortOrder),
          OrderingTerm(expression: _db.modules.sortOrder),
        ]);
    return query
        .map(
          (row) => (
            module: row.readTable(_db.modules),
            subjectName: row.readTable(_db.subjects).name,
          ),
        )
        .get();
  }

  /// How many handouts each module of [subjectId] holds, by module id, for
  /// the "3 handouts" line under each module (D29). Updates on every change.
  Stream<Map<int, int>> watchHandoutCounts(int subjectId) {
    final count = _db.handouts.id.count();
    final query =
        _db.selectOnly(_db.modules).join([
            leftOuterJoin(
              _db.handouts,
              _db.handouts.moduleId.equalsExp(_db.modules.id),
            ),
          ])
          ..addColumns([_db.modules.id, count])
          ..where(_db.modules.subjectId.equals(subjectId))
          ..groupBy([_db.modules.id]);
    return query.watch().map(
      (rows) => {for (final r in rows) r.read(_db.modules.id)!: r.read(count)!},
    );
  }

  /// Creates a module at the bottom of the subject. Returns its id.
  Future<int> create(int subjectId, String name) async {
    final validName = validateName(name);
    return _db.transaction(() async {
      return _db
          .into(_db.modules)
          .insert(
            ModulesCompanion.insert(
              subjectId: subjectId,
              name: validName,
              sortOrder: await _nextOrderIn(subjectId),
              createdAt: DateTime.now(),
            ),
          );
    });
  }

  Future<void> rename(int id, String name) async {
    final validName = validateName(name);
    final updated =
        await (_db.update(_db.modules)..where((m) => m.id.equals(id))).write(
          ModulesCompanion(name: Value(validName)),
        );
    if (updated == 0) throw StateError('Module $id not found');
  }

  /// For the soft duplicate-name warning among sibling modules.
  Future<bool> nameExistsInSubject(
    int subjectId,
    String name, {
    int? excludeId,
  }) async {
    final validName = validateName(name);
    final query = _db.select(_db.modules)
      ..where((m) => m.subjectId.equals(subjectId) & m.name.equals(validName));
    if (excludeId != null) query.where((m) => m.id.equals(excludeId).not());
    return (await query.get()).isNotEmpty;
  }

  /// Number for the delete dialog: "Deletes ‹module› and its N handouts."
  Future<int> countHandouts(int id) {
    final count = _db.handouts.id.count();
    return (_db.selectOnly(_db.handouts)
          ..addColumns([count])
          ..where(_db.handouts.moduleId.equals(id)))
        .map((r) => r.read(count)!)
        .getSingle();
  }

  /// Deletes the module and its handouts (cascade). Returns the stored
  /// filenames to delete after the transaction committed — see
  /// `SubjectRepo.delete`.
  Future<List<String>> delete(int id) {
    return _db.transaction(() async {
      final files =
          await (_db.select(_db.handouts)..where((h) => h.moduleId.equals(id)))
              .map((h) => h.storedFilename)
              .get();
      await (_db.delete(_db.modules)..where((m) => m.id.equals(id))).go();
      return files;
    });
  }

  /// Saves a new order within one subject. [orderedIds] must contain every
  /// module of that subject once.
  Future<void> reorder(int subjectId, List<int> orderedIds) {
    return _db.transaction(() async {
      final currentIds =
          await (_db.selectOnly(_db.modules)
                ..addColumns([_db.modules.id])
                ..where(_db.modules.subjectId.equals(subjectId)))
              .map((r) => r.read(_db.modules.id)!)
              .get();
      checkReorderIds(currentIds, orderedIds);
      for (var i = 0; i < orderedIds.length; i++) {
        await (_db.update(_db.modules)
              ..where((m) => m.id.equals(orderedIds[i])))
            .write(ModulesCompanion(sortOrder: Value(i)));
      }
    });
  }

  /// Moves a module to another subject, placed at the bottom there.
  /// Its handouts come along automatically: they point at the module,
  /// not at the subject.
  Future<void> moveToSubject(int moduleId, int targetSubjectId) {
    return _db.transaction(() async {
      final module = await (_db.select(
        _db.modules,
      )..where((m) => m.id.equals(moduleId))).getSingleOrNull();
      if (module == null) throw StateError('Module $moduleId not found');
      if (module.subjectId == targetSubjectId) return;

      await (_db.update(
        _db.modules,
      )..where((m) => m.id.equals(moduleId))).write(
        ModulesCompanion(
          subjectId: Value(targetSubjectId),
          sortOrder: Value(await _nextOrderIn(targetSubjectId)),
        ),
      );
    });
  }

  Future<int> _nextOrderIn(int subjectId) async {
    final maxOrder = _db.modules.sortOrder.max();
    final row =
        await (_db.selectOnly(_db.modules)
              ..addColumns([maxOrder])
              ..where(_db.modules.subjectId.equals(subjectId)))
            .getSingle();
    return nextSortOrder(row.read(maxOrder));
  }
}
