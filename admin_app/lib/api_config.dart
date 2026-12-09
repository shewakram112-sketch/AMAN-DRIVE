const _apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://aman-drive-cael.onrender.com',
);

Uri adminApiUri(String path) {
  final base = _apiBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
  final uri = Uri.parse('$base$path');
  if (uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
    throw StateError('Admin sign-in requires an HTTPS server address.');
  }
  return uri;
}
