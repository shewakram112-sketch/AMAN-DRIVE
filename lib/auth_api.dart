import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api_config.dart';

class AuthApi {
  static const baseUrl = ApiConfig.apiBaseUrl;
  static const _requestTimeout = Duration(seconds: 90);

  static const devLoginEnabled =
      kDebugMode && bool.fromEnvironment('ENABLE_DEV_LOGIN');
  static const _explicitBaseUrl = String.fromEnvironment('API_BASE_URL');

  static bool isLocalTestUrl(Uri uri) =>
      devLoginEnabled &&
      uri.scheme == 'http' &&
      const {'localhost', '127.0.0.1', '10.0.2.2', '::1'}.contains(uri.host);

  static Future<Map<String, dynamic>> devLogin(
    String key, {
    String? role,
  }) async {
    if (!devLoginEnabled) throw StateError('Test sign-in is disabled.');
    if (_explicitBaseUrl.trim().isEmpty) {
      throw StateError('Set API_BASE_URL to your test backend.');
    }
    final path = role == null ? 'admin/auth/dev-login' : 'auth/dev-login';
    final base = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/$path');
    if ((!isLocalTestUrl(uri) && uri.scheme != 'https') ||
        uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      throw StateError('Use a local test server or HTTPS.');
    }
    final response = await http
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'key': key, if (role != null) 'role': role}),
        )
        .timeout(_requestTimeout);
    if (response.statusCode != 200) {
      throw Exception('Test sign-in failed. Check the test server and key.');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  static String _normalizePhone(String input) {
    final phone = input.trim().replaceAll(RegExp(r'[\s()-]'), '');
    if (phone.startsWith('03')) return '+92${phone.substring(1)}';
    if (phone.startsWith('923')) return '+$phone';
    return phone;
  }

  static Future<Map<String, dynamic>> requestOtp(String input) async {
    final phone = _normalizePhone(input);

    if (baseUrl.isEmpty) {
      throw Exception('API_BASE_URL is missing');
    }

    final response = await http
        .post(
          Uri.parse(
            '${baseUrl.replaceAll(RegExp(r'/$'), '')}/auth/request-otp',
          ),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'phone': phone}),
        )
        .timeout(_requestTimeout);

    final data = jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        data is Map ? data['detail'].toString() : 'Request failed',
      );
    }
    return Map<String, dynamic>.from(data as Map);
  }

  static Future<Map<String, dynamic>> verifyOtp(
    String input,
    String code,
    String role,
  ) async {
    final phone = _normalizePhone(input);
    if (baseUrl.isEmpty) {
      throw Exception('API_BASE_URL is missing');
    }

    final response = await http
        .post(
          Uri.parse('${baseUrl.replaceAll(RegExp(r'/$'), '')}/auth/verify-otp'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'phone': phone,
            'code': code.trim(),
            'role': role.trim().toLowerCase(),
          }),
        )
        .timeout(_requestTimeout);

    final data = jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        data is Map ? data['detail'].toString() : 'Verification failed',
      );
    }
    return Map<String, dynamic>.from(data as Map);
  }
}
