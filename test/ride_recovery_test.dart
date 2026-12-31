import 'package:aman_drive/ride_api.dart';
import 'package:aman_drive/ride_detail_screen.dart';
import 'package:aman_drive/ride_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class UnstableApi extends RideApi {
  UnstableApi() : super('test');
  int attempts = 0;
  @override
  Future<Map<String, dynamic>> getRide(int id) async {
    if (++attempts == 1) throw Exception('private error text');
    return {
      'id': id,
      'status': 'accepted',
      'pickup': 'Park',
      'dropoff': 'Station',
      'negotiated': false,
    };
  }

  @override
  Future<List<Map<String, dynamic>>> listAssigned() async => [
    {'id': 4, 'status': 'accepted', 'pickup': 'Park', 'dropoff': 'Station'},
  ];
  @override
  Future<Map<String, dynamic>> profile(String role) async => {'alerts': true};
}

void main() {
  testWidgets('Opening an assigned ride recovers after a failed request', (
    t,
  ) async {
    final api = UnstableApi();
    await t.pumpWidget(MaterialApp(home: RideScreen(api: api, driver: true)));
    await t.pumpAndSettle();
    await t.tap(find.text('Park → Station'));
    await t.pumpAndSettle();
    expect(find.byType(RideDetailScreen), findsOneWidget);
    expect(find.textContaining('private error text'), findsNothing);
    await t.tap(find.byTooltip('Try again'));
    await t.pumpAndSettle();
    expect(api.attempts, 2);
    expect(find.text('Station'), findsOneWidget);
  });
}
