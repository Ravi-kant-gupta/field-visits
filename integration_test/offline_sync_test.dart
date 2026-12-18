import 'package:field_visits/data/photo_store.dart';
import 'package:field_visits/data/visit_repository.dart';
import 'package:field_visits/main.dart';
import 'package:field_visits/sync/fake_visit_api.dart';
import 'package:field_visits/sync/network_monitor.dart';
import 'package:field_visits/sync/sync_service.dart';
import 'package:field_visits/visits_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Runs the real app (real SQLite, real plugins) on a simulator or device and
/// walks the whole offline story:
///
///   no signal -> log two visits -> app restarts -> visits are still there
///   -> signal comes back -> both sync on their own.
///
/// Run with `flutter test integration_test -d <device id>`.
///
/// The demo video in the README is a recording of this test.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'visits logged with no signal survive a restart and sync when it returns',
      (tester) async {
    // Own database file, so the test never touches real data on the device.
    final dbPath = p.join(await getDatabasesPath(), 'integration_test.db');
    await deleteDatabase(dbPath);

    final network = NetworkMonitor();
    await network.start();
    // No random server errors here: this test is about the network dropping.
    final api = FakeVisitApi(isOnline: () => network.isOnline, failureRate: 0);
    final photos = await PhotoStore.open();

    late SqfliteVisitRepository repo;
    late SyncService sync;
    late VisitsController controller;

    // Same wiring as main(), pointed at the test database.
    Future<void> launchApp() async {
      repo = await SqfliteVisitRepository.open(path: dbPath);
      sync = SyncService(repository: repo, api: api);
      controller =
          VisitsController(repository: repo, sync: sync, photos: photos);
      network.onBackOnline = () => sync.sync(force: true);
      await controller.init();
      await tester.pumpWidget(
          FieldVisitsApp(controller: controller, network: network, api: api));
      await sync.start();
    }

    Future<void> killApp() async {
      sync.dispose();
      controller.dispose();
      await repo.close();
      await tester.pumpWidget(const SizedBox.shrink());
    }

    await launchApp();
    debugPrint('DEMO_START');
    await _pause(tester, 2500); // time for the screen recorder to start
    expect(find.text('No visits logged today'), findsOneWidget);

    // 1. Lose signal.
    await _setNoSignal(tester, true);
    expect(network.isOnline, isFalse);

    // 2. Log two visits while offline.
    await _logVisit(tester, 'Sharma General Store', 'Follow-up needed',
        'Owner back on Monday');
    await _waitFor(tester, find.textContaining('No network'));
    expect(find.text('1 waiting to sync · no signal, saved on phone'),
        findsOneWidget);

    await _logVisit(tester, 'Gupta Kirana', 'Order placed', '12 cases of tea');
    await _waitFor(tester, find.textContaining('No network'), count: 2);
    expect(find.text('2 waiting to sync · no signal, saved on phone'),
        findsOneWidget);
    expect(api.storedCount, 0, reason: 'nothing can reach the server');
    await _pause(tester, 1500);

    // 3. The app is killed and started again: visits come back from SQLite.
    await killApp();
    await _pause(tester, 1000);
    await launchApp();
    await _pause(tester, 1500);
    expect(find.text('Sharma General Store'), findsOneWidget);
    expect(find.text('Gupta Kirana'), findsOneWidget);
    expect(find.textContaining('2 waiting to sync'), findsOneWidget);

    // 4. Signal comes back: both visits sync without the user doing anything.
    await _setNoSignal(tester, false);
    await _waitFor(tester, find.text('Everything is synced'));
    expect(find.textContaining('Synced '), findsNWidgets(2));
    expect(api.storedCount, 2);
    await _pause(tester, 2500);

    await killApp();
    await deleteDatabase(dbPath);
  });
}

Future<void> _logVisit(
    WidgetTester tester, String shop, String outcome, String note) async {
  await tester.tap(find.text('Log visit'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('shopName')), shop);
  await _pause(tester, 400);
  await tester.tap(find.text(outcome));
  await _pause(tester, 400);
  await tester.enterText(find.byKey(const Key('note')), note);
  await _pause(tester, 600);
  await tester.ensureVisible(find.text('Save visit'));
  await tester.tap(find.text('Save visit'));
  await tester.pumpAndSettle();
  expect(find.text(shop), findsOneWidget);
}

Future<void> _setNoSignal(WidgetTester tester, bool on) async {
  await tester.tap(find.byTooltip('Network & fake server'));
  await tester.pumpAndSettle();
  await _pause(tester, 600);
  final toggle = find.byType(SwitchListTile);
  if (tester.widget<SwitchListTile>(toggle).value != on) {
    await tester.tap(toggle);
    await tester.pumpAndSettle();
  }
  await _pause(tester, 800);
  await tester.tapAt(const Offset(20, 120)); // close the sheet
  await tester.pumpAndSettle();
}

/// Waits in real time: uploads and retries run on real timers here.
Future<void> _waitFor(WidgetTester tester, Finder finder,
    {int count = 1, Duration timeout = const Duration(seconds: 20)}) async {
  final end = DateTime.now().add(timeout);
  while (finder.evaluate().length < count) {
    if (DateTime.now().isAfter(end)) {
      throw TestFailure('Timed out waiting for $count x $finder');
    }
    await _pause(tester, 100);
  }
}

Future<void> _pause(WidgetTester tester, int ms) async {
  await Future<void>.delayed(Duration(milliseconds: ms));
  await tester.pump();
}
