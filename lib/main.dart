import 'dart:async';

import 'phone_screen.dart';
import 'sessions.dart';
import 'session_navigation.dart';

import 'package:flutter/material.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AMAN DRIVE',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF087F5B)),
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: Colors.white,
          indicatorColor: Color(0xffc8f3df),
          elevation: 0,
        ),
        dividerTheme: const DividerThemeData(
          color: Color(0xffdbeae3),
          thickness: 1,
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(60, 46),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        textTheme: const TextTheme(
          titleLarge: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w700,
            color: Color(0xff103f34),
          ),
          titleMedium: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: Color(0xff123c33),
          ),
          labelLarge: TextStyle(
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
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
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
        ),
        progressIndicatorTheme: const ProgressIndicatorThemeData(
          color: Color(0xff087f5b),
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xfff4f8f6),
        appBarTheme: const AppBarTheme(
          centerTitle: false,
          backgroundColor: Colors.white,
          foregroundColor: Color(0xff104536),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xffa5bfb3)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xff087f5b), width: 2),
          ),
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
      home: const _StartupScreen(),
    );
  }
}

class _StartupScreen extends StatefulWidget {
  const _StartupScreen();

  @override
  State<_StartupScreen> createState() => _StartupScreenState();
}

class _StartupScreenState extends State<_StartupScreen> {
  Timer? _timer;
  bool _showLogo = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _timer = Timer(const Duration(seconds: 1), () {
        setState(() => _showLogo = false);
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_showLogo) return const WelcomeScreen(resume: true);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.94, end: 1),
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
            builder: (context, value, child) =>
                Transform.scale(scale: value, child: child),
            child: Image.asset(
              'assets/images/aman_drive_logo.png',
              width: 380,
              fit: BoxFit.contain,
              semanticLabel: 'AMAN DRIVE',
            ),
          ),
        ),
      ),
    );
  }
}

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, this.resume = false});
  final bool resume;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  bool checking = false;
  AccountRole? failedRole;

  @override
  void initState() {
    super.initState();
    if (widget.resume) _resume();
  }

  Future<void> _resume([AccountRole? selected]) async {
    if (checking) return;
    setState(() {
      checking = true;
      failedRole = null;
    });
    AccountRole? role = selected;
    try {
      role ??= await Sessions.active();
      if (role == null || !mounted) return;
      final saved = await Sessions.restore(role);
      if (!mounted) return;
      if (saved == null) {
        if (selected != null) {
          final label = selected == AccountRole.driver ? 'Driver' : 'Customer';
          Navigator.of(context).push<void>(
            MaterialPageRoute(builder: (_) => PhoneScreen(role: label)),
          );
        }
        return;
      }
      await Sessions.select(role);
      if (mounted) openAccount(context, role, saved.token, saved.account);
    } catch (_) {
      if (mounted) setState(() => failedRole = role);
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F8F6),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Image.asset(
                    'assets/images/aman_drive_logo.png',
                    height: 210,
                    fit: BoxFit.contain,
                    semanticLabel: 'AMAN DRIVE',
                  ),
                  const Text(
                    'AMAN DRIVE',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      letterSpacing: 2,
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Choose how you want to continue',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  roleButton('Customer', Icons.person_outline),
                  const SizedBox(height: 14),
                  roleButton('Driver', Icons.drive_eta_outlined),
                  if (checking) const LinearProgressIndicator(),
                  if (failedRole case final role?) ...[
                    Text(
                      'Could not verify your ${role.name} session. Check your connection and try again.',
                    ),
                    TextButton(
                      onPressed: () => returnToWelcome(context, logout: role),
                      child: Text('Log out of ${role.name}'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget roleButton(String role, IconData icon) {
    return OutlinedButton.icon(
      onPressed: checking
          ? null
          : () => _resume(AccountRole.values.byName(role.toLowerCase())),
      icon: Icon(icon),
      label: Text('Continue as $role'),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 20),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF075E45),
        textStyle: const TextStyle(fontSize: 18),
      ),
    );
  }
}
