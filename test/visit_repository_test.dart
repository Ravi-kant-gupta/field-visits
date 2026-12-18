import 'dart:io';

import 'package:field_visits/data/visit_repository.dart';
import 'package:field_visits/models/visit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers/fakes.dart';

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late String dbPath;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('visits_test');
    dbPath = '${dir.path}/visits.db';
  });

  tearDown(() => dir.delete(recursive: true));

  Future<SqfliteVisitRepository> open() =>
      SqfliteVisitRepository.open(factory: databaseFactoryFfi, path: dbPath);

  test('visits survive closing and reopening the database (app restart)',
      () async {
    final now = DateTime.now();
    var repo = await open();
    await repo.insert(makeVisit('a', now));
    await repo.update(failedCopy(makeVisit('a', now), now));
    await repo.close();

    repo = await open();
    final today = await repo.visitsOn(now);
    expect(today.single.id, 'a');
    expect(today.single.syncStatus, SyncStatus.failed);
    expect(today.single.attempts, 1);
    expect(today.single.lastError, 'No network');
    await repo.close();
  });

  test('visitsOn only returns that day, newest first', () async {
    final repo = await open();
    final today = DateTime(2026, 12, 18, 9);
    await repo.insert(makeVisit('yesterday', today.subtract(const Duration(days: 1))));
    await repo.insert(makeVisit('early', today));
    await repo.insert(makeVisit('late', today.add(const Duration(hours: 5))));

    final visits = await repo.visitsOn(today);
    expect(visits.map((v) => v.id), ['late', 'early']);
    await repo.close();
  });

  test('unsynced includes older days; resetInFlight requeues', () async {
    final repo = await open();
    final now = DateTime(2026, 12, 18, 9);
    await repo.insert(makeVisit('old', now.subtract(const Duration(days: 2))));
    await repo.insert(makeVisit('done', now, status: SyncStatus.synced));
    await repo.insert(makeVisit('stuck', now, status: SyncStatus.syncing));

    await repo.resetInFlight();
    final unsynced = await repo.unsynced();
    expect(unsynced.map((v) => v.id), ['old', 'stuck']);
    expect(unsynced.every((v) => v.syncStatus == SyncStatus.pending), isTrue);
    await repo.close();
  });
}

Visit failedCopy(Visit v, DateTime now) => v.copyWith(
      syncStatus: SyncStatus.failed,
      attempts: 1,
      lastError: 'No network',
      nextAttemptAt: now.add(const Duration(seconds: 2)),
    );
