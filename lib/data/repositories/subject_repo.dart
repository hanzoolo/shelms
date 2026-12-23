import 'package:drift/drift.dart';

import '../database.dart';
import 'name_rules.dart';
import 'sort_order.dart';

class SubjectRepo {
  SubjectRepo(this._db);
  final AppDatabase _db;

  /// All subjects in the student's order. Emits again on every change.
  Stream<List<Subject>> watchAll() => _ordered().watch();

  /// How many modules and handouts each subject holds, by subject id, for
  /// the "2 modules · 5 handouts" line under each subject (D29). One grouped
  /// query; LEFT JOINs keep empty subjects (0, 0). Updates on every change.
  Stream<Map<int, ({int modules, int handouts})>> watchContentCounts() {
    final moduleCount = _db.modules.id.count(distinct: true);
    final handoutCount = _db.handouts.id.count();
    final query =
        _db.selectOnly(_db.subjects).join([
            leftOuterJoin(
              _db.modules,
              _db.modules.subjectId.equalsExp(_db.subjects.id),
            ),
            leftOuterJoin(
              _db.handouts,
              _db.handouts.moduleId.equalsExp(_db.modules.id),
            ),
          ])
          ..addColumns([_db.subjects.id, moduleCount, handoutCount])
          ..groupBy([_db.subjects.id]);
    return query.watch().map(
      (rows) => {
        for (final r in rows)
          r.read(_db.subjects.id)!: (
            modules: r.read(moduleCount)!,
            handouts: r.read(handoutCount)!,
          ),
      },
    );
  }

  /// All subjects once, without listening for changes (e.g. to fill the
  /// "Move to subject" dialog).
  Future<List<Subject>> getAll() => _ordered().get();

  SimpleSelectStatement<$SubjectsTable, Subject> _ordered() =>
      _db.select(_db.subjects)
        ..orderBy([(s) => OrderingTerm(expression: s.sortOrder)]);

  /// Creates a subject at the bottom of the list. Returns its id.
  /// [icon], [color] and [imageFilename] set its display image (D27);
  /// null means the default look.
  Future<int> create(
    String name, {
    String? icon,
    String? color,
    String? imageFilename,
  }) async {
    final validName = validateName(name);
    // Transaction so two quick creates can't read the same max sort_order.
    return _db.transaction(() async {
      final maxOrder = _db.subjects.sortOrder.max();
      final row = await (_db.selectOnly(
        _db.subjects,
      )..addColumns([maxOrder])).getSingle();
      return _db
          .into(_db.subjects)
          .insert(
            SubjectsCompanion.insert(
              name: validName,
              sortOrder: nextSortOrder(row.read(maxOrder)),
              createdAt: DateTime.now(),
              icon: Value(icon),
              color: Value(color),
              imageFilename: Value(imageFilename),
            ),
          );
    });
  }

  Future<void> rename(int id, String name) async {
    final validName = validateName(name);
    final updated =
        await (_db.update(_db.subjects)..where((s) => s.id.equals(id))).write(
          SubjectsCompanion(name: Value(validName)),
        );
    if (updated == 0) throw StateError('Subject $id not found');
  }

  /// Saves the subject editor: name and display image together (D27).
  ///
  /// Returns the photo filename the subject had *before*, so the caller can
  /// delete that file after this committed — only if it was replaced or
  /// removed. Throws if the subject no longer exists.
  Future<String?> updateLook(
    int id, {
    required String name,
    required String? icon,
    required String? color,
    required String? imageFilename,
  }) async {
    final validName = validateName(name);
    return _db.transaction(() async {
      final before = await (_db.select(
        _db.subjects,
      )..where((s) => s.id.equals(id))).getSingleOrNull();
      if (before == null) throw StateError('Subject $id not found');
      await (_db.update(_db.subjects)..where((s) => s.id.equals(id))).write(
        SubjectsCompanion(
          name: Value(validName),
          icon: Value(icon),
          color: Value(color),
          imageFilename: Value(imageFilename),
        ),
      );
      return before.imageFilename;
    });
  }

  /// For the soft "a subject with this name already exists" warning.
  /// Duplicates are allowed; this only tells the UI to warn.
  Future<bool> nameExists(String name, {int? excludeId}) async {
    final validName = validateName(name);
    final query = _db.select(_db.subjects)
      ..where((s) => s.name.equals(validName));
    if (excludeId != null) query.where((s) => s.id.equals(excludeId).not());
    return (await query.get()).isNotEmpty;
  }

  /// Numbers for the delete dialog: "Deletes ‹subject›, its M modules and
  /// N handouts."
  Future<({int modules, int handouts})> countContents(int id) async {
    final moduleCount = _db.modules.id.count();
    final modules =
        await (_db.selectOnly(_db.modules)
              ..addColumns([moduleCount])
              ..where(_db.modules.subjectId.equals(id)))
            .map((r) => r.read(moduleCount)!)
            .getSingle();

    final handoutCount = _db.handouts.id.count();
    final handouts =
        await (_db.selectOnly(_db.handouts).join([
                innerJoin(
                  _db.modules,
                  _db.modules.id.equalsExp(_db.handouts.moduleId),
                ),
              ])
              ..addColumns([handoutCount])
              ..where(_db.modules.subjectId.equals(id)))
            .map((r) => r.read(handoutCount)!)
            .getSingle();

    return (modules: modules, handouts: handouts);
  }

  /// Deletes the subject; its modules and handouts go with it (cascade).
  ///
  /// Returns the stored filenames of the deleted handouts. The caller deletes
  /// those files *after* this returns, i.e. after the transaction committed
  /// (SPEC §6) — if the DB delete fails, no file is touched.
  Future<List<String>> delete(int id) {
    return _db.transaction(() async {
      final files =
          await (_db.select(_db.handouts).join([
                innerJoin(
                  _db.modules,
                  _db.modules.id.equalsExp(_db.handouts.moduleId),
                ),
              ])..where(_db.modules.subjectId.equals(id)))
              .map((r) => r.readTable(_db.handouts).storedFilename)
              .get();
      await (_db.delete(_db.subjects)..where((s) => s.id.equals(id))).go();
      return files;
    });
  }

  /// Saves a new order. [orderedIds] must contain every subject id once,
  /// in the order shown after the drag.
  Future<void> reorder(List<int> orderedIds) {
    return _db.transaction(() async {
      final currentIds =
          await (_db.selectOnly(_db.subjects)..addColumns([_db.subjects.id]))
              .map((r) => r.read(_db.subjects.id)!)
              .get();
      checkReorderIds(currentIds, orderedIds);
      for (var i = 0; i < orderedIds.length; i++) {
        await (_db.update(_db.subjects)
              ..where((s) => s.id.equals(orderedIds[i])))
            .write(SubjectsCompanion(sortOrder: Value(i)));
      }
    });
  }
}
