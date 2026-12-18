import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'data/photo_store.dart';
import 'data/visit_repository.dart';
import 'sync/fake_visit_api.dart';
import 'sync/network_monitor.dart';
import 'sync/sync_service.dart';
import 'ui/today_screen.dart';
import 'visits_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final repository = await SqfliteVisitRepository.open();
  final photos = await PhotoStore.open();
  final network = NetworkMonitor();
  await network.start();

  final api = FakeVisitApi(isOnline: () => network.isOnline);
  final sync = SyncService(repository: repository, api: api);
  final controller = VisitsController(
    repository: repository,
    sync: sync,
    photos: photos,
  );
  network.onBackOnline = () => sync.sync(force: true);

  await controller.init();
  runApp(FieldVisitsApp(controller: controller, network: network, api: api));
  unawaited(sync.start());
}

class FieldVisitsApp extends StatelessWidget {
  const FieldVisitsApp({
    super.key,
    required this.controller,
    required this.network,
    this.api,
  });

  final VisitsController controller;
  final NetworkMonitor network;
  final FakeVisitApi? api;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Field Visits',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF1B6E5A),
        useMaterial3: true,
      ),
      home: TodayScreen(controller: controller, network: network, api: api),
    );
  }
}
