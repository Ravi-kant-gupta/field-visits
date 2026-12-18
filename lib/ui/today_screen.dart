import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/visit.dart';
import '../sync/fake_visit_api.dart';
import '../sync/network_monitor.dart';
import '../visits_controller.dart';
import 'log_visit_screen.dart';
import 'sync_badge.dart';

class TodayScreen extends StatefulWidget {
  const TodayScreen({
    super.key,
    required this.controller,
    required this.network,
    this.api,
  });

  final VisitsController controller;
  final NetworkMonitor network;
  final FakeVisitApi? api;

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Coming back to the app: the day may have rolled over, and the network
    // may be back.
    _lifecycle = AppLifecycleListener(onResume: () {
      widget.controller.reload();
      widget.controller.syncNow();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _openForm() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => LogVisitScreen(controller: widget.controller),
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Visit saved on this phone. It will sync when it can.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.controller, widget.network]),
      builder: (context, _) {
        final c = widget.controller;
        return Scaffold(
          appBar: AppBar(
            title: const Text("Today's visits"),
            actions: [
              IconButton(
                tooltip: 'Network & fake server',
                icon: Icon(widget.network.isOnline
                    ? Icons.signal_cellular_alt
                    : Icons.signal_cellular_off),
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  builder: (_) => _NetworkSheet(
                      network: widget.network, api: widget.api),
                ),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _openForm,
            icon: const Icon(Icons.add),
            label: const Text('Log visit'),
          ),
          body: Column(
            children: [
              _SyncBanner(
                unsynced: c.unsyncedCount,
                fromEarlierDays: c.unsyncedFromEarlierDays,
                online: widget.network.isOnline,
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: c.syncNow,
                  child: !c.loaded
                      ? const Center(child: CircularProgressIndicator())
                      : c.today.isEmpty
                          ? const _EmptyState()
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                              itemCount: c.today.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (_, i) => _VisitCard(
                                visit: c.today[i],
                                photo: c.today[i].photoFile == null
                                    ? null
                                    : c.photos?.fileFor(c.today[i].photoFile!),
                              ),
                            ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SyncBanner extends StatelessWidget {
  const _SyncBanner({
    required this.unsynced,
    required this.fromEarlierDays,
    required this.online,
  });

  final int unsynced;
  final int fromEarlierDays;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final allSynced = unsynced == 0;
    final String text;
    if (allSynced) {
      text = 'Everything is synced';
    } else {
      final earlier =
          fromEarlierDays > 0 ? ' ($fromEarlierDays from earlier days)' : '';
      text = '$unsynced waiting to sync$earlier'
          '${online ? '' : ' · no signal, saved on phone'}';
    }
    return Material(
      color: allSynced ? scheme.secondaryContainer : scheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Icon(
              allSynced ? Icons.cloud_done_outlined : Icons.cloud_upload_outlined,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    // ListView so pull-to-refresh still works on an empty list.
    return ListView(
      children: const [
        SizedBox(height: 120),
        Icon(Icons.storefront_outlined, size: 56),
        SizedBox(height: 12),
        Center(child: Text('No visits logged today')),
      ],
    );
  }
}

class _VisitCard extends StatelessWidget {
  const _VisitCard({required this.visit, this.photo});

  final Visit visit;
  final File? photo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final time = TimeOfDay.fromDateTime(visit.createdAt).format(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (photo != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(
                  photo!,
                  width: 56,
                  height: 56,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      const SizedBox(width: 56, height: 56),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(visit.shopName,
                            style: theme.textTheme.titleMedium),
                      ),
                      Text(time, style: theme.textTheme.bodySmall),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(visit.outcome.label,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: theme.colorScheme.primary)),
                  if (visit.note.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(visit.note,
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                  const SizedBox(height: 8),
                  SyncBadge(visit: visit),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NetworkSheet extends StatelessWidget {
  const _NetworkSheet({required this.network, this.api});

  final NetworkMonitor network;
  final FakeVisitApi? api;

  @override
  Widget build(BuildContext context) {
    final api = this.api;
    return ListenableBuilder(
      listenable: Listenable.merge([network, ?api]),
      builder: (context, _) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Network & fake server',
                  style: Theme.of(context).textTheme.titleLarge),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Simulate no signal'),
                subtitle: const Text('Every upload fails until switched off'),
                value: network.simulateOffline,
                onChanged: (v) => network.simulateOffline = v,
              ),
              if (api != null) ...[
                Text('Server failure rate: ${(api.failureRate * 100).round()}%'),
                Slider(
                  value: api.failureRate,
                  divisions: 10,
                  label: '${(api.failureRate * 100).round()}%',
                  onChanged: (v) => api.failureRate = v,
                ),
                Text(
                  'Server holds ${api.storedCount} visits · '
                  '${api.duplicatesIgnored} duplicate uploads ignored',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
