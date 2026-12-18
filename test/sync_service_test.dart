import 'package:fake_async/fake_async.dart';
import 'package:field_visits/models/visit.dart';
import 'package:field_visits/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/fakes.dart';

void main() {
  late InMemoryVisitRepository repo;
  late ScriptedApi api;
  late DateTime now;
  late SyncService sync;

  setUp(() {
    repo = InMemoryVisitRepository();
    api = ScriptedApi();
    now = DateTime(2026, 12, 18, 10);
    sync = SyncService(repository: repo, api: api, now: () => now);
  });

  tearDown(() => sync.dispose());

  test('pending visit is pushed and marked synced', () async {
    await repo.insert(makeVisit('a', now));

    await sync.sync();

    final v = repo.rows['a']!;
    expect(v.syncStatus, SyncStatus.synced);
    expect(v.syncedAt, now);
    expect(api.stored.keys, ['a']);
  });

  test('failed push keeps the visit, records the error and backs off', () async {
    await repo.insert(makeVisit('a', now));
    api.script.add(Reply.fail);

    await sync.sync();

    final v = repo.rows['a']!;
    expect(v.syncStatus, SyncStatus.failed);
    expect(v.attempts, 1);
    expect(v.lastError, 'Server error (503)');
    expect(v.nextAttemptAt, now.add(const Duration(seconds: 2)));
  });

  test('does not retry before the backoff is up, retries after', () async {
    await repo.insert(makeVisit('a', now));
    api.script.add(Reply.fail);
    await sync.sync();

    now = now.add(const Duration(seconds: 1));
    await sync.sync();
    expect(api.calls, hasLength(1), reason: 'still inside backoff');

    now = now.add(const Duration(seconds: 1));
    await sync.sync();
    expect(api.calls, hasLength(2));
    expect(repo.rows['a']!.syncStatus, SyncStatus.synced);
    expect(repo.rows['a']!.lastError, isNull);
  });

  test('force ignores backoff (pull to refresh / network back)', () async {
    await repo.insert(makeVisit('a', now));
    api.script.add(Reply.fail);
    await sync.sync();

    await sync.sync(force: true);

    expect(api.calls, hasLength(2));
    expect(repo.rows['a']!.isSynced, isTrue);
  });

  test('backoff doubles and is capped', () {
    expect(sync.backoffFor(1), const Duration(seconds: 2));
    expect(sync.backoffFor(2), const Duration(seconds: 4));
    expect(sync.backoffFor(5), const Duration(seconds: 32));
    expect(sync.backoffFor(50), const Duration(minutes: 5));
  });

  test('lost response is retried without creating a duplicate', () async {
    await repo.insert(makeVisit('a', now));
    api.script.add(Reply.lostResponse);

    await sync.sync();
    expect(repo.rows['a']!.syncStatus, SyncStatus.failed);
    expect(api.stored, contains('a'), reason: 'server did get it');

    await sync.sync(force: true);
    expect(repo.rows['a']!.isSynced, isTrue);
    expect(api.calls, ['a', 'a']);
    expect(api.stored, hasLength(1));
  });

  test('one failing visit does not block the others', () async {
    await repo.insert(makeVisit('a', now));
    await repo.insert(makeVisit('b', now.add(const Duration(minutes: 1))));
    api.script.add(Reply.fail); // 'a' is oldest, goes first

    await sync.sync();

    expect(repo.rows['a']!.syncStatus, SyncStatus.failed);
    expect(repo.rows['b']!.syncStatus, SyncStatus.synced);
  });

  test('visit stuck in "syncing" after a crash is retried on start', () async {
    await repo.insert(makeVisit('a', now, status: SyncStatus.syncing));

    await sync.start();

    expect(repo.rows['a']!.isSynced, isTrue);
  });

  test('overlapping sync calls never push the same visit twice', () async {
    await repo.insert(makeVisit('a', now));

    await Future.wait([sync.sync(), sync.sync(), sync.sync()]);

    expect(api.calls, ['a']);
  });

  test('retries on its own when the backoff timer fires', () {
    fakeAsync((async) {
      final start = DateTime(2026, 12, 18, 10);
      final timedSync = SyncService(
        repository: repo,
        api: api,
        now: () => start.add(async.elapsed),
      );
      repo.insert(makeVisit('a', start));
      api.script.addAll([Reply.fail, Reply.fail]);

      timedSync.sync();
      async.flushMicrotasks();
      expect(repo.rows['a']!.attempts, 1);

      async.elapse(const Duration(seconds: 2)); // 1st retry, fails again
      expect(repo.rows['a']!.attempts, 2);
      expect(repo.rows['a']!.isSynced, isFalse);

      async.elapse(const Duration(seconds: 4)); // 2nd retry, succeeds
      expect(repo.rows['a']!.isSynced, isTrue);
      expect(api.calls, hasLength(3));

      timedSync.dispose();
    });
  });
}
