import 'privacy.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'booking_choices.dart';
import 'customer_payments.dart';
import 'session_navigation.dart';
import 'sessions.dart';
import 'ride_api.dart';
import 'change_phone.dart';

class CustomerPreferences {
  const CustomerPreferences({
    this.name = '',
    this.vehicle,
    this.alerts = true,
    this.email = '',
    this.picture,
    this.addresses = const [],
    this.needsRegistration = false,
  });
  final String email;
  final Uint8List? picture;
  final List<String> addresses;
  final bool needsRegistration;
  final bool alerts;
  final String name;

  static Future<CustomerPreferences> fetch(
    RideApi api,
    AccountRole role,
    int id,
  ) async {
    final data = await api.profile(role.name);
    CustomerPreferences? local;
    if (role == AccountRole.customer && data['configured'] == false) {
      try {
        local = await load(id);
      } catch (_) {
        // Local settings only prefill the server registration form.
      }
    }
    return CustomerPreferences(
      name: local?.name.isNotEmpty == true
          ? local!.name
          : data['name'] as String,
      vehicle: local?.vehicle ?? data['vehicle'] as String?,
      needsRegistration: data['needs_registration'] == true,
      email: data['email'] as String? ?? '',
      addresses: List<String>.from(data['addresses'] as List? ?? const []),
      picture: data['avatar_url'] == null
          ? null
          : UriData.parse(data['avatar_url'] as String).contentAsBytes(),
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

class CustomerAvatar extends StatelessWidget {
  const CustomerAvatar(this.picture, {super.key});
  final Uint8List? picture;

  @override
  Widget build(BuildContext context) {
    final bytes = picture;
    return CircleAvatar(
      foregroundImage: bytes == null
          ? null
          : ResizeImage(MemoryImage(bytes), width: 160),
      onForegroundImageError: bytes == null ? null : (error, stack) {},
      child: const Icon(Icons.person_outline),
    );
  }
}

class CustomerProfile extends StatefulWidget {
  const CustomerProfile({
    super.key,
    required this.api,
    this.role = AccountRole.customer,
    required this.account,
    required this.preferences,
    required this.onSaved,
    this.onTab,
    this.onBusy,
  });
  final ValueChanged<int>? onTab;
  final ValueChanged<bool>? onBusy;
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
  bool get _customer => widget.role == AccountRole.customer;
  bool get _register => widget.preferences.needsRegistration;
  late final _email = TextEditingController(text: widget.preferences.email);
  final _address = TextEditingController();
  late final _addresses = [...widget.preferences.addresses];
  late Uint8List? _picture = widget.preferences.picture;
  bool _pictureChanged = false;

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _pick() async {
    try {
      final file = await FilePicker.pickFile(type: FileType.image);
      if (file == null || !mounted) return;
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in file.readAsByteStream()) {
        if (bytes.length + chunk.length > 5 * 1024 * 1024) {
          throw const FormatException();
        }
        bytes.add(chunk);
      }
      if (bytes.isEmpty) throw const FormatException();
      if (!mounted || _saving) return;
      setState(() {
        _picture = bytes.takeBytes();
        _pictureChanged = true;
      });
    } catch (_) {
      if (mounted) {
        _message('Choose an image up to 5 MB or continue without a photo.');
      }
    }
  }

  void _addAddress() {
    final value = _address.text.trim();
    if (value.isEmpty || _addresses.contains(value)) return;
    setState(() => _addresses.add(value));
    _address.clear();
  }

  @override
  void dispose() {
    _email.dispose();
    _address.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_customer && _name.text.trim().isEmpty) {
      _message('Enter your full name.');
      return;
    }
    if (_customer &&
        _email.text.trim().isNotEmpty &&
        !RegExp(r'^[^@\s]+@[^@\s]+[.][^@\s]+$').hasMatch(_email.text.trim())) {
      _message('Enter a valid email or leave it blank.');
      return;
    }
    widget.onBusy?.call(true);
    setState(() => _saving = true);
    if (_customer &&
        _address.text.trim().isNotEmpty &&
        _addresses.length < 20) {
      _addAddress();
    }
    final prefs = CustomerPreferences(
      name: _name.text.trim(),
      email: _email.text.trim(),
      picture: _picture,
      addresses: List.unmodifiable(_addresses),
      vehicle: _vehicle,
      alerts: _alerts,
    );
    try {
      await widget.api.saveProfile(widget.role.name, {
        'name': prefs.name,
        'vehicle': prefs.vehicle,
        'alerts': prefs.alerts,
        if (_customer) ...{
          'email': prefs.email.isEmpty ? null : prefs.email,
          'addresses': prefs.addresses,
          if (_pictureChanged)
            'picture': _picture == null ? null : base64Encode(_picture!),
        },
      });
      if (widget.role == AccountRole.customer) {
        try {
          await prefs.save(widget.account.id);
        } catch (_) {
          /* Server is authoritative. */
        }
      }
      if (!mounted) return;
      _pictureChanged = false;
      widget.onSaved(prefs);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Profile saved.')));
    } catch (_) {
      if (mounted) {
        _message(
          _pictureChanged && _picture != null
              ? 'Could not save. Try a JPEG, PNG or WebP up to 5 MB and 16 MP, or remove the photo.'
              : 'Could not save settings. Please retry.',
        );
      }
    } finally {
      if (mounted) {
        widget.onBusy?.call(false);
        setState(() => _saving = false);
      }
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
            leading: _customer
                ? CustomerAvatar(_picture)
                : const CircleAvatar(child: Icon(Icons.person_outline)),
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
          _register ? 'Complete registration' : 'Profile & settings',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const Text('Settings are saved to your account.'),
        const SizedBox(height: 16),
        TextField(
          controller: _name,
          enabled: !_saving,
          maxLength: 60,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            labelText: _customer ? 'Full name *' : 'Display name',
            suffixIcon: _customer ? const Icon(Icons.edit_outlined) : null,
            border: const OutlineInputBorder(),
          ),
        ),
        if (_customer) ...[
          TextField(
            controller: _email,
            enabled: !_saving,
            maxLength: 254,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Email (optional)',
              border: OutlineInputBorder(),
            ),
          ),
          Wrap(
            children: [
              TextButton.icon(
                onPressed: _saving ? null : _pick,
                icon: const Icon(Icons.photo_library_outlined),
                label: Text(
                  _picture == null
                      ? 'Add profile picture (optional)'
                      : 'Change picture',
                ),
              ),
              if (_picture != null)
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => setState(() {
                          _picture = null;
                          _pictureChanged = true;
                        }),
                  child: const Text('Remove picture'),
                ),
            ],
          ),
        ],
        if (widget.role == AccountRole.driver)
          SwitchListTile(
            title: const Text('New ride alerts'),
            subtitle: const Text('While online, including the lock screen on Android'),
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
        if (_customer && !_register)
          ExpansionTile(
            title: const Text('Saved Addresses'),
            leading: const Icon(Icons.bookmark_outline),
            children: [
              for (final address in _addresses)
                ListTile(
                  title: SelectableText(address),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Remove address',
                    onPressed: _saving
                        ? null
                        : () => setState(() => _addresses.remove(address)),
                  ),
                ),
              if (_addresses.length < 20)
                TextField(
                  controller: _address,
                  enabled: !_saving,
                  maxLength: 200,
                  onSubmitted: (_) => _addAddress(),
                  decoration: InputDecoration(
                    labelText: 'New address',
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.add),
                      tooltip: 'Add address',
                      onPressed: _saving ? null : _addAddress,
                    ),
                  ),
                ),
              const Text('Use Save settings to keep your changes.'),
            ],
          ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(
            _register
                ? (_picture == null
                      ? 'Continue without a picture'
                      : 'Complete registration')
                : 'Save settings',
          ),
        ),
        if (_customer && !_register) ...[
          ListTile(
            leading: const Icon(Icons.route_outlined),
            title: const Text('My Trips'),
            onTap: _saving ? null : () => widget.onTab?.call(1),
          ),
          ListTile(
            leading: const Icon(Icons.receipt_long_outlined),
            title: const Text('Payment History'),
            onTap: _saving
                ? null
                : () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => CustomerPayments(api: widget.api),
                    ),
                  ),
          ),
          ListTile(
            leading: const Icon(Icons.help_outline),
            title: const Text('Help & Support'),
            onTap: _saving ? null : () => widget.onTab?.call(2),
          ),
        ],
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
        ListTile(leading:const Icon(Icons.privacy_tip_outlined),title:const Text('Privacy and location'),onTap:()=>Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>const PrivacyNotice()))),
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
