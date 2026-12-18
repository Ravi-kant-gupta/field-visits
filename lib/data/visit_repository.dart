import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/visit.dart';

/// Local storage for visits. The phone is the source of truth; the server
/// only ever gets a copy.
abstract class VisitRepository {
  Future<void> insert(Visit visit);
  Future<void> update(Visit visit);

  /// Visits created on the same local calendar day as [day], newest first.
  Future<List<Visit>> visitsOn(DateTime day);

  /// Everything the server hasn't confirmed yet, oldest first.
  Future<List<Visit>> unsynced();

  /// If the app was killed mid-upload, a visit can be stuck in `syncing`.
  /// Put those back in the queue.
  Future<void> resetInFlight();
}

class SqfliteVisitRepository implements VisitRepository {
  SqfliteVisitRepository._(this._db);

  final Database _db;

  static Future<SqfliteVisitRepository> open({
    DatabaseFactory? factory,
    String? path,
  }) async {
    final dbFactory = factory ?? databaseFactory;
    final dbPath =
        path ?? p.join(await dbFactory.getDatabasesPath(), 'visits.db');
    final db = await dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE visits (
              id TEXT PRIMARY KEY,
              shop_name TEXT NOT NULL,
              outcome TEXT NOT NULL,
              note TEXT NOT NULL,
              photo_file TEXT,
              created_at INTEGER NOT NULL,
              sync_status TEXT NOT NULL,
              attempts INTEGER NOT NULL DEFAULT 0,
              last_error TEXT,
              next_attempt_at INTEGER,
              synced_at INTEGER
            )
          ''');
          await db.execute(
              'CREATE INDEX idx_visits_created_at ON visits(created_at)');
          await db.execute(
              'CREATE INDEX idx_visits_sync_status ON visits(sync_status)');
        },
      ),
    );
    return SqfliteVisitRepository._(db);
  }

  Future<void> close() => _db.close();

  @override
  Future<void> insert(Visit visit) => _db.insert('visits', visit.toRow());

  @override
  Future<void> update(Visit visit) => _db.update(
        'visits',
        visit.toRow(),
        where: 'id = ?',
        whereArgs: [visit.id],
      );

  @override
  Future<List<Visit>> visitsOn(DateTime day) async {
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(day.year, day.month, day.day + 1);
    final rows = await _db.query(
      'visits',
      where: 'created_at >= ? AND created_at < ?',
      whereArgs: [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
      orderBy: 'created_at DESC',
    );
    return rows.map(Visit.fromRow).toList();
  }

  @override
  Future<List<Visit>> unsynced() async {
    final rows = await _db.query(
      'visits',
      where: 'sync_status != ?',
      whereArgs: [SyncStatus.synced.name],
      orderBy: 'created_at ASC',
    );
    return rows.map(Visit.fromRow).toList();
  }

  @override
  Future<void> resetInFlight() => _db.update(
        'visits',
        {'sync_status': SyncStatus.pending.name},
        where: 'sync_status = ?',
        whereArgs: [SyncStatus.syncing.name],
      );
}
