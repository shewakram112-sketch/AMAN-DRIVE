import 'package:aman_drive_admin/main.dart';
import 'package:aman_drive_admin/records_screen.dart';
import 'package:aman_drive_admin/admin_driver_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('Small screen sign-in and management pages', (t) async {
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final client = MockClient(
      (r) async => http.Response(
        r.url.path == '/health'
            ? '{"status":"ok"}'
            : '{"items":[{"id":18,"title":"Trip record","status":"Open"}]}',
        200,
      ),
    );
    await t.pumpWidget(AmanDriveAdminApp(client: client));
    await t.pumpAndSettle();
    expect(find.text('Admin sign-in'), findsOneWidget);
    final api = AdminDriverApi('test', client: client);
    for (final scope in ['customer', 'vehicle', 'driver', 'ride', 'help']) {
      await t.pumpWidget(
        MaterialApp(
          home: RecordsScreen(
            key: ValueKey(scope),
            api: api,
            scope: scope,
            title: scope,
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('#18 · Trip record'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: scope);
    }
  });
}
