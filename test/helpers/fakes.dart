import 'package:field_visits/data/visit_repository.dart';
import 'package:field_visits/models/visit.dart';
import 'package:field_visits/sync/visit_api.dart';

class InMemoryVisitRepository implements VisitRepository {
  final Map<String, Visit> rows = {};

  @override
  Future<void> insert(Visit visit) async => rows[visit.id] = visit;

  @override
  Future<void> update(Visit visit) async => rows[visit.id] = visit;

  @override
  Future<List<Visit>> visitsOn(DateTime day) async => rows.values
      .where((v) =>
          v.createdAt.year == day.year &&
          v.createdAt.month == day.month &&
          v.createdAt.day == day.day)
      .toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Future<List<Visit>> unsynced() async =>
      rows.values.where((v) => !v.isSynced).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  @override
  Future<void> resetInFlight() async {
    for (final v in rows.values.toList()) {
      if (v.syncStatus == SyncStatus.syncing) {
        rows[v.id] = v.copyWith(syncStatus: SyncStatus.pending);
      }
    }
  }
}

enum Reply { ok, fail, lostResponse }

/// A server whose replies are scripted per call. Unscripted calls succeed.
/// Like the real thing, it stores by visit id, so re-sends don't duplicate.
class ScriptedApi implements VisitApi {
  final List<Reply> script = [];
  final Map<String, Visit> stored = {};
  final List<String> calls = [];

  @override
  Future<void> push(Visit visit) async {
    calls.add(visit.id);
    final reply = script.isEmpty ? Reply.ok : script.removeAt(0);
    if (reply == Reply.fail) throw const SyncException('Server error (503)');
    stored[visit.id] = visit;
    if (reply == Reply.lostResponse) {
      throw const SyncException('Timed out waiting for server');
    }
  }
}

Visit makeVisit(String id, DateTime at, {SyncStatus status = SyncStatus.pending}) =>
    Visit(
      id: id,
      shopName: 'Shop $id',
      outcome: VisitOutcome.orderPlaced,
      note: '',
      createdAt: at,
      syncStatus: status,
    );
