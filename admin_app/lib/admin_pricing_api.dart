import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_config.dart';

class AdminPricingApi {
  const AdminPricingApi(this.token, {this.client});

  final String token;
  final http.Client? client;

  Future<Map<String, dynamic>> dailyDriverReport({DateTime? day}) async {
    final query = day == null
        ? ''
        : '?day=${day.toIso8601String().split('T').first}';
    return await _send('/admin/pricing/daily-driver-report$query')
        as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> overdueDriverCommission() async =>
      await _send('/admin/pricing/overdue-driver-commission')
          as Map<String, dynamic>;

  Future<List<Map<String, dynamic>>> unpaidDriverCommission(
    int driverId,
  ) async {
    final result = await _send(
      '/admin/pricing/drivers/$driverId/unpaid-commission',
    ) as Map<String, dynamic>;
    return (result['entries'] as List).cast<Map<String, dynamic>>();
  }

  Future<void> recordDriverCommissionPayment(int driverId, int entryId) async {
    await _send(
      '/admin/pricing/drivers/$driverId/commission/$entryId/record-payment',
      body: const {},
    );
  }

  Future<Map<String, dynamic>?> pricingRule(
    String mode,
    String vehicle, {
    Map<String, Object?>? update,
  }) async {
    final result = await _send(
      '/admin/pricing/fare-rules/$mode/$vehicle',
      body: update,
    ) as Map<String, dynamic>;
    return result['rule'] as Map<String, dynamic>?;
  }

  Future<List<Map<String, dynamic>>> returnRules(String vehicle) async {
    final data = await _send(
      '/admin/pricing/return-rules/$vehicle',
    ) as Map<String, dynamic>;
    return (data['rules'] as List).cast<Map<String, dynamic>>();
  }

  Future<void> saveReturnRule(
    String vehicle,
    Map<String, Object?> update,
  ) async {
    await _send('/admin/pricing/return-rules/$vehicle', body: update);
  }

  Future<dynamic> _send(String path, {Map<String, Object?>? body}) async {
    final uri = adminApiUri(path);
    final headers = {'Authorization': 'Bearer $token'};
    final get = client?.get ?? http.get;
    final post = client?.post ?? http.post;
    final response =
        await (body == null
                ? get(uri, headers: headers)
                : post(
                    uri,
                    headers: {...headers, 'Content-Type': 'application/json'},
                    body: jsonEncode(body),
                  ))
            .timeout(const Duration(seconds: 15));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      String? detail;
      try {
        final data = jsonDecode(response.body);
        if (data is Map && data['detail'] is String) {
          detail = data['detail'] as String;
        }
      } on FormatException {
        // The server may return a non-JSON error page.
      }
      throw Exception(
        detail ?? 'Request failed (HTTP ${response.statusCode}).',
      );
    }
    return jsonDecode(response.body);
  }
}
