import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'data/photo_store.dart';
import 'data/visit_repository.dart';
import 'models/visit.dart';
import 'sync/sync_service.dart';

/// What the screens talk to. Saves locally first, then nudges sync.
class VisitsController extends ChangeNotifier {
  VisitsController({
    required VisitRepository repository,
    required this._sync,
    this.photos,
    DateTime Function()? now,
  })  : _repo = repository,
        _now = now ?? DateTime.now;

  final VisitRepository _repo;
  final SyncService _sync;
  final PhotoStore? photos;
  final DateTime Function() _now;
  StreamSubscription<Visit>? _sub;
  bool _reloadQueued = false;

  List<Visit> today = const [];

  /// Unsynced visits across all days, including ones from before today that
  /// are no longer on the list but still need to reach the server.
  int unsyncedCount = 0;
  int unsyncedFromEarlierDays = 0;
  bool loaded = false;

  Future<void> init() async {
    _sub = _sync.updates.listen((_) => _queueReload());
    await reload();
  }

  Future<void> reload() async {
    final now = _now();
    final visits = await _repo.visitsOn(now);
    final unsynced = await _repo.unsynced();
    final startOfToday = DateTime(now.year, now.month, now.day);
    today = visits;
    unsyncedCount = unsynced.length;
    unsyncedFromEarlierDays =
        unsynced.where((v) => v.createdAt.isBefore(startOfToday)).length;
    loaded = true;
    notifyListeners();
  }

  void _queueReload() {
    if (_reloadQueued) return;
    _reloadQueued = true;
    scheduleMicrotask(() {
      _reloadQueued = false;
      reload();
    });
  }

  Future<Visit> logVisit({
    required String shopName,
    required VisitOutcome outcome,
    required String note,
    String? photoPath,
  }) async {
    final id = const Uuid().v4();
    String? photoFile;
    if (photoPath != null && photos != null) {
      photoFile = await photos!.save(photoPath, id);
    }
    final visit = Visit(
      id: id,
      shopName: shopName.trim(),
      outcome: outcome,
      note: note.trim(),
      photoFile: photoFile,
      createdAt: _now(),
    );
    await _repo.insert(visit);
    await reload();
    unawaited(_sync.sync());
    return visit;
  }

  Future<void> syncNow() => _sync.sync(force: true);

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
