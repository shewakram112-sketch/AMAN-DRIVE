import 'dart:convert';

import 'package:flutter/material.dart';

import 'booking_choices.dart';
import 'session_navigation.dart';
import 'sessions.dart';

class CustomerPreferences {
  const CustomerPreferences({this.name = '', this.vehicle});
  final String name;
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
    required this.account,
    required this.preferences,
    required this.onSaved,
  });
  final Account account;
  final CustomerPreferences preferences;
  final ValueChanged<CustomerPreferences> onSaved;

  @override
  State<CustomerProfile> createState() => _CustomerProfileState();
}

class _CustomerProfileState extends State<CustomerProfile> {
  late final _name = TextEditingController(text: widget.preferences.name);
  late String? _vehicle = widget.preferences.vehicle;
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
    );
    try {
      await prefs.save(widget.account.id);
      if (!mounted) return;
      widget.onSaved(prefs);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Saved on this device.')));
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
                  ? 'Customer'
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
        const Text(
          'Your display name and preferred vehicle are saved only on this device.',
        ),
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
        const Divider(height: 40),
        ListTile(
          leading: const Icon(Icons.switch_account_outlined),
          title: const Text('Switch account'),
          onTap: () => returnToWelcome(context),
        ),
        ListTile(
          leading: const Icon(Icons.logout),
          title: const Text('Log out'),
          onTap: () => returnToWelcome(context, logout: AccountRole.customer),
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
      'How do I sign out?': 'Choose Profile and Log out. This removes the customer login from this device. Never share your OTP.',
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
