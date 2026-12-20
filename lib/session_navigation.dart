import 'package:flutter/material.dart';

import 'driver_application_screen.dart';
import 'main.dart';
import 'ride_api.dart';
import 'ride_screen.dart';
import 'sessions.dart';

void openAccount(
  BuildContext context,
  AccountRole role,
  String token,
  Account account,
) {
  final driver = role == AccountRole.driver;
  Navigator.of(context).pushAndRemoveUntil<void>(
    MaterialPageRoute(
      builder: (_) => driver && !account.approved
          ? DriverApplicationScreen(accessToken: token)
          : RideScreen(api: RideApi(token), driver: driver, account: account),
    ),
    (_) => false,
  );
}

Future<void> returnToWelcome(
  BuildContext context, {
  AccountRole? logout,
}) async {
  try {
    bool revoked = true;
    if (logout == null) {
      await Sessions.leave();
    } else {
      revoked = await Sessions.logout(logout);
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    if (!revoked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Signed out on this device. Server sign-out could not be confirmed.',
          ),
        ),
      );
    }
    Navigator.of(context).pushAndRemoveUntil<void>(
      MaterialPageRoute(builder: (_) => const WelcomeScreen()),
      (_) => false,
    );
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not update secure storage. Please retry.'),
        ),
      );
    }
  }
}
