import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ride_api.dart';
import 'sessions.dart';
import 'session_navigation.dart';

class ChangePhone extends StatefulWidget {
  const ChangePhone({
    super.key,
    required this.api,
    required this.phone,
    required this.role,
  });
  final RideApi api;
  final String phone;
  final AccountRole role;
  @override
  State<ChangePhone> createState() => _ChangePhoneState();
}

class _ChangePhoneState extends State<ChangePhone> {
  final number = TextEditingController();
  final oldCode = TextEditingController();
  final newCode = TextEditingController();
  bool sent = false;
  bool busy = false;
  String? error;
  @override
  void dispose() {
    number.dispose();
    oldCode.dispose();
    newCode.dispose();
    super.dispose();
  }

  Future<void> submit({bool resend = false}) async {
    final phone = number.text.trim().replaceFirst(RegExp(r'^03'), '+923');
    if (!RegExp(r'^\+923[0-9]{9}$').hasMatch(phone) || phone == widget.phone) {
      setState(() => error = 'Enter a different Pakistani mobile number.');
      return;
    }
    final confirm = sent && !resend;
    if (confirm && (oldCode.text.length != 6 || newCode.text.length != 6)) {
      setState(() => error = 'Enter both six-digit codes.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.changePhone(
        phone,
        oldCode: confirm ? oldCode.text : null,
        newCode: confirm ? newCode.text : null,
      );
      if (!mounted) return;
      if (confirm) {
        await returnToWelcome(context, logout: widget.role);
      } else {
        oldCode.clear();
        newCode.clear();
        setState(() => sent = true);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = confirm
              ? 'Could not confirm the change. Check both codes and the new number.'
              : 'Could not send both codes. Wait a minute before retrying.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget code(String label, TextEditingController controller) => TextField(
    controller: controller,
    obscureText: true,
    enabled: !busy,
    maxLength: 6,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    decoration: InputDecoration(labelText: label),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Change mobile number')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Current number: ${widget.phone}'),
        const Text(
          'Verify both numbers. This changes the login number for all roles on this account and signs out all mobile sessions.',
        ),
        TextField(
          controller: number,
          enabled: !busy && !sent,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'New mobile number'),
        ),
        if (sent) ...[
          code('Code sent to current number', oldCode),
          code('Code sent to new number', newCode),
          TextButton(
            onPressed: busy ? null : () => submit(resend: true),
            child: const Text('Resend codes after 60 seconds'),
          ),
        ],
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        FilledButton(
          onPressed: busy ? null : () => submit(),
          child: Text(sent ? 'Confirm and sign out' : 'Send codes'),
        ),
      ],
    ),
  );
}
