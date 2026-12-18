enum VisitOutcome {
  orderPlaced('Order placed'),
  followUp('Follow-up needed'),
  noOrder('No order'),
  shopClosed('Shop closed');

  const VisitOutcome(this.label);
  final String label;

  static VisitOutcome fromName(String name) =>
      values.firstWhere((o) => o.name == name, orElse: () => noOrder);
}

enum SyncStatus {
  /// Saved on the phone, never sent.
  pending,

  /// A request is in flight right now.
  syncing,

  /// The server has confirmed it.
  synced,

  /// Last attempt failed; will be retried at [Visit.nextAttemptAt].
  failed;

  static SyncStatus fromName(String name) =>
      values.firstWhere((s) => s.name == name, orElse: () => pending);
}

class Visit {
  const Visit({
    required this.id,
    required this.shopName,
    required this.outcome,
    required this.note,
    required this.createdAt,
    this.photoFile,
    this.syncStatus = SyncStatus.pending,
    this.attempts = 0,
    this.lastError,
    this.nextAttemptAt,
    this.syncedAt,
  });

  /// Generated on the phone. Doubles as the idempotency key for the server,
  /// so a retried upload can never create a duplicate.
  final String id;
  final String shopName;
  final VisitOutcome outcome;
  final String note;
  final DateTime createdAt;

  /// File name inside the app's photo folder (not an absolute path, because
  /// the app container path can change between installs on iOS).
  final String? photoFile;

  final SyncStatus syncStatus;
  final int attempts;
  final String? lastError;
  final DateTime? nextAttemptAt;
  final DateTime? syncedAt;

  bool get isSynced => syncStatus == SyncStatus.synced;

  Visit copyWith({
    SyncStatus? syncStatus,
    int? attempts,
    String? lastError,
    DateTime? nextAttemptAt,
    DateTime? syncedAt,
    bool clearError = false,
  }) {
    return Visit(
      id: id,
      shopName: shopName,
      outcome: outcome,
      note: note,
      createdAt: createdAt,
      photoFile: photoFile,
      syncStatus: syncStatus ?? this.syncStatus,
      attempts: attempts ?? this.attempts,
      lastError: clearError ? null : (lastError ?? this.lastError),
      nextAttemptAt: clearError ? null : (nextAttemptAt ?? this.nextAttemptAt),
      syncedAt: syncedAt ?? this.syncedAt,
    );
  }

  Map<String, Object?> toRow() => {
        'id': id,
        'shop_name': shopName,
        'outcome': outcome.name,
        'note': note,
        'photo_file': photoFile,
        'created_at': createdAt.millisecondsSinceEpoch,
        'sync_status': syncStatus.name,
        'attempts': attempts,
        'last_error': lastError,
        'next_attempt_at': nextAttemptAt?.millisecondsSinceEpoch,
        'synced_at': syncedAt?.millisecondsSinceEpoch,
      };

  factory Visit.fromRow(Map<String, Object?> row) {
    DateTime? time(String key) => row[key] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(row[key] as int);
    return Visit(
      id: row['id'] as String,
      shopName: row['shop_name'] as String,
      outcome: VisitOutcome.fromName(row['outcome'] as String),
      note: row['note'] as String,
      photoFile: row['photo_file'] as String?,
      createdAt: time('created_at')!,
      syncStatus: SyncStatus.fromName(row['sync_status'] as String),
      attempts: row['attempts'] as int,
      lastError: row['last_error'] as String?,
      nextAttemptAt: time('next_attempt_at'),
      syncedAt: time('synced_at'),
    );
  }

  /// What the server receives.
  Map<String, Object?> toPayload() => {
        'id': id,
        'shopName': shopName,
        'outcome': outcome.name,
        'note': note,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'hasPhoto': photoFile != null,
      };
}
