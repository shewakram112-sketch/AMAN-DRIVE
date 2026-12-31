import 'dart:convert';

import 'package:aman_drive_admin/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response jsonResponse(Object data) => http.Response(
  jsonEncode(data),
  200,
  headers: {'content-type': 'application/json'},
);

Future<void> signIn(WidgetTester tester) async {
  await tester.pumpAndSettle();
  final fields = find.byType(TextFormField);
  expect(fields, findsNWidgets(2));
  await tester.enterText(fields.at(0), 'reviewer@example.test');
  await tester.enterText(fields.at(1), 'test-password');
  await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
  await tester.pumpAndSettle();
}

http.Client readyClient(Future<http.Response> Function(http.Request) login) =>
    MockClient((request) async {
      if (request.url.path == '/health') return jsonResponse({'status': 'ok'});
      return login(request);
    });

void main() {
  testWidgets('Password visibility is opt in and reversible', (tester) async {
    await tester.pumpWidget(
      AmanDriveAdminApp(
        client: readyClient((_) async => throw StateError('Unexpected login')),
      ),
    );
    await tester.pumpAndSettle();
    final password = find.byType(EditableText).last;
    expect(tester.widget<EditableText>(password).obscureText, isTrue);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(password).obscureText, isFalse);
    await tester.tap(find.byTooltip('Hide password'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(password).obscureText, isTrue);
  });
  testWidgets('connection retries never submit credentials', (tester) async {
    var checks = 0;
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/health');
      expect(request.body, isEmpty);
      if (++checks == 1) return http.Response('', 503);
      return jsonResponse({'status': 'ok'});
    });
    await tester.pumpWidget(AmanDriveAdminApp(client: client));
    await tester.pumpAndSettle();
    final button = find.widgetWithText(FilledButton, 'Sign in');
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    await tester.tap(find.textContaining('Retry connection'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    expect(checks, 2);
  });

  testWidgets('invalid credentials leave the administrator on sign-in', (
    tester,
  ) async {
    final client = readyClient((request) async {
      expect(request.url.path, '/admin/auth/login');
      expect(request.url.scheme, 'https');
      expect(
        (jsonDecode(request.body) as Map).keys,
        unorderedEquals(['email', 'password']),
      );
      return http.Response('', 401);
    });
    await tester.pumpWidget(AmanDriveAdminApp(client: client));
    await signIn(tester);
    expect(find.text('AMAN DRIVE ADMIN'), findsOneWidget);
    expect(find.textContaining('Check your email'), findsOneWidget);
    expect(find.text('Admin dashboard'), findsNothing);
  });

  testWidgets(
    'pricing permission shows pricing tools and sign-out revokes the session',
    (tester) async {
      final paths = <String>[];
      final client = readyClient((request) async {
        paths.add(request.url.path);
        if (request.url.path == '/admin/auth/login') {
          return jsonResponse({
            'access_token': 'pricing-session',
            'can_review_drivers': false,
            'can_manage_pricing': true,
          });
        }
        expect(request.headers['authorization'], 'Bearer pricing-session');
        expect(request.url.path, '/admin/auth/logout');
        expect(request.method, 'POST');
        return http.Response('', 204);
      });
      await tester.pumpWidget(AmanDriveAdminApp(client: client));
      await signIn(tester);
      expect(find.text('Manage fares'), findsOneWidget);
      expect(find.text('Daily driver report'), findsOneWidget);
      expect(find.text('Driver applications'), findsNothing);
      expect(find.text('Account deletion requests'), findsNothing);
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Admin sign-in'), findsOneWidget);
      expect(paths, ['/admin/auth/login', '/admin/auth/logout']);
    },
  );

  testWidgets(
    'reviewer can approve a submitted revision and access deletion queue',
    (tester) async {
      var approved = false;
      var deleted = false;
      final client = readyClient((request) async {
        if (request.url.path == '/admin/auth/login') {
          return jsonResponse({
            'access_token': 'reviewer-session',
            'can_review_drivers': true,
            'can_manage_pricing': false,
          });
        }
        expect(request.headers['authorization'], 'Bearer reviewer-session');
        switch (request.url.path) {
          case '/admin/drivers/applications':
            return jsonResponse([
              if (!approved) {'driver_user_id': 42, 'full_name': 'Test Driver'},
            ]);
          case '/admin/drivers/42/application':
            return jsonResponse({
              'details': {'full_name': 'Test Driver'},
              'uploaded_documents': ['selfie'],
              'status': 'pending',
              'revision': 3,
            });
          case '/admin/drivers/42/documents/selfie':
            return http.Response.bytes(
              base64Decode(
                'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jkSYAAAAASUVORK5CYII=',
              ),
              200,
              headers: {'content-type': 'image/png'},
            );
          case '/auth/admin/drivers/42/review':
            expect(request.method, 'POST');
            expect(jsonDecode(request.body), {
              'decision': 'approved',
              'reason': 'Documents match',
              'documents_reviewed': true,
              'expected_revision': 3,
            });
            approved = true;
            return jsonResponse({'driver_approval': 'approved'});
          case '/auth/admin/account-deletion-requests':
            return jsonResponse([
              {
                'user_id': 18,
                'requested_at': '2026-12-09T00:00:00Z',
                'has_active_ride': true,
              },
              if (!deleted)
                {
                  'user_id': 19,
                  'requested_at': '2026-12-09T00:00:00Z',
                  'has_active_ride': false,
                },
            ]);
          case '/auth/admin/account-deletion-requests/19/complete':
            expect(request.method, 'POST');
            deleted = true;
            return jsonResponse({'status': 'completed'});
          default:
            fail('Unexpected request ${request.url}');
        }
      });
      await tester.pumpWidget(AmanDriveAdminApp(client: client));
      await signIn(tester);
      expect(find.text('Manage fares'), findsNothing);
      await tester.tap(find.text('Account deletion requests'));
      await tester.pumpAndSettle();
      expect(find.text('Account #19'), findsOneWidget);
      expect(deleted, isFalse);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Driver applications'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Test Driver'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open document'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      final review = find.widgetWithText(FilledButton, 'Approve application');
      await tester.scrollUntilVisible(
        review,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.widget<FilledButton>(review).onPressed, isNull);
      await tester.enterText(find.byType(TextFormField), 'Documents match');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.tap(find.text('I reviewed the documents'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(review).onPressed, isNotNull);
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(approved, isTrue);
      expect(find.text('No pending applications.'), findsOneWidget);

      await tester.tap(find.byTooltip('Account deletion requests'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Active ride'), findsOneWidget);
      final deletion = find.widgetWithText(TextButton, 'Review deletion');
      expect(tester.widget<TextButton>(deletion.first).onPressed, isNull);
      await tester.tap(deletion.last);
      await tester.pumpAndSettle();
      expect(deleted, isFalse);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete account'));
      await tester.pumpAndSettle();
      expect(deleted, isTrue);
      expect(find.text('Account #19'), findsNothing);
    },
  );
}
