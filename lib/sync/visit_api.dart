import '../models/visit.dart';

/// The remote endpoint visits are pushed to.
abstract class VisitApi {
  /// Completes when the server has stored the visit. Must be safe to call
  /// more than once for the same visit: the server dedupes on [Visit.id].
  Future<void> push(Visit visit);
}

class SyncException implements Exception {
  const SyncException(this.message);
  final String message;

  @override
  String toString() => message;
}
