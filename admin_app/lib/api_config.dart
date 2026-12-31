import 'package:flutter/foundation.dart' show kDebugMode;

const _apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://aman-drive-uiek.onrender.com',
);

Uri adminApiUri(String path) {
  final base = _apiBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
  final uri = Uri.parse('$base$path');
  final usb =
      kDebugMode &&
      const bool.fromEnvironment('AMAN_USB') &&
      base == 'http://127.0.0.1:18765' &&
      uri.origin == base;
  if ((!usb && uri.scheme != 'https') ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    throw StateError('Admin sign-in requires an HTTPS server address.');
  }
  return uri;
}
