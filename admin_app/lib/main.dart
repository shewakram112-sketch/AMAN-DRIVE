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
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xffdae8e1)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: Color(0xff087f5b),
      ),

      scaffoldBackgroundColor: const Color(0xfff4f8f6),
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        backgroundColor: Colors.white,
        foregroundColor: Color(0xff104536),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    ),
    home: AdminSignInScreen(client: client),
  );
}
