import 'dart:convert';

import 'package:aman_drive/customer_profile.dart';
import 'package:aman_drive/driver_background.dart';
import 'package:aman_drive/main.dart';
import 'package:aman_drive/otp_screen.dart';
import 'package:aman_drive/ride_api.dart';
import 'package:aman_drive/ride_screen.dart';
import 'package:aman_drive/sessions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const customer = AccountRole.customer;
const driver = AccountRole.driver;
const account = (id: 5, phone: '+923000000000', approved: false);

http.Response me({List<String> roles = const ['customer'], String? approval}) =>
    http.Response(
      jsonEncode({
        'roles': roles,
        'user_id': account.id,
        'phone': account.phone,
        'driver_approval': approval,
      }),
      200,
    );

class _Trips extends RideApi {
  const _Trips() : super('customer-token');
  @override
  Future<Map<String, dynamic>> profile(String role) async => {
    'configured': true,
    'name': 'Existing customer',
    'alerts': true,
  };
  @override
  Future<void> saveProfile(String role, Map<String, Object?> values) async {
    expect(role, 'customer');
    expect(values['name'], 'Test name');
    expect(values['vehicle'], 'bike');
  }

  @override
  Future<List<Map<String, dynamic>>> list({required bool driver}) async => [
    for (final status in ['in_progress', 'completed', 'cancelled'])
      {'id': 3, 'status': status, 'pickup': status, 'dropoff': 'End'},
    {
      'id': 4,
      'status': 'requested',
      'fare_state': 'expired',
      'pickup': 'Expired',
      'dropoff': 'End',
    },
  ];
  @override
  Future<List<Map<String, dynamic>>> listAssigned() async => [];
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test(
    'Switching roles preserves both tokens. Logout removes only one.',
    () async {
      await Sessions.save(customer, 'customer-token');
      await Sessions.save(driver, 'driver-token');
      expect(await Sessions.active(), driver);
      await Sessions.leave();
      expect(await Sessions.active(), isNull);
      for (final role in AccountRole.values) {
        final saved = await Sessions.restore(
          role,
          client: MockClient((request) async {
            expect(request.url.path, '/auth/me');
            expect(
              request.headers['Authorization'],
              'Bearer ${role.name}-token',
            );
            return me(roles: ['driver', 'customer'], approval: 'pending');
          }),
        );
        expect(saved!.account.approved, isFalse);
      }
      await Sessions.select(customer);
      expect(
        await Sessions.logout(
          customer,
          client: MockClient((req) async {
            expect(req.method, 'POST');
            expect(req.url.path, '/auth/logout');
            expect(req.headers['Authorization'], 'Bearer customer-token');
            return http.Response('', 204);
          }),
        ),
        isTrue,
      );
      expect(await Sessions.active(), isNull);
      expect(await Sessions.restore(customer), isNull);
      expect(
        (await Sessions.restore(
          driver,
          client: MockClient(
            (_) async => me(roles: ['driver'], approval: 'approved'),
          ),
        ))!.account.approved,
        isTrue,
      );
    },
  );

  for (final code in [401, 403, 200]) {
    test('Expired, revoked or wrong role clears session ($code)', () async {
      await Sessions.save(driver, 'driver-token');
      expect(
        await Sessions.restore(
          driver,
          client: MockClient(
            (_) async => code == 200 ? me() : http.Response('', code),
          ),
        ),
        isNull,
      );
      expect(await Sessions.active(), isNull);
      expect(await Sessions.restore(driver), isNull);
    });
  }

  test('Server failure preserves saved login for retry', () async {
    await Sessions.save(customer, 'customer-token');
    await expectLater(
      Sessions.restore(
        customer,
        client: MockClient((_) async => http.Response('', 503)),
      ),
      throwsException,
    );
    expect(
      (await Sessions.restore(
        customer,
        client: MockClient((_) async => me()),
      ))!.token,
      'customer-token',
    );
  });

  testWidgets(
    'Customer can see current trips, history, help and private settings',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(
          home: RideScreen(api: _Trips(), driver: false, account: account),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('in_progress → End'), findsOneWidget);
      expect(find.text('completed → End'), findsNothing);
      await tester.tap(find.text('Trips'));
      await tester.pumpAndSettle();
      expect(find.text('Booking history'), findsOneWidget);
      expect(find.text('completed → End'), findsOneWidget);
      expect(find.text('cancelled → End'), findsOneWidget);
      expect(find.text('Fare offers expired'), findsOneWidget);
      await tester.tap(find.text('Help'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Where is my ride?'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Open Trips'), findsOneWidget);
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(find.text(account.phone), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Test name');
      await tester.tap(find.text('Ask each time'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bike').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save settings'));
      await tester.pumpAndSettle();
      final saved = await CustomerPreferences.load(account.id);
      expect(saved.name, 'Test name');
      expect(saved.vehicle, 'bike');
      expect((await CustomerPreferences.load(6)).name, isEmpty);
    },
  );

  for (final role in AccountRole.values) {
    testWidgets('Logout clears ${role.name} login and navigation history', (
      tester,
    ) async {
      await Sessions.save(role, 'token');
      await tester.pumpWidget(
        MaterialApp(
          home: RideScreen(api: const _Trips(), driver: role == driver),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Account options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();
      expect(await Sessions.active(), isNull);
      expect(await Sessions.restore(role), isNull);
      expect(find.byType(WelcomeScreen), findsOneWidget);
      expect(
        Navigator.canPop(tester.element(find.byType(WelcomeScreen))),
        isFalse,
      );
    });
  }

  testWidgets('Customer must enter a name but can skip picture and email', (
    tester,
  ) async {
    final writes = <Map<String, dynamic>>[];
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          const MaterialApp(
            home: RideScreen(
              api: RideApi('customer-token'),
              driver: false,
              account: account,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Book a ride'), findsNothing);
        expect(find.text(account.phone), findsOneWidget);
        final submit = find.text('Continue without a picture');
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(find.text('Enter your full name.'), findsOneWidget);
        expect(writes, isEmpty);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, 'Customer Name');
        await tester.ensureVisible(submit);
        await tester.pumpAndSettle();
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(writes.single['name'], 'Customer Name');
        expect(writes.single.containsKey('picture'), isFalse);
        expect(find.text('Customer Name'), findsOneWidget);
        expect(find.text('Book a ride'), findsOneWidget);
      },
      () => MockClient((request) async {
        if (request.method == 'POST') {
          writes.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response('', 204);
        }
        if (request.url.path == '/auth/profile/customer') {
          return http.Response(
            '{"needs_registration":true,"name":"","alerts":true}',
            200,
          );
        }
        return http.Response('[]', 200);
      }),
    );
  });

  testWidgets('OTP once, then cold start validates token without another OTP', (
    tester,
  ) async {
    final paths = <String>[];
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          const MaterialApp(
            home: OtpScreen(phone: '+923000000000', role: 'customer'),
          ),
        );
        await tester.enterText(find.byType(TextFormField), '123456');
        await tester.tap(find.text('Verify code'));
        await tester.pumpAndSettle();
        expect(find.byType(RideScreen), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(const MyApp());
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.byType(RideScreen), findsOneWidget);
        expect(paths, [
          '/auth/verify-otp',
          '/auth/me',
          '/auth/profile/customer',
          '/rides/mine',
          '/auth/me',
          '/auth/profile/customer',
          '/rides/mine',
        ]);
      },
      () => MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path == '/auth/verify-otp') {
          return http.Response(
            '{"selected_role":"customer","access_token":"customer-token"}',
            200,
          );
        }
        expect(request.headers['Authorization'], 'Bearer customer-token');
        if (request.url.path == '/auth/profile/customer') {
          return http.Response(
            '{"name":"Registered customer","alerts":true,"needs_registration":false}',
            200,
          );
        }
        return request.url.path == '/auth/me' ? me() : http.Response('[]', 200);
      }),
    );
  });

  for (final approval in ['approved', 'pending']) {
    testWidgets('Cold start checks driver approval: $approval', (tester) async {
      await Sessions.save(customer, 'customer-token');
      await Sessions.save(driver, 'driver-token');
      final paths = <String>[];
      await http.runWithClient(
        () async {
          await tester.pumpWidget(const MyApp());
          await tester.pump(const Duration(seconds: 1));
          await tester.pumpAndSettle();
          if (approval == 'approved') {
            expect(find.text('Driver rides'), findsOneWidget);
            expect(paths, [
              '/auth/me',
              '/auth/profile/driver',
              '/rides/assigned',
            ]);
          } else {
            expect(
              find.text('Application submitted. Awaiting manual review.'),
              findsOneWidget,
            );
            expect(paths, ['/auth/me', '/driver/application']);
          }
        },
        () => MockClient((request) async {
          paths.add(request.url.path);
          expect(request.headers['Authorization'], 'Bearer driver-token');
          return switch (request.url.path) {
            '/auth/me' => me(roles: ['driver', 'customer'], approval: approval),
            '/auth/profile/driver' => http.Response('{"alerts":true}', 200),
            '/driver/application' => http.Response('{"status":"pending"}', 200),
            _ => http.Response('[]', 200),
          };
        }),
      );
    });
  }

  testWidgets('Driver sees new ride and can decline without accepting', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final api = _Dispatch();
    await tester.pumpWidget(
      MaterialApp(home: RideScreen(api: api, driver: true)),
    );
    await tester.pumpAndSettle();
    expect(find.text('No available rides.'), findsOneWidget);
    await tester.tap(find.text('Offline'));
    await tester.pumpAndSettle();
    expect(api.online, isTrue);
    api.open = true;
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(find.text('New ride available'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Decline ride'));
    await tester.tap(find.byTooltip('Decline ride'));
    await tester.pumpAndSettle();
    expect(api.open, isFalse);
    await tester.tap(find.text('Online'));
    await tester.pumpAndSettle();
    expect(api.online, isFalse);
    expect(find.text('No available rides.'), findsOneWidget);
  });

  testWidgets('Locking and resuming does not disconnect an online driver', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final api = _Dispatch();
    await tester.pumpWidget(
      MaterialApp(home: RideScreen(api: api, driver: true)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Offline'));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 65));
    expect(api.online, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Online'), findsOneWidget);
    await tester.tap(find.text('Online'));
    await tester.pumpAndSettle();
    expect(api.online, isFalse);
  });

  testWidgets(
    'Android tap opens only a current request and stops native tracking',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final messenger = tester.binding.defaultBinaryMessenger;
      DriverBackground.testEnabled = true;
      final calls = <String>[];
      var pending = 0;
      var running = false;
      messenger.setMockMethodCallHandler(DriverBackground.channel, (
        call,
      ) async {
        calls.add(call.method);
        switch (call.method) {
          case 'permission':
            return true;
          case 'start':
            running = true;
          case 'stop':
            running = false;
          case 'running':
            return running;
          case 'takeRide':
            final id = pending;
            pending = 0;
            return id;
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(DriverBackground.channel, null);
        DriverBackground.testEnabled = null;
      });
      final api = _Dispatch();
      await tester.pumpWidget(
        MaterialApp(home: RideScreen(api: api, driver: true)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Offline'));
      await tester.pumpAndSettle();
      expect(calls, isNot(contains('start')));
      await tester.tap(find.text('Go online'));
      await tester.pumpAndSettle();
      expect(calls, containsAllInOrder(['permission', 'start']));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 70));
      expect(calls, isNot(contains('stop')));
      api.open = true;
      pending = 42;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text('Start → End'), findsOneWidget);
      await tester.tap(find.byTooltip('Decline ride'));
      await tester.pumpAndSettle();
      expect(api.open, isFalse);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      pending = 42;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.textContaining('Ride unavailable'), findsOneWidget);
      await tester.tap(find.text('Online'));
      await tester.pumpAndSettle();
      expect(running, isFalse);
    },
  );

  testWidgets('Driver settings disable foreground alerts', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final api = _Dispatch()..alerts = false;
    await tester.pumpWidget(
      MaterialApp(home: RideScreen(api: api, driver: true)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Offline'));
    await tester.pumpAndSettle();
    expect(api.online, isTrue);
    api.open = true;
    await tester.pump(const Duration(seconds: 30));
    expect(api.reads, greaterThan(1));
    expect(find.text('New ride available'), findsNothing);
  });

  test('Phone change uses the verified session and sends both codes only on confirmation', () async {
    final paths = <String>[];
    await http.runWithClient(
      () async {
        const api = RideApi('token');
        await api.changePhone(account.phone);
        await api.changePhone(
          account.phone,
          oldCode: '123456',
          newCode: '234567',
        );
      },
      () => MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer token');
        paths.add(request.url.path);
        final data = jsonDecode(request.body);
        expect(data['phone'], account.phone);
        if (request.url.path.endsWith('/request')) {
          expect(data.length, 1);
          return http.Response('{}', 200);
        }
        expect(data['old_code'], '123456');
        expect(data['new_code'], '234567');
        return http.Response('', 204);
      }),
    );
    expect(paths, ['/auth/phone/request', '/auth/phone/confirm']);
  });
}

class _Dispatch extends _Trips {
  bool online = false;
  @override
  Future<void> setOnline(bool value) async => online = value;

  bool open = false;
  int reads = 0;
  bool alerts = true;
  @override
  Future<Map<String, dynamic>> profile(String role) async => {'alerts': alerts};
  @override
  Future<List<Map<String, dynamic>>> list({required bool driver}) async {
    reads++;
    return [
      if (open)
        {'id': 42, 'pickup': 'Start', 'dropoff': 'End', 'status': 'requested'},
    ];
  }

  @override
  Future<void> decline(int id) async {
    expect(id, 42);
    open = false;
  }
}
