import 'package:drift/drift.dart';

import '../database.dart';
import 'name_rules.dart';
import 'sort_order.dart';

/// An already-imported handout, as shown in a duplicate warning.
/// [displayName] is the full name, e.g. "Math – Limits" (D30).
typedef ExistingHandout = ({
  String displayName,
  String subjectName,
  String moduleName,
});

/// A handout and where it lives, for the details dialog.
typedef HandoutDetails = ({
  Handout handout,
  String subjectName,
  String moduleName,
});

/// One search result: the handout and where it lives (SPEC §3: "each result
/// shows Subject › Module").
typedef SearchHit = ({
  Handout handout,
  int subjectId,
  String? subjectColor,
  String subjectName,
  String moduleName,
});

class HandoutRepo {
  HandoutRepo(this._db);
  final AppDatabase _db;

  /// Handouts of one module, in the student's order.
  Stream<List<Handout>> watchForModule(int moduleId) {
    return (_db.select(_db.handouts)
          ..where((h) => h.moduleId.equals(moduleId))
          ..orderBy([(h) => OrderingTerm(expression: h.sortOrder)]))
        .watch();
  }

  /// Search across all handouts (SPEC §3, D11). Every word of [query] must
  /// appear in the handout's name — its own part or its subject's name, since
  /// the full name is "Math – Limits" (D30) — or in the original filename, in
  /// any order and
  /// ignoring case, so "handout 02 math" style queries work. Results come in
  /// the student's own order: subject, then module, then handout.
  ///
  /// A live query: results update if a handout is renamed, moved or deleted
  /// while the search screen is open. An empty query gives no results.
  ///
  /// Note: SQLite's LIKE ignores case for A–Z only, not for letters like Ñ/ñ.
  Stream<List<SearchHit>> watchSearch(String query) {
    final words = query.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    if (words.isEmpty) return Stream.value(const []);

    final h = _db.handouts;
    Expression<bool> matchesAll = const Constant(true);
    for (final word in words) {
      final pattern = '%${_escapeLike(word)}%';
      matchesAll =
          matchesAll &
          (h.ownName.like(pattern, escapeChar: r'\') |
              _db.subjects.name.like(pattern, escapeChar: r'\') |
              h.originalFilename.like(pattern, escapeChar: r'\'));
    }

    final select =
        _db.select(h).join([
            innerJoin(_db.modules, _db.modules.id.equalsExp(h.moduleId)),
            innerJoin(
              _db.subjects,
              _db.subjects.id.equalsExp(_db.modules.subjectId),
            ),
          ])
          ..where(matchesAll)
          ..orderBy([
            OrderingTerm(expression: _db.subjects.sortOrder),
            OrderingTerm(expression: _db.modules.sortOrder),
            OrderingTerm(expression: h.sortOrder),
          ]);
    return select
        .map(
          (row) => (
            handout: row.readTable(h),
            subjectId: row.readTable(_db.subjects).id,
            subjectColor: row.readTable(_db.subjects).color,
            subjectName: row.readTable(_db.subjects).name,
            moduleName: row.readTable(_db.modules).name,
          ),
        )
        .watch();
  }

  /// In LIKE, `%` and `_` are wildcards. Escape them (and the escape
  /// character itself) so typing "50%" or "my_notes" searches for exactly that.
  static String _escapeLike(String s) =>
      s.replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}');

  /// Finds a handout with this content hash, for duplicate detection on
  /// import (D6). Returns where it lives so the warning can say
  /// "Already in SHELMS as ‹name› (‹Subject › Module›)". If the same file was
  /// imported more than once ("Import anyway"), the first one is returned.
  Future<ExistingHandout?> findBySha256(String sha256) async {
    final row =
        await (_db.select(_db.handouts).join([
                innerJoin(
                  _db.modules,
                  _db.modules.id.equalsExp(_db.handouts.moduleId),
                ),
                innerJoin(
                  _db.subjects,
                  _db.subjects.id.equalsExp(_db.modules.subjectId),
                ),
              ])
              ..where(_db.handouts.sha256.equals(sha256))
              ..orderBy([OrderingTerm(expression: _db.handouts.id)])
              ..limit(1))
            .getSingleOrNull();
    if (row == null) return null;
    return (
      displayName: handoutName(
        row.readTable(_db.subjects).name,
        row.readTable(_db.handouts).ownName,
      ),
      subjectName: row.readTable(_db.subjects).name,
      moduleName: row.readTable(_db.modules).name,
    );
  }

  /// Adds a handout row at the bottom of the module. Returns its id.
  ///
  /// Only the import service (M3) calls this, after the file has been copied
  /// to `handouts/<storedFilename>`. If this throws, the import service
  /// deletes that copy (SPEC §5 step 6).
  Future<int> insert({
    required int moduleId,
    required String ownName,
    required String originalFilename,
    required String storedFilename,
    required String sha256,
    required int sizeBytes,
    int? pageCount,
  }) async {
    final validName = validateOwnName(ownName);
    return _db.transaction(() async {
      return _db
          .into(_db.handouts)
          .insert(
            HandoutsCompanion.insert(
              moduleId: moduleId,
              ownName: validName,
              originalFilename: originalFilename,
              storedFilename: storedFilename,
              sha256: sha256,
              sizeBytes: sizeBytes,
              pageCount: Value(pageCount),
              sortOrder: await _nextOrderIn(moduleId),
              importedAt: DateTime.now(),
            ),
          );
    });
  }

  /// One handout, or null if it no longer exists.
  Future<Handout?> getById(int id) => (_db.select(
    _db.handouts,
  )..where((h) => h.id.equals(id))).getSingleOrNull();

  /// Records that the student opened the handout now.
  Future<void> markOpened(int id) =>
      _update(id, HandoutsCompanion(lastOpenedAt: Value(DateTime.now())));

  /// Remembers the page the student is on, to reopen there (SPEC §3 Reader).
  Future<void> saveLastPage(int id, int page) =>
      _update(id, HandoutsCompanion(lastPage: Value(page)));

  /// Fills in the page count found when the PDF is opened (SPEC §4: "filled
  /// on first open if not known at import").
  Future<void> setPageCount(int id, int pageCount) =>
      _update(id, HandoutsCompanion(pageCount: Value(pageCount)));

  // A handout deleted while open is not an error: nothing to update.
  Future<void> _update(int id, HandoutsCompanion changes) =>
      (_db.update(_db.handouts)..where((h) => h.id.equals(id))).write(changes);

  /// One handout with the names of its subject and module, for the details
  /// dialog. Null if it no longer exists.
  Future<HandoutDetails?> getDetails(int id) async {
    final row = await (_db.select(_db.handouts).join([
      innerJoin(_db.modules, _db.modules.id.equalsExp(_db.handouts.moduleId)),
      innerJoin(_db.subjects, _db.subjects.id.equalsExp(_db.modules.subjectId)),
    ])..where(_db.handouts.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    return (
      handout: row.readTable(_db.handouts),
      subjectName: row.readTable(_db.subjects).name,
      moduleName: row.readTable(_db.modules).name,
    );
  }

  /// Points a handout at a new file ("Replace file" for a missing file,
  /// SPEC §6). Display name, module, position and last page are kept; the
  /// fields that describe the file itself are replaced.
  ///
  /// Returns the *old* stored filename so the caller can delete that file
  /// after this committed. Throws if the handout no longer exists.
  Future<String> replaceFile(
    int id, {
    required String originalFilename,
    required String storedFilename,
    required String sha256,
    required int sizeBytes,
    required int pageCount,
  }) {
    return _db.transaction(() async {
      final handout = await getById(id);
      if (handout == null) throw StateError('Handout $id not found');
      await _update(
        id,
        HandoutsCompanion(
          originalFilename: Value(originalFilename),
          storedFilename: Value(storedFilename),
          sha256: Value(sha256),
          sizeBytes: Value(sizeBytes),
          pageCount: Value(pageCount),
        ),
      );
      return handout.storedFilename;
    });
  }

  /// Changes the student's own part of the name only (D30); it may be empty.
  /// The file and original filename stay as they are (D3).
  Future<void> rename(int id, String ownName) async {
    final validName = validateOwnName(ownName);
    final updated =
        await (_db.update(_db.handouts)..where((h) => h.id.equals(id))).write(
          HandoutsCompanion(ownName: Value(validName)),
        );
    if (updated == 0) throw StateError('Handout $id not found');
  }

  /// Deletes the row. Returns its stored filename (null if there was no such
  /// handout) so the caller can delete the app copy afterwards (D8).
  Future<String?> delete(int id) {
    return _db.transaction(() async {
      final handout = await (_db.select(
        _db.handouts,
      )..where((h) => h.id.equals(id))).getSingleOrNull();
      if (handout == null) return null;
      await (_db.delete(_db.handouts)..where((h) => h.id.equals(id))).go();
      return handout.storedFilename;
    });
  }

  /// Saves a new order within one module. [orderedIds] must contain every
  /// handout of that module once.
  Future<void> reorder(int moduleId, List<int> orderedIds) {
    return _db.transaction(() async {
      final currentIds =
          await (_db.selectOnly(_db.handouts)
                ..addColumns([_db.handouts.id])
                ..where(_db.handouts.moduleId.equals(moduleId)))
              .map((r) => r.read(_db.handouts.id)!)
              .get();
      checkReorderIds(currentIds, orderedIds);
      for (var i = 0; i < orderedIds.length; i++) {
        await (_db.update(_db.handouts)
              ..where((h) => h.id.equals(orderedIds[i])))
            .write(HandoutsCompanion(sortOrder: Value(i)));
      }
    });
  }

  /// Moves a handout to another module (in any subject), at the bottom there.
  Future<void> moveToModule(int handoutId, int targetModuleId) {
    return _db.transaction(() async {
      final handout = await (_db.select(
        _db.handouts,
      )..where((h) => h.id.equals(handoutId))).getSingleOrNull();
      if (handout == null) throw StateError('Handout $handoutId not found');
      if (handout.moduleId == targetModuleId) return;

      await (_db.update(
        _db.handouts,
      )..where((h) => h.id.equals(handoutId))).write(
        HandoutsCompanion(
          moduleId: Value(targetModuleId),
          sortOrder: Value(await _nextOrderIn(targetModuleId)),
        ),
      );
    });
  }

  Future<int> _nextOrderIn(int moduleId) async {
    final maxOrder = _db.handouts.sortOrder.max();
    final row =
        await (_db.selectOnly(_db.handouts)
              ..addColumns([maxOrder])
              ..where(_db.handouts.moduleId.equals(moduleId)))
            .getSingle();
    return nextSortOrder(row.read(maxOrder));
  }
}
