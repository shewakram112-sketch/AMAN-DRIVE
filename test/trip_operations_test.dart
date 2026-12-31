import 'package:aman_drive/ride_api.dart';
import 'package:aman_drive/ride_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class Trips extends RideApi {
  Trips() : super('test');
  bool confirmed = false;
  @override
  Future<Map<String, dynamic>> getRide(int id) async => {
    'status': 'accepted',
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
