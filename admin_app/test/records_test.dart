import 'dart:convert';

import 'package:aman_drive_admin/admin_driver_api.dart';
import 'package:aman_drive_admin/records_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('Support can reply once', (tester) async {
    var changed = false;
    final api = AdminDriverApi(
      'review',
      client: MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer review');
        if (request.method == 'POST') {
          expect(request.url.path, '/admin/operations/help/81');
          expect(jsonDecode(request.body), {'reply': 'Driver request'});
          changed = true;
          return http.Response('{}', 200);
        }
        return http.Response(
          jsonEncode({
            'items': [
              {'id': 81, 'title': 'Bike', 'status': 'Open'},
            ],
          }),
          200,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: RecordsScreen(api: api, scope: 'help', title: 'Trip support'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('#81 · Bike'));
    await tester.pumpAndSettle();
    expect(find.text('Suspend access'), findsNothing);
    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reply').last);
    await tester.pumpAndSettle();
    expect(changed, isFalse);
    await tester.enterText(find.byType(TextFormField), 'Driver request');
    await tester.tap(find.text('Reply').last);
    await tester.pumpAndSettle();
    expect(changed, isTrue);
    expect(find.text('Answered'), findsOneWidget);
    expect(find.text('Reply'), findsNothing);
  });

  testWidgets('Vehicle search and access changes require a reason', (
    tester,
  ) async {
    var changed = false;
    final api = AdminDriverApi(
      'review',
      client: MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer review');
        if (request.method == 'POST') {
          expect(request.url.path, '/admin/operations/vehicle/81');
          expect(jsonDecode(request.body), {
            'blocked': true,
            'reason': 'Driver request',
          });
          changed = true;
          return http.Response('{}', 200);
        }
        return http.Response(
          jsonEncode({
            'items': [
              {'id': 81, 'title': 'Bike', 'blocked': false},
            ],
          }),
          200,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: RecordsScreen(api: api, scope: 'vehicle', title: 'Vehicles'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('#81 · Bike'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Suspend access'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Suspend'));
    await tester.pumpAndSettle();
    expect(changed, isFalse);
    await tester.enterText(find.byType(TextFormField), 'Driver request');
    await tester.tap(find.text('Suspend'));
    await tester.pumpAndSettle();
    expect(changed, isTrue);
    expect(find.text('Restore access'), findsOneWidget);
  });
}
