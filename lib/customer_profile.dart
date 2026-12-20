import 'dart:convert';

import 'package:flutter/material.dart';

import 'booking_choices.dart';
import 'session_navigation.dart';
import 'sessions.dart';
import 'ride_api.dart';
import 'change_phone.dart';

class CustomerPreferences {
  const CustomerPreferences({this.name = '', this.vehicle, this.alerts = true});
  final bool alerts;
  final String name;

  static Future<CustomerPreferences> fetch(
    RideApi api,
    AccountRole role,
    int id,
  ) async {
    final data = await api.profile(role.name);
    if (role == AccountRole.customer && data['configured'] == false) {
      final local = await load(id);
      if (local.name.isNotEmpty || local.vehicle != null) return local;
    }
    return CustomerPreferences(
      name: data['name'] as String,
      vehicle: data['vehicle'] as String?,
      alerts: data['alerts'] as bool,
    );
  }

  final String? vehicle;

  static String _key(int id) => '${Sessions.scope}.customer.$id.preferences';

  static Future<CustomerPreferences> load(int id) async {
    final raw = await Sessions.storage.read(key: _key(id));
    if (raw == null) return const CustomerPreferences();
    final data = jsonDecode(raw) as Map<String, dynamic>;
    return CustomerPreferences(
      name: data['name'] as String,
      vehicle: bookingVehicles.containsKey(data['vehicle'])
          ? data['vehicle'] as String
          : null,
    );
  }

  Future<void> save(int id) => Sessions.storage.write(
    key: _key(id),
    value: jsonEncode({'name': name, 'vehicle': vehicle}),
  );
}

class CustomerProfile extends StatefulWidget {
  const CustomerProfile({
    super.key,
    required this.api,
    this.role = AccountRole.customer,
    required this.account,
    required this.preferences,
    required this.onSaved,
  });
  final RideApi api;
  final AccountRole role;
  final Account account;
  final CustomerPreferences preferences;
  final ValueChanged<CustomerPreferences> onSaved;

  @override
  State<CustomerProfile> createState() => _CustomerProfileState();
}

class _CustomerProfileState extends State<CustomerProfile> {
  late final _name = TextEditingController(text: widget.preferences.name);
  late String? _vehicle = widget.preferences.vehicle;
  late bool _alerts = widget.preferences.alerts;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final prefs = CustomerPreferences(
      name: _name.text.trim(),
      vehicle: _vehicle,
      alerts: _alerts,
    );
    try {
      await widget.api.saveProfile(widget.role.name, {
        'name': prefs.name,
        'vehicle': prefs.vehicle,
        'alerts': prefs.alerts,
      });
      if (widget.role == AccountRole.customer) {
        try {
          await prefs.save(widget.account.id);
        } catch (_) {
          /* Server is authoritative. */
        }
      }
      if (!mounted) return;
      widget.onSaved(prefs);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Profile saved.')));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save settings. Please retry.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          color: const Color(0xff073e35),
          child: ListTile(
            contentPadding: const EdgeInsets.all(20),
            leading: const CircleAvatar(child: Icon(Icons.person_outline)),
            textColor: Colors.white,
            title: Text(
              widget.preferences.name.isEmpty
                  ? (widget.role == AccountRole.driver ? 'Driver' : 'Customer')
                  : widget.preferences.name,
            ),
            subtitle: Text(widget.account.phone),
            trailing: const Tooltip(
              message: 'Verified mobile number',
              child: Icon(Icons.verified, color: Color(0xff86e4bc)),
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'Profile & settings',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const Text('Settings are saved to your account.'),
        const SizedBox(height: 16),
        TextField(
          controller: _name,
          enabled: !_saving,
          maxLength: 60,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Display name',
            border: OutlineInputBorder(),
          ),
        ),
        if (widget.role == AccountRole.driver)
          SwitchListTile(
            title: const Text('New ride alerts'),
            subtitle: const Text('While the driver rides screen is open'),
            value: _alerts,
            onChanged: _saving ? null : (v) => setState(() => _alerts = v),
          )
        else
          DropdownButtonFormField<String>(
            initialValue: _vehicle ?? '',
            decoration: const InputDecoration(
              labelText: 'Preferred vehicle',
              border: OutlineInputBorder(),
            ),
            items: [
              const DropdownMenuItem(value: '', child: Text('Ask each time')),
              for (final entry in bookingVehicles.entries)
                DropdownMenuItem(value: entry.key, child: Text(entry.value)),
            ],
            onChanged: _saving ? null : (v) => _vehicle = v == '' ? null : v,
          ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('Save settings'),
        ),
        ListTile(
          leading: const Icon(Icons.phone_android),
          title: const Text('Change mobile number'),
          onTap: _saving
              ? null
              : () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => ChangePhone(
                      api: widget.api,
                      role: widget.role,
                      phone: widget.account.phone,
                    ),
                  ),
                ),
        ),
        const Divider(height: 40),
        ListTile(
          leading: const Icon(Icons.switch_account_outlined),
          title: const Text('Switch account'),
          onTap: () => returnToWelcome(context),
        ),
        ListTile(
          leading: const Icon(Icons.logout),
          title: const Text('Log out'),
          onTap: () => returnToWelcome(context, logout: widget.role),
        ),
      ],
    );
  }
}

class CustomerHelp extends StatelessWidget {
  const CustomerHelp({super.key});
  @override
  Widget build(BuildContext context) {
    const topics = {
      'How do I set my pickup?': 'Allow location access and choose Use current GPS location. Check the pin and adjust it if needed, or enter the address manually.',
      'How do I choose a destination?': 'Enter a drop-off address with the city. On Android, use Find destination address to choose a match. Check both addresses before requesting a ride.',
      'Where is my ride?': 'Open Trips and refresh. Tap a ride for its latest status. If the request timed out, refresh before booking again.',
      'How do I confirm a fare?': 'Open Fare offers on your booking. Review the driver’s offer and lock the agreed fare after driver confirmation.',
      'How do I sign out?': 'Choose Profile and Log out. This signs out the current customer session. Never share your OTP.',
    };
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final t in topics.entries)
          Card(
            child: ExpansionTile(
              title: Text(t.key),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [Text(t.value)],
            ),
          ),
      ],
    );
  }
}
