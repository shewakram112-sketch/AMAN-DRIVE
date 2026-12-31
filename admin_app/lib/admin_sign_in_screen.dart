import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import 'admin_account_deletion_screen.dart';
import 'admin_applications_screen.dart';
import 'admin_driver_api.dart';
import 'records_screen.dart';
import 'admin_driver_report_screen.dart';
import 'admin_pricing_screen.dart';
import 'api_config.dart';
import 'admin_pricing_api.dart';

class AdminSignInScreen extends StatefulWidget {
  const AdminSignInScreen({super.key, this.client});

  final http.Client? client;

  @override
  State<AdminSignInScreen> createState() => _AdminSignInScreenState();
}

class _AdminSignInScreenState extends State<AdminSignInScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hidden = true;
  String? _error;
  bool _checking = true;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _checkServer();
  }

  Future<void> _checkServer() async {
    try {
      final get = widget.client?.get ?? http.get;
      final response = await get(adminApiUri('/health'))
          .timeout(const Duration(seconds: 80));
      if (!mounted) return;
      if (response.statusCode == 200 &&
          jsonDecode(response.body)['status'] == 'ok') {
        _ready = true;
      }
    } catch (_) {
      // A cold or unavailable backend must never trigger a login retry.
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (!_ready || _busy || !_form.currentState!.validate()) return;
    setState(() {
      _hidden = true;
      _busy = true;
      _error = null;
    });
    try {
      final post = widget.client?.post ?? http.post;
      final response = await post(
        adminApiUri('/admin/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'email': _email.text.trim(),
          'password': _password.text,
        }),
      ).timeout(const Duration(seconds: 50));
      if (!mounted) return;
      if (response.statusCode == 401) {
        throw Exception('Check your email and password, or try again later.');
      }
      if (response.statusCode != 200) {
        throw Exception('Admin login is unavailable. Try again later.');
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final token = data['access_token'] as String;
      _password.clear();
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => _AdminDashboard(
            token: token,
            client: widget.client,
            canReviewDrivers: data['can_review_drivers'] == true,
            canManagePricing: data['can_manage_pricing'] == true,
          ),
        ),
      );
    } on TimeoutException {
      if (!mounted) return;
      setState(() => _error = 'Sign-in timed out. Try again.');
    } on Exception catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } catch (_) {
      if (mounted) setState(() => _error = 'Admin login is unavailable.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('AMAN DRIVE ADMIN')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.admin_panel_settings_outlined,
                    size: 48,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Admin sign-in',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 24),
                  TextFormField(
                    controller: _email,
                    enabled: !_busy,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(labelText: 'Admin email'),
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? 'Enter your email.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _password,
                    enabled: !_busy,
                    obscureText: _hidden,
                    autocorrect: false,
                    enableSuggestions: false,
                    autofillHints: const [AutofillHints.password],
                    decoration: InputDecoration(
                      labelText: 'Password',
                      suffixIcon: IconButton(
                        tooltip: _hidden ? 'Show password' : 'Hide password',
                        onPressed: _busy
                            ? null
                            : () => setState(() => _hidden = !_hidden),
                        icon: Icon(
                          _hidden
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                    validator: (value) =>
                        (value ?? '').isEmpty ? 'Enter your password.' : null,
                    onFieldSubmitted: (_) => _signIn(),
                  ),
                  const SizedBox(height: 16),
                  if (_checking)
                    const Text('Connecting…')
                  else if (!_ready)
                    OutlinedButton(
                      onPressed: () {
                        setState(() => _checking = true);
                        _checkServer();
                      },
                      child: const Text('Server unavailable. Retry connection'),
                    ),
                  FilledButton(
                    onPressed: !_ready || _busy ? null : _signIn,
                    child: Text(_busy ? 'Signing in…' : 'Sign in'),
                  ),
                  if (_error case final error?)
                    Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _AdminDashboard extends StatefulWidget {
  const _AdminDashboard({
    required this.token,
    this.client,
    required this.canReviewDrivers,
    required this.canManagePricing,
  });

  final String token;
  final http.Client? client;
  final bool canReviewDrivers;
  final bool canManagePricing;

  @override
  State<_AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<_AdminDashboard> {
  bool _leaving = false;

  Future<void> _signOut() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    try {
      final post = widget.client?.post ?? http.post;
      await post(
        adminApiUri('/admin/auth/logout'),
        headers: {'Authorization': 'Bearer ${widget.token}'},
      ).timeout(const Duration(seconds: 5));
    } catch (_) {
      // The token is held only by this screen and expires on the server.
    }
    if (mounted) Navigator.of(context).pop();
  }

  void _open(Widget screen) {
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _signOut();
    },
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Admin dashboard'),
        automaticallyImplyLeading: false,
        actions: [
          TextButton(
            onPressed: _leaving ? null : _signOut,
            child: const Text('Sign out'),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 740),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: const LinearGradient(
                      colors: [Color(0xff063d34), Color(0xff087f5b)],
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.verified_user_outlined,
                        color: Color(0xffb1f2cf),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'AMAN DRIVE',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.5,
                              ),
                            ),
                            Text(
                              [
                                if (widget.canManagePricing) 'Fares & earnings',
                                if (widget.canReviewDrivers) 'Account review',
                              ].join(' · '),
                              style: const TextStyle(color: Color(0xffcef7e3)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (widget.canManagePricing)
                  ListTile(
                    title: const Text('Manage fares'),
                    leading: const Icon(Icons.price_change_outlined),
                    onTap: _leaving
                        ? null
                        : () => _open(
                            AdminPricingScreen(
                              api: AdminPricingApi(
                                widget.token,
                                client: widget.client,
                              ),
                            ),
                          ),
                  ),
                if (widget.canManagePricing)
                  ListTile(
                    title: const Text('Daily driver report'),
                    leading: const Icon(Icons.summarize_outlined),
                    onTap: _leaving
                        ? null
                        : () => _open(
                            AdminDriverReportScreen(
                              api: AdminPricingApi(
                                widget.token,
                                client: widget.client,
                              ),
                            ),
                          ),
                  ),
                if (widget.canReviewDrivers)
                  ListTile(
                    title: const Text('Driver applications'),
                    leading: const Icon(Icons.badge_outlined),
                    onTap: _leaving
                        ? null
                        : () => _open(
                            AdminApplicationsScreen(
                              api: AdminDriverApi(
                                widget.token,
                                client: widget.client,
                              ),
                            ),
                          ),
                  ),
                if (widget.canReviewDrivers)
                  ListTile(
                    title: const Text('Account deletion requests'),
                    leading: const Icon(Icons.person_remove_outlined),
                    onTap: _leaving
                        ? null
                        : () => _open(
                            AdminAccountDeletionScreen(
                              api: AdminDriverApi(
                                widget.token,
                                client: widget.client,
                              ),
                            ),
                          ),
                  ),
                if (widget.canReviewDrivers && widget.canManagePricing)
                  for (final item in const [
                    ('customer', 'Customers', Icons.people_outline),
                    ('driver', 'Drivers', Icons.badge_outlined),
                    ('vehicle', 'Vehicles', Icons.directions_car_outlined),
                    ('help', 'Trip support', Icons.support_agent),
                    ('ride', 'Ride records', Icons.route_outlined),
                  ])
                    ListTile(
                      leading: Icon(item.$3),
                      title: Text(item.$2),
                      onTap: _leaving
                          ? null
                          : () => _open(
                              RecordsScreen(
                                api: AdminDriverApi(
                                  widget.token,
                                  client: widget.client,
                                ),
                                scope: item.$1,
                                title: item.$2,
                              ),
                            ),
                    ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
