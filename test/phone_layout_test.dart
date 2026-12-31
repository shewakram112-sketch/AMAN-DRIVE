import 'package:aman_drive/main.dart';
import 'package:aman_drive/phone_screen.dart';
import 'package:aman_drive/privacy.dart';
import 'package:aman_drive/driver_commission_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'trip_operations_test.dart' show Trips;

void main() {
  for (final size in [const Size(320, 568), const Size(740, 360)]) {
    testWidgets('Mobile entry, privacy and earnings at $size', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      for (final screen in [
        const WelcomeScreen(),
        const PhoneScreen(role: 'Customer'),
        const PhoneScreen(role: 'Driver'),
        const PrivacyNotice(),
        DriverCommissionScreen(api: Trips()),
      ]) {
        await t.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: screen,
          ),
        );
        await t.pumpAndSettle();
        expect(find.byWidget(screen), findsOneWidget);
        expect(
          t.takeException(),
          isNull,
          reason: screen.runtimeType.toString(),
        );
        await t.pumpWidget(const SizedBox.shrink());
      }
    });
  }
}
