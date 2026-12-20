import 'package:flutter/material.dart';

import 'ride_api.dart';
import 'customer_profile.dart';
import 'sessions.dart';
import 'session_navigation.dart';

class AccountMenu extends StatefulWidget {
  const AccountMenu({
    super.key,
    required this.api,
    required this.role,
    this.onAlerts,
  });
  final ValueChanged<bool>? onAlerts;

  final RideApi api;
  final AccountRole role;

  @override
  State<AccountMenu> createState() => _AccountMenuState();
}

class _AccountMenuState extends State<AccountMenu> {
  bool _busy = false;

  Future<void> _driverProfile() async {
    setState(() => _busy = true);
    try {
      final account = await Sessions.validate(
        AccountRole.driver,
        widget.api.token,
      );
      if (account == null) throw Exception();
      var prefs = await CustomerPreferences.fetch(
        widget.api,
        AccountRole.driver,
        account.id,
      );
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: const Text('Driver profile')),
            body: StatefulBuilder(
              builder: (context, update) => CustomerProfile(
                api: widget.api,
                role: AccountRole.driver,
                account: account,
                preferences: prefs,
                onSaved: (next) {
                  update(() => prefs = next);
                  widget.onAlerts?.call(next.alerts);
                },
              ),
            ),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not load driver profile. Please retry.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestDeletion() async {
    setState(() => _busy = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Request account deletion?'),
          content: const Text(
            'This sends a request for review. If you use both Customer and '
            'Driver with this account, the request covers both.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Submit request'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      await widget.api.requestAccountDeletion();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Deletion request is pending review.')),
      );
    } on Exception {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not confirm the request. Please try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      enabled: !_busy,
      tooltip: 'Account options',
      onSelected: (action) async {
        if (action == 'profile') return _driverProfile();
        if (action == 'delete') return _requestDeletion();
        setState(() => _busy = true);
        await returnToWelcome(
          context,
          logout: action == 'logout' ? widget.role : null,
        );
        if (mounted) setState(() => _busy = false);
      },
      itemBuilder: (_) => [
        if (widget.role == AccountRole.driver)
          const PopupMenuItem(value: 'profile', child: Text('Driver profile')),
        const PopupMenuItem(value: 'switch', child: Text('Switch account')),
        const PopupMenuItem(value: 'logout', child: Text('Log out')),
        const PopupMenuItem(
          value: 'delete',
          child: Text('Request account deletion'),
        ),
      ],
    );
  }
}
