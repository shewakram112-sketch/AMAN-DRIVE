import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'api_config.dart';

enum AccountRole { customer, driver }

typedef Account = ({int id, String phone, bool approved});

class Sessions {
  static const storage = FlutterSecureStorage();
  static const scope = 'aman.v1.${ApiConfig.apiBaseUrl}';
  static const _active = '$scope.active';
  static String _key(AccountRole role) => '$scope.${role.name}';

  static Future<AccountRole?> active() async {
    final name = await storage.read(key: _active);
    return AccountRole.values.where((r) => r.name == name).firstOrNull;
  }

  static Future<void> select(AccountRole role) =>
      storage.write(key: _active, value: role.name);

  static Future<void> leave() => storage.delete(key: _active);

  static Future<bool> logout(AccountRole role, {http.Client? client}) async {
    final token = await storage.read(key: _key(role));
    await forget(role);
    if (token == null) return true;
    final base = ApiConfig.apiBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/auth/logout');
    final headers = {'Authorization': 'Bearer $token'};
    try {
      final response =
          await (client == null
                  ? http.post(uri, headers: headers)
                  : client.post(uri, headers: headers))
              .timeout(const Duration(seconds: 6));
      return response.statusCode == 204 || response.statusCode == 401;
    } catch (_) {
      return false;
    }
  }

  static Future<void> forget(AccountRole role) async {
    await storage.delete(key: _key(role));
    if (await active() == role) await leave();
  }

  static Future<void> save(AccountRole role, String token) async {
    await storage.write(key: _key(role), value: token);
    await select(role);
  }

  static Future<({String token, Account account})?> restore(
    AccountRole role, {
    http.Client? client,
  }) async {
    final token = await storage.read(key: _key(role));
    if (token == null || token.isEmpty) return null;
    final account = await validate(role, token, client: client);
    if (account == null) {
      await forget(role);
      return null;
    }
    return (token: token, account: account);
  }

  // Only a definitive rejection should discard a saved login.
  static Future<Account?> validate(
    AccountRole role,
    String token, {
    http.Client? client,
  }) async {
    final base = ApiConfig.apiBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/auth/me');
    if (uri.scheme != 'https' &&
        !const {'localhost', '127.0.0.1', '::1'}.contains(uri.host)) {
      throw const FormatException('Secure API address required.');
    }
    final headers = {'Authorization': 'Bearer $token'};
    final response =
        await (client == null
                ? http.get(uri, headers: headers)
                : client.get(uri, headers: headers))
            .timeout(const Duration(seconds: 30));
    if (response.statusCode == 401 || response.statusCode == 403) return null;
    if (response.statusCode != 200) throw Exception('Session check failed');
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (!(data['roles'] as List).contains(role.name)) return null;
    return (
      id: data['user_id'] as int,
      phone: data['phone'] as String,
      approved: data['driver_approval'] == 'approved',
    );
  }
}
