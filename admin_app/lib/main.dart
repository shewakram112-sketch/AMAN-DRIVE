import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import 'admin_sign_in_screen.dart';

void main() => runApp(const AmanDriveAdminApp());

class AmanDriveAdminApp extends StatelessWidget {
  const AmanDriveAdminApp({super.key, this.client});

  final http.Client? client;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'AMAN DRIVE ADMIN',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF087F5B)),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    ),
    home: AdminSignInScreen(client: client),
  );
}
