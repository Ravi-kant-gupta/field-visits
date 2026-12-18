import 'package:field_visits/main.dart';
import 'package:field_visits/sync/network_monitor.dart';
import 'package:field_visits/sync/sync_service.dart';
import 'package:field_visits/visits_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/fakes.dart';

void main() {
  testWidgets('log a visit: validates, saves, shows it with sync status',
      (tester) async {
    final repo = InMemoryVisitRepository();
    final api = ScriptedApi()..script.add(Reply.fail);
    final sync = SyncService(repository: repo, api: api);
    final controller = VisitsController(repository: repo, sync: sync);
    await controller.init();

    await tester.pumpWidget(
        FieldVisitsApp(controller: controller, network: NetworkMonitor()));
    expect(find.text('No visits logged today'), findsOneWidget);

    await tester.tap(find.text('Log visit'));
    await tester.pumpAndSettle();

    // Empty form is rejected.
    await tester.tap(find.text('Save visit'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the shop name'), findsOneWidget);
    expect(find.text('Pick an outcome'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('shopName')), 'Sharma General Store');
    await tester.tap(find.text('Follow-up needed'));
    await tester.enterText(find.byKey(const Key('note')), 'Owner back Monday');
    await tester.tap(find.text('Save visit'));
    await tester.pumpAndSettle();

    // Back on today's list; first upload failed, so it's queued for retry.
    expect(find.text("Today's visits"), findsOneWidget);
    expect(find.text('Sharma General Store'), findsOneWidget);
    expect(find.textContaining('Not synced'), findsOneWidget);
    expect(find.text('1 waiting to sync'), findsOneWidget);
    expect(repo.rows.values.single.shopName, 'Sharma General Store');

    // Pull to refresh forces a retry, which succeeds.
    await tester.fling(find.text('Sharma General Store'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.textContaining('Synced'), findsOneWidget);
    expect(find.text('Everything is synced'), findsOneWidget);

    sync.dispose();
  });
}
