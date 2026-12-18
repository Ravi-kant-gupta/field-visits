import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

/// Tracks whether we think we can reach the network: the device's real
/// connectivity, plus a "simulate no signal" switch so the offline path can be
/// demoed on an emulator without touching airplane mode.
class NetworkMonitor extends ChangeNotifier {
  NetworkMonitor({this._connectivity});

  final Connectivity? _connectivity;
  StreamSubscription<List<ConnectivityResult>>? _sub;

  bool _deviceOnline = true;
  bool _simulateOffline = false;

  /// Called when we go from offline to online.
  VoidCallback? onBackOnline;

  bool get isOnline => _deviceOnline && !_simulateOffline;
  bool get simulateOffline => _simulateOffline;

  Future<void> start() async {
    final connectivity = _connectivity ?? Connectivity();
    try {
      _deviceOnline = _hasLink(await connectivity.checkConnectivity());
    } catch (_) {
      _deviceOnline = true; // if we can't tell, let the request decide
    }
    _sub = connectivity.onConnectivityChanged
        .listen((results) => _set(() => _deviceOnline = _hasLink(results)));
  }

  set simulateOffline(bool value) => _set(() => _simulateOffline = value);

  void _set(VoidCallback change) {
    final wasOnline = isOnline;
    change();
    notifyListeners();
    if (!wasOnline && isOnline) onBackOnline?.call();
  }

  static bool _hasLink(List<ConnectivityResult> results) =>
      results.any((r) => r != ConnectivityResult.none);

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
