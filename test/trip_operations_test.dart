import 'package:aman_drive/driver_commission_screen.dart';
import 'package:aman_drive/ride_api.dart';
import 'package:aman_drive/ride_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class Trips extends RideApi {
  Trips() : super('test');
  String? issue;
  @override
  Future<void> requestHelp(int id, String message) async {
    expect(id, 11);
    issue = message;
  }

  @override
  Future<
    ({
      List<Map<String, dynamic>> entries,
      int? nextBeforeId,
      Map<String, dynamic>? balance,
    })
  >
  driverCommission({int? beforeId}) async => (
    entries: <Map<String, dynamic>>[],
    nextBeforeId: null,
    balance: <String, dynamic>{
      'today_net': 90000,
      'week_net': 180000,
      'month_net': 230000,
      'today_count': 1,
      'unpaid_paisa': 10000,
      'rating': 4.5,
    },
  );
  bool confirmed = false;
  @override
  Future<Map<String, dynamic>> getRide(int id) async => {
    'status': 'accepted',
    'help': [
      if (issue != null) {'message': issue},
    ],
    'pickup': 'North',
    'dropoff': 'East',
    'negotiated': false,
    'direct_paisa': 125000,
    'direct_confirmed': confirmed,
    'driver_info': {'name': 'Assigned driver', 'plate': 'AB-12'},
    'driver_location': {
      'latitude': 24.87,
      'longitude': 67.08,
      'updated': '2026-12-01T10:00:00Z',
    },
  };
  @override
  Future<void> tripAction(
    int id,
    String action, {
    int? amount,
    int? stars,
  }) async {
    expect(action, 'confirm');
    expect(amount, 125000);
    confirmed = true;
  }
}

void main() {
  testWidgets('Driver sees earnings after commission', (t) async {
    await t.pumpWidget(MaterialApp(home: DriverCommissionScreen(api: Trips())));
    await t.pumpAndSettle();
    expect(find.text('PKR 900.00'), findsOneWidget);
    expect(find.text('Last 7 days: PKR 1800.00'), findsOneWidget);
  });
  testWidgets('Customer submits a private trip issue', (t) async {
    final api = Trips();
    await t.pumpWidget(
      MaterialApp(home: RideDetailScreen(api: api, rideId: 11, driver: false)),
    );
    await t.pumpAndSettle();
    for (final label in ['Trip support', 'Ask for help']) {
      await t.ensureVisible(find.text(label));
      await t.pumpAndSettle();
      await t.tap(find.text(label));
      await t.pumpAndSettle();
    }
    await t.enterText(find.byType(TextFormField), 'Lost bag');
    await t.tap(find.text('Send'));
    await t.pumpAndSettle();
    expect(api.issue, 'Lost bag');
    expect(find.text('Ask for help'), findsNothing);
  });
  testWidgets('Customer sees vehicle and confirms exact direct fare', (
    tester,
  ) async {
    final api = Trips();
    await tester.pumpWidget(
      MaterialApp(home: RideDetailScreen(api: api, rideId: 11, driver: false)),
    );
    await tester.pumpAndSettle();
    expect(find.text('AB-12'), findsOneWidget);
    expect(find.text('Driver location'), findsOneWidget);
    await tester.ensureVisible(find.text('Confirm fare'));
    await tester.tap(find.text('Confirm fare'));
    await tester.pumpAndSettle();
    expect(api.confirmed, isTrue);
    expect(find.text('Confirmed fare'), findsOneWidget);
  });
}
