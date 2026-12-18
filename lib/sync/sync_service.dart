import 'dart:async';
import 'dart:math';

import '../data/visit_repository.dart';
import '../models/visit.dart';
import 'visit_api.dart';

/// Pushes unsynced visits to the server and retries failures with
/// exponential backoff.
///
/// Rules:
/// - A visit is always written to the phone first; sync only ever changes its
///   status, never whether it exists.
/// - Only one sync pass runs at a time. Asking for a sync while one is running
///   queues one more pass instead of starting a second, parallel one.
/// - Failed visits are retried forever (with a capped delay). Giving up would
///   mean silently losing a visit.
class SyncService {
  SyncService({
    required VisitRepository repository,
    required this._api,
    DateTime Function()? now,
    this.baseDelay = const Duration(seconds: 2),
    this.maxDelay = const Duration(minutes: 5),
    this.requestTimeout = const Duration(seconds: 20),
  })  : _repo = repository,
        _now = now ?? DateTime.now;

  final VisitRepository _repo;
  final VisitApi _api;
  final DateTime Function() _now;

  final Duration baseDelay;
  final Duration maxDelay;
  final Duration requestTimeout;

  final _updates = StreamController<Visit>.broadcast();
  Future<void>? _inFlight;
  bool _runAgain = false;
  bool _forceRequested = false;
  Timer? _retryTimer;
  bool _disposed = false;

  /// Emits a visit every time its sync status changes.
  Stream<Visit> get updates => _updates.stream;

  /// Call once at app start.
  Future<void> start() async {
    await _repo.resetInFlight();
    await sync();
  }

  /// Delay before retry number [attempts] (1-based): 2s, 4s, 8s ... maxDelay.
  Duration backoffFor(int attempts) {
    final factor = pow(2, min(attempts - 1, 20)).toInt();
    final delay = baseDelay * factor;
    return delay > maxDelay ? maxDelay : delay;
  }

  /// Pushes every unsynced visit that is due. With [force], visits waiting on
  /// backoff are tried immediately too (pull-to-refresh, network came back).
  Future<void> sync({bool force = false}) {
    if (_disposed) return Future.value();
    _forceRequested = _forceRequested || force;
    _runAgain = true;
    return _inFlight ??= _drain();
  }

  Future<void> _drain() async {
    try {
      while (_runAgain && !_disposed) {
        _runAgain = false;
        final force = _forceRequested;
        _forceRequested = false;
        await _pass(force: force);
      }
    } finally {
      _inFlight = null;
    }
    await _scheduleNextRetry();
  }

  Future<void> _pass({required bool force}) async {
    final queue = await _repo.unsynced();
    final now = _now();
    for (final visit in queue) {
      if (_disposed) return;
      final due = visit.nextAttemptAt == null || !visit.nextAttemptAt!.isAfter(now);
      if (force || due) await _push(visit);
    }
  }

  Future<void> _push(Visit visit) async {
    await _save(visit.copyWith(syncStatus: SyncStatus.syncing));
    try {
      await _api.push(visit).timeout(requestTimeout);
      await _save(visit.copyWith(
        syncStatus: SyncStatus.synced,
        syncedAt: _now(),
        clearError: true,
      ));
    } catch (error) {
      final attempts = visit.attempts + 1;
      await _save(visit.copyWith(
        syncStatus: SyncStatus.failed,
        attempts: attempts,
        lastError: _describe(error),
        nextAttemptAt: _now().add(backoffFor(attempts)),
      ));
    }
  }

  Future<void> _save(Visit visit) async {
    await _repo.update(visit);
    if (!_updates.isClosed) _updates.add(visit);
  }

  Future<void> _scheduleNextRetry() async {
    final queue = await _repo.unsynced();
    _retryTimer?.cancel();
    _retryTimer = null;
    if (_disposed || queue.isEmpty) return;

    final now = _now();
    final next = queue
        .map((v) => v.nextAttemptAt ?? now)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final delay = next.difference(now);
    _retryTimer = Timer(delay.isNegative ? Duration.zero : delay, sync);
  }

  String _describe(Object error) {
    if (error is SyncException) return error.message;
    if (error is TimeoutException) return 'Request timed out';
    return error.toString();
  }

  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    _updates.close();
  }
}
