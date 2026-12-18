import 'package:material_ui/material_ui.dart';

import '../models/visit.dart';

class SyncBadge extends StatelessWidget {
  const SyncBadge({super.key, required this.visit});

  final Visit visit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (IconData icon, String label, Color color) = switch (visit.syncStatus) {
      SyncStatus.synced => (
          Icons.cloud_done,
          'Synced ${TimeOfDay.fromDateTime(visit.syncedAt!).format(context)}',
          Colors.green.shade700,
        ),
      SyncStatus.syncing => (Icons.sync, 'Syncing…', scheme.primary),
      SyncStatus.pending => (
          Icons.cloud_queue,
          'Saved on phone · waiting to sync',
          scheme.outline,
        ),
      SyncStatus.failed => (
          Icons.cloud_off,
          'Not synced · ${visit.lastError ?? 'error'} · '
              'retry ${visit.attempts + 1}'
              '${visit.nextAttemptAt == null ? '' : ' at ${_hms(visit.nextAttemptAt!)}'}',
          scheme.error,
        ),
    };
    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }

  static String _hms(DateTime t) =>
      '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';
  static String _two(int n) => n.toString().padLeft(2, '0');
}
