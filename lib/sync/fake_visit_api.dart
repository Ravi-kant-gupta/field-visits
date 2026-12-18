import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/visit.dart';
import 'visit_api.dart';

/// In-process stand-in for the real backend.
///
/// It behaves like a flaky field connection:
/// - fails straight away when there is no network,
/// - otherwise fails [failureRate] of the time. Half of those failures are a
///   plain server error; the other half store the visit and then "lose" the
///   response, which is the case that causes duplicates if the client doesn't
///   send an idempotency key.
class FakeVisitApi extends ChangeNotifier implements VisitApi {
  FakeVisitApi({
    required this._isOnline,
    this._failureRate = 0.3,
    this.latency = const Duration(milliseconds: 600),
    Random? random,
  }) : _random = random ?? Random();

  final bool Function() _isOnline;
  final Duration latency;
  final Random _random;

  final Map<String, Map<String, Object?>> _stored = {};
  int _duplicatesIgnored = 0;

  double _failureRate;
  double get failureRate => _failureRate;
  set failureRate(double value) {
    _failureRate = value.clamp(0, 1);
    notifyListeners();
  }

  /// Distinct visits the "server" holds.
  int get storedCount => _stored.length;

  /// Re-sent visits the server recognised by id and did not store twice.
  int get duplicatesIgnored => _duplicatesIgnored;

  @override
  Future<void> push(Visit visit) async {
    if (!_isOnline()) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      throw const SyncException('No network');
    }
    await Future<void>.delayed(latency);

    final fail = _random.nextDouble() < _failureRate;
    final loseResponse = fail && _random.nextBool();
    if (fail && !loseResponse) {
      throw const SyncException('Server error (503)');
    }

    if (_stored.containsKey(visit.id)) {
      _duplicatesIgnored++;
    } else {
      _stored[visit.id] = visit.toPayload();
    }
    notifyListeners();

    if (loseResponse) {
      throw const SyncException('Timed out waiting for server');
    }
  }
}
