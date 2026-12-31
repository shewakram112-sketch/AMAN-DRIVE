import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'auth_api.dart';

class DriverBackground {
  static const channel = MethodChannel('aman/driver');
  @visibleForTesting
  static bool? testEnabled;
  static bool get enabled => testEnabled ?? (!kIsWeb && Platform.isAndroid);

  static Future<void> permission() async {
    if (await channel.invokeMethod<bool>('permission') != true) {
      throw Exception(
        'Allow notifications in Android settings to receive rides.',
      );
    }
  }

  static Future<void> start(String token, bool alerts) =>
      channel.invokeMethod<void>('start', {
        'token': token,
        'url': AuthApi.baseUrl,
        'alerts': alerts,
      });

  static Future<void> stop() => channel.invokeMethod<void>('stop');
  static Future<void> alerts(bool value) =>
      channel.invokeMethod<void>('alerts', value);
  static Future<bool> running(String token) async =>
      await channel.invokeMethod<bool>('running', {'token': token}) == true;
  static Future<int> takeRide() async =>
      await channel.invokeMethod<int>('takeRide') ?? 0;
}
