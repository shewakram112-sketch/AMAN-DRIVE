import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import 'ride_feedback.dart';

import 'account_menu.dart';
import 'customer_profile.dart';
import 'sessions.dart';
import 'address_lookup.dart';
import 'booking_choices.dart';
import 'driver_background.dart';
import 'driver_commission_screen.dart';
import 'driver_quotes_screen.dart';
import 'fare_offers_screen.dart';
import 'pickup_location.dart';
import 'ride_api.dart';
import 'ride_detail_screen.dart';

class RideScreen extends StatefulWidget {
  const RideScreen({
    super.key,
    required this.api,
    required this.driver,
    this.account,
  });

  final RideApi api;
  final bool driver;
  final Account? account;

  @override
  State<RideScreen> createState() => _RideScreenState();
}

class _RideScreenState extends State<RideScreen> with WidgetsBindingObserver {
  final _form = GlobalKey<FormState>();
  final _pickup = TextEditingController();
  final _dropoff = TextEditingController();
  late Future<List<Map<String, dynamic>>> _rides;
  Future<List<Map<String, dynamic>>>? _assignedRides;
  int _tab = 0;
  CustomerPreferences _preferences = const CustomerPreferences();
  bool _loadingPreferences = false;
  bool _preferencesFailed = false;
  bool _saving = false;

  Future<void> _loadPreferences(Account account) async {
    setState(() {
      _loadingPreferences = true;
      _preferencesFailed = false;
    });
    try {
      final prefs = await CustomerPreferences.fetch(
        widget.api,
        AccountRole.customer,
        account.id,
      );
      if (!mounted) return;
      _preferences = prefs;
      if (!prefs.needsRegistration) _reload();
      if (!_saving && _vehicle == null && !_routing && _routeMessage == null) {
        _vehicle = prefs.vehicle;
      }
    } catch (_) {
      _preferencesFailed = true;
    } finally {
      if (mounted) setState(() => _loadingPreferences = false);
    }
  }

  String _mode = 'local_city';
  String? _vehicle;
  bool _showVehicleError = false;
  PickupPoint? _pickupPoint;
  int _pickupRevision = 0;
  bool _routing = false;
  String? _routeMessage;
  int _routeRevision = 0;
  PickupPoint? _fareDestination;
  int? _suggestedFare;
  final _fareOffer = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (!widget.driver && widget.account != null) {
      _loadPreferences(widget.account!);
    }
    _dropoff.addListener(_clearRoute);
    _rides = widget.driver
        ? _available()
        : widget.account == null
        ? widget.api.list(driver: false)
        : Future.value([]);
    if (widget.driver) {
      WidgetsBinding.instance.addObserver(this);
      if (DriverBackground.enabled) {
        DriverBackground.channel.setMethodCallHandler((call) async {
          if (call.method == 'ride') await _resumeDriver();
        });
        WidgetsBinding.instance.addPostFrameCallback((_) => _resumeDriver());
      }
      _initDriver();
      _poll = Timer.periodic(const Duration(seconds: 15), (_) => _heartbeat());
    }
    if (widget.driver) _assignedRides = widget.api.listAssigned();
  }

  Timer? _poll;
  bool _online = false;
  bool _updating = false;
  bool _paused = false;

  Future<void> _disconnect() async {
    try {
      if (DriverBackground.enabled) await DriverBackground.stop();
      await widget.api.setOnline(false);
    } catch (_) {
      // The server also expires a lost connection after 60 seconds.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _paused = state != AppLifecycleState.resumed;
    if (!_paused && DriverBackground.enabled) unawaited(_resumeDriver());
  }

  Future<void> _resumeDriver() async {
    if (!mounted) return;
    final running = await DriverBackground.running(widget.api.token);
    if (!mounted) return;
    if (!_updating && running != _online) {
      setState(() {
        _online = running;
        _rides = _available();
      });
    }
    final id = await DriverBackground.takeRide();
    if (!mounted || id <= 0) return;
    try {
      final rides = await widget.api.list(driver: true);
      if (!mounted) return;
      final ride = rides.where((row) => row['id'] == id).firstOrNull;
      if (ride == null) throw StateError('Unavailable');
      Navigator.of(
        context,
      ).popUntil((route) => route.isFirst || route == ModalRoute.of(context));
      if (ride['negotiated'] == true) {
        await _openOffers(id);
      } else {
        await showModalBottomSheet<void>(
          context: context,
          builder: (sheet) =>
              SafeArea(child: _rideCard(ride, true, sheet: sheet)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ride unavailable. Refresh rides to retry.'),
          ),
        );
      }
    }
  }

  Future<void> _heartbeat({bool start = false}) async {
    if (_paused || _updating || (!start && !_online)) return;
    if (!start && DriverBackground.enabled) {
      if (!await DriverBackground.running(widget.api.token)) {
        if (mounted && !_updating) await _resumeDriver();
        return;
      }
      if (mounted) await _checkRides();
      return;
    }
    setState(() => _updating = true);
    try {
      if (start && DriverBackground.enabled) {
        final consent = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Share location while online?'),
            content: const Text(
              'AMAN DRIVE sends your precise location to match rides and show your assigned customer where you are. Updates continue in the background and when the screen is locked. Go offline to stop location sharing and ride alerts.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Stay offline'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Go online'),
              ),
            ],
          ),
        );
        if (consent != true || !mounted) return;
        await DriverBackground.permission();
      }
      if (!mounted) return;
      await widget.api.setOnline(true);
      if (!mounted || _paused || (!start && !_online)) {
        await _disconnect();
        return;
      }
      if (start) {
        if (DriverBackground.enabled) {
          await DriverBackground.start(widget.api.token, _alerts);
          if (!mounted) {
            await _disconnect();
            return;
          }
        }
        setState(() {
          _online = true;
          _rides = _available();
        });
      } else {
        await _checkRides();
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _online = false;
          _rides = Future.value([]);
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Offline. $error')));
        await _disconnect();
      }
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  Future<void> _toggleOnline() async {
    if (!_online) return _heartbeat(start: true);
    setState(() {
      _online = false;
      _updating = true;
      _rides = Future.value([]);
      _seen = [];
    });
    await _disconnect();
    if (mounted) setState(() => _updating = false);
  }

  bool _checking = false;
  bool _alerts = false;
  List<int>? _seen;

  void _setAlerts(bool value) {
    _alerts = value;
    if (DriverBackground.enabled) unawaited(DriverBackground.alerts(value));
  }

  Future<void> _initDriver() async {
    try {
      final profile = await widget.api.profile('driver');
      if (mounted) _setAlerts(profile['alerts'] == true);
    } catch (_) {
      // Manual refresh remains available during network interruptions.
    }
  }

  Future<List<Map<String, dynamic>>> _available() async {
    if (!_online) return [];
    final rides = await widget.api.list(driver: true);
    if (mounted) _seen = rides.map((r) => r['id'] as int).toList();
    return rides;
  }

  Future<void> _checkRides() async {
    if (!mounted ||
        _saving ||
        _checking ||
        !_online ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    _checking = true;
    final previous = _rides;
    try {
      final rides = await widget.api.list(driver: true);
      if (!mounted ||
          previous != _rides ||
          _saving ||
          !_online ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final ids = rides.map((r) => r['id'] as int).toList();
      final added = ids.toSet().difference(_seen?.toSet() ?? {});
      if (!listEquals(_seen, ids)) {
        setState(() {
          _rides = Future.value(rides);
        });
      }
      _seen = ids;
      if (_alerts && added.isNotEmpty) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('New ride available')));
      }
    } on Exception {
      // Keep the last visible list and retry on the next tick.
    } finally {
      _checking = false;
    }
  }

  void _clearRoute() {
    setState(() {
      _routeRevision++;
      _routeMessage = null;
      _fareDestination = null;
      _suggestedFare = null;
      _fareOffer.clear();
    });
  }

  Future<void> _calculateDistance(PickupPoint pickup) async {
    final address = _dropoff.text.trim();
    if (address.isEmpty) {
      setState(() => _routeMessage = 'Enter the destination address first.');
      return;
    }
    _clearRoute();
    final revision = _routeRevision;
    setState(() {
      _routing = true;
      _routeMessage = null;
    });
    String message;
    try {
      final destination = await AddressLookup.destinationPoint(address);
      if (!mounted || revision != _routeRevision) return;
      if (destination == null) {
        message = 'Choose a more specific destination address.';
      } else {
        final route = await widget.api.routePreview(
          pickupLatitude: pickup.latitude,
          pickupLongitude: pickup.longitude,
          destinationLatitude: destination.latitude,
          destinationLongitude: destination.longitude,
          mode: _mode,
          vehicle: _vehicle,
        );
        if (!mounted || revision != _routeRevision) return;
        setState(() {
          _fareDestination = route.amountPaisa == null
              ? null
              : (
                  latitude: destination.latitude,
                  longitude: destination.longitude,
                );
          _suggestedFare = route.amountPaisa;
        });
        final kilometers = (route.distanceMeters / 1000).toStringAsFixed(1);
        final fare = switch (route.amountPaisa) {
          final amount? =>
            'Suggested fare: PKR ${(amount / 100).toStringAsFixed(2)}',
          null when _vehicle == null => 'Select a vehicle to check the fare.',
          null => 'Fare estimate is not available for this booking.',
        };
        message = 'Road distance: $kilometers km\n$fare';
      }
    } catch (_) {
      message = 'Road distance unavailable. You can still request a ride.';
    } finally {
      if (mounted) setState(() => _routing = false);
    }
    if (mounted && revision == _routeRevision) {
      setState(() => _routeMessage = message);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.driver && DriverBackground.enabled) {
      DriverBackground.channel.setMethodCallHandler(null);
    }
    if (_online) unawaited(_disconnect());
    _poll?.cancel();
    _pickup.dispose();
    _dropoff.dispose();
    _fareOffer.dispose();
    super.dispose();
  }

  void _reload() {
    final rides = widget.driver ? _available() : widget.api.list(driver: false);
    final assignedRides = widget.driver ? widget.api.listAssigned() : null;
    setState(() {
      _rides = rides;
      _assignedRides = assignedRides;
    });
  }

  Future<void> _save(Future<void> Function() action, String success) async {
    if (_saving) return;
    setState(() => _saving = true);
    String message;
    try {
      await action();
      message = success;
    } catch (error) {
      message = error.toString();
    }
    if (!mounted) return;
    setState(() => _saving = false);
    _reload();
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _request() async {
    if (!_form.currentState!.validate()) return;
    final vehicle = _vehicle;
    if (vehicle == null) {
      setState(() => _showVehicleError = true);
      return;
    }
    int? fareRideId;
    await _save(() async {
      final ride = await widget.api.bookRide(
        pickup: _pickup.text.trim(),
        dropoff: _dropoff.text.trim(),
        mode: _mode,
        vehicle: vehicle,
        pickupLatitude: _pickupPoint?.latitude,
        pickupLongitude: _pickupPoint?.longitude,
        destination: _fareDestination,
        offerPaisa: _fareDestination == null
            ? null
            : _fareOffer.text.trim().isEmpty
            ? _suggestedFare
            : parseFarePaisa(_fareOffer.text),
      );
      if (ride.negotiated) fareRideId = ride.id;
      if (mounted) {
        _pickup.clear();
        _dropoff.clear();
        _pickupPoint = null;
        _pickupRevision++;
      }
    }, 'Ride requested.');
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (fareRideId case final id?) await _openOffers(id);
  }

  Widget _locationField(TextEditingController controller, String label) {
    return TextFormField(
      controller: controller,
      enabled: !_saving,
      maxLength: 500,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        prefixIcon: Icon(
          controller == _pickup
              ? Icons.trip_origin
              : Icons.location_on_outlined,
        ),
      ),
      validator: (value) =>
          (value ?? '').trim().isEmpty ? 'Enter $label.' : null,
    );
  }

  Future<void> _findDestination() async {
    final query = _dropoff.text.trim();
    if (query.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a destination or city first.')),
      );
      return;
    }

    final results = AddressLookup.destinations(query);
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Choose destination'),
        content: SizedBox(
          width: 360,
          child: FutureBuilder<List<String>>(
            future: results,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              final addresses = snapshot.data;
              if (addresses == null || addresses.isEmpty) {
                return const Text(
                  'No address found. You can keep the address you entered.',
                );
              }
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final address in addresses)
                      ListTile(
                        title: Text(address),
                        onTap: () => Navigator.pop(context, address),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Keep typed address'),
          ),
        ],
      ),
    );
    if (mounted && selected != null) _dropoff.text = selected;
  }

  void _selectTab(int index) {
    if (_saving || index == _tab) return;
    FocusScope.of(context).unfocus();
    setState(() => _tab = index);
    if (index == 1) _reload();
  }

  Widget _bookingTitle() {
    return Row(
      children: [
        CustomerAvatar(_preferences.picture),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Book a ride',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                _preferences.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.driver &&
        widget.account != null &&
        (_loadingPreferences ||
            _preferencesFailed ||
            _preferences.needsRegistration)) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Customer profile'),
          actions: [AccountMenu(api: widget.api, role: AccountRole.customer)],
        ),
        body: SafeArea(child: _profile()),
      );
    }
    const titles = ['Book a ride', 'My trips', 'Help', 'My profile'];
    return Scaffold(
      backgroundColor: widget.driver ? null : const Color(0xfff4f8f6),
      bottomNavigationBar: widget.driver
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: _selectTab,
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.local_taxi_outlined),
                  label: 'Book',
                ),
                NavigationDestination(
                  icon: Icon(Icons.route_outlined),
                  label: 'Trips',
                ),
                NavigationDestination(
                  icon: Icon(Icons.help_outline),
                  label: 'Help',
                ),
                NavigationDestination(
                  icon: Icon(Icons.person_outline),
                  label: 'Profile',
                ),
              ],
            ),
      appBar: AppBar(
        title: !widget.driver && _tab == 0 && _preferences.name.isNotEmpty
            ? _bookingTitle()
            : Text(widget.driver ? 'Driver rides' : titles[_tab]),
        actions: [
          if (widget.driver)
            TextButton.icon(
              onPressed: _updating ? null : _toggleOnline,
              style: TextButton.styleFrom(
                backgroundColor: _online
                    ? const Color(0xffd0f5e3)
                    : const Color(0xffedf1f0),
                foregroundColor: _online
                    ? const Color(0xff07583f)
                    : const Color(0xff495852),
              ),
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: Icon(
                  _online ? Icons.wifi : Icons.wifi_off,
                  key: ValueKey(_online),
                  size: 16,
                ),
              ),
              label: Text(_online ? 'Online' : 'Offline'),
            ),
          if (_tab < 2)
            IconButton(
              onPressed: _saving ? null : _reload,
              icon: const Icon(Icons.refresh),
              tooltip: 'Refresh rides',
            ),
          AccountMenu(
            onAlerts: _setAlerts,
            api: widget.api,
            role: widget.driver ? AccountRole.driver : AccountRole.customer,
          ),
        ],
      ),
      body: SafeArea(
        child: _tab == 2
            ? const CustomerHelp()
            : _tab == 3
            ? _profile()
            : ListView(
                key: PageStorageKey<int>(_tab),
                padding: const EdgeInsets.all(16),
                children: [
                  if (!widget.driver && _tab == 0) ...[
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        gradient: const LinearGradient(
                          colors: [Color(0xff063d34), Color(0xff087f5b)],
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _preferences.name.isEmpty
                                      ? 'AMAN DRIVE'
                                      : 'Hello, ${_preferences.name}',
                                  style: const TextStyle(
                                    color: Color(0xffb1f2cf),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Where to?',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 26,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.route_rounded,
                            size: 48,
                            color: Color(0xffaff2cc),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    _rideList(_rides, emptyMessage: ''),
                    const SizedBox(height: 12),
                    Form(
                      key: _form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SegmentedButton<String>(
                            segments: [
                              for (final mode in bookingModes.entries)
                                ButtonSegment(
                                  value: mode.key,
                                  label: Text(mode.value),
                                ),
                            ],
                            selected: {_mode},
                            onSelectionChanged: _saving
                                ? null
                                : (selection) => setState(() {
                                    _mode = selection.single;
                                    _vehicle = null;
                                    _showVehicleError = false;
                                    _form.currentState!.reset();
                                    _pickup.clear();
                                    _dropoff.clear();
                                    _pickupPoint = null;
                                    _pickupRevision++;
                                  }),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Choose a vehicle',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          VehicleChoices(
                            selected: _vehicle,
                            onSelected: _saving
                                ? null
                                : (value) => setState(() {
                                    _vehicle = value;
                                    _showVehicleError = false;
                                    _clearRoute();
                                  }),
                          ),
                          if (_showVehicleError)
                            Text(
                              'Select a vehicle.',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          const SizedBox(height: 16),
                          _locationField(
                            _pickup,
                            _mode == 'local_city'
                                ? 'Pickup'
                                : 'Pickup address and city',
                          ),
                          _locationField(
                            _dropoff,
                            _mode == 'local_city'
                                ? 'Drop-off'
                                : 'Destination address and city',
                          ),
                          if (AddressLookup.available)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: _saving ? null : _findDestination,
                                icon: const Icon(Icons.search),
                                label: const Text('Find destination address'),
                              ),
                            ),
                          PickupLocation(
                            key: ValueKey(_pickupRevision),
                            point: _pickupPoint,
                            onChanged: _saving
                                ? null
                                : (point) {
                                    setState(() => _pickupPoint = point);
                                    _clearRoute();
                                  },
                            onUseAddress: _saving
                                ? null
                                : (address) => _pickup.text = address,
                          ),
                          if (_pickupPoint case final pickup?
                              when AddressLookup.available)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: _routing || _saving
                                    ? null
                                    : () => _calculateDistance(pickup),
                                icon: const Icon(Icons.route_outlined),
                                label: Text(
                                  _routing
                                      ? 'Finding route…'
                                      : 'Check road distance',
                                ),
                              ),
                            ),
                          if (_routeMessage case final routeMessage?)
                            Text(routeMessage),
                          if (_fareDestination != null)
                            TextFormField(
                              controller: _fareOffer,
                              enabled: !_saving,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Your offer (PKR, optional)',
                                helperText: 'You and the driver can agree on a different amount.',
                              ),
                              validator: (value) =>
                                  (value ?? '').trim().isNotEmpty &&
                                      parseFarePaisa(value!) == null
                                  ? 'Enter a valid amount in rupees.'
                                  : null,
                            ),
                          FilledButton(
                            onPressed: _saving || _routing ? null : _request,
                            child: Text(
                              _suggestedFare == null
                                  ? 'Request ride'
                                  : 'Request ride with offer',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                  if (_assignedRides case final assignedRides?) ...[
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 240),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: _online
                              ? const [Color(0xff063d34), Color(0xff087f5b)]
                              : const [Color(0xff153e38), Color(0xff315951)],
                        ),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.local_taxi_outlined,
                            color: Color(0xffb1f2cf),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'My assigned rides',
                                  style: Theme.of(context).textTheme.titleLarge
                                      ?.copyWith(color: Colors.white),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _online
                                      ? 'Receiving ride requests'
                                      : 'Go online to receive requests',
                                  style: const TextStyle(
                                    color: Color(0xffd4f6e7),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) =>
                                DriverCommissionScreen(api: widget.api),
                          ),
                        ),
                        icon: const Icon(Icons.receipt_long_outlined),
                        label: const Text('Commission history'),
                      ),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: () async {
                          await Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) =>
                                  DriverQuotesScreen(api: widget.api),
                            ),
                          );
                          if (mounted) _reload();
                        },
                        icon: const Icon(Icons.request_quote_outlined),
                        label: const Text('My fare offers'),
                      ),
                    ),
                    _rideList(
                      assignedRides,
                      emptyMessage: 'No assigned rides yet.',
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Available rides',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ],
                  if (widget.driver || _tab == 1)
                    _rideList(
                      _rides,
                      emptyMessage: widget.driver
                          ? 'No available rides.'
                          : 'No rides yet.',
                      canAccept: widget.driver,
                    ),
                ],
              ),
      ),
    );
  }

  Future<void> _openRide(int id) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => RideDetailScreen(
          api: widget.api,
          rideId: id,
          driver: widget.driver,
        ),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _openOffers(int id) async {
    final locked = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => FareOffersScreen(
          api: widget.api,
          rideId: id,
          driver: widget.driver,
        ),
      ),
    );
    if (!mounted) return;
    if (locked == true) {
      await _openRide(id);
    } else {
      _reload();
    }
  }

  String _rideStatus(Map<String, dynamic> ride) {
    return switch (ride['fare_state']) {
      'collecting' => 'Driver offers (${ride['driver_quote_count'] ?? 0}/5)',
      'negotiating' => 'Fare confirmation pending',
      'rejected' => 'Fare offer rejected',
      'cancelled' => 'Booking cancelled',
      'expired' => 'Fare offers expired',
      _ => (ride['status'] as String).replaceAll('_', ' '),
    };
  }

  Widget _rideList(
    Future<List<Map<String, dynamic>>> future, {
    required String emptyMessage,
    bool canAccept = false,
  }) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const RideFeedback('Loading rides…', loading: true);
        }
        if (snapshot.hasError) {
          return RideFeedback(
            'Could not refresh rides. Check your connection.',
            retry: _reload,
          );
        }
        final rides = snapshot.requireData;
        if (rides.isEmpty) {
          return emptyMessage.isEmpty
              ? const SizedBox.shrink()
              : RideFeedback(emptyMessage);
        }
        bool past(Map<String, dynamic> ride) =>
            const {'completed', 'cancelled'}.contains(ride['status']) ||
            const {
              'cancelled',
              'expired',
              'rejected',
            }.contains(ride['fare_state']);
        final active = rides.where((r) => !past(r)).toList();
        final history = widget.driver
            ? rides.where(past).toList()
            : _tab == 0
            ? <Map<String, dynamic>>[]
            : rides.where(past).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.driver && (active.isNotEmpty || _tab == 1))
              Text(
                'Current trips',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            if (_tab == 1 && active.isEmpty) const Text('No active trips.'),
            for (final ride in active) _rideCard(ride, canAccept),
            if (_tab == 1 || (widget.driver && history.isNotEmpty)) ...[
              const SizedBox(height: 20),
              Text(
                widget.driver ? 'Ride history' : 'Booking history',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (history.isEmpty) const Text('No previous bookings.'),
              for (final ride in history) _rideCard(ride, false),
            ],
          ],
        );
      },
    );
  }

  Widget _profile() {
    final account = widget.account;
    if (account == null) {
      return const Center(child: Text('Sign in to view your profile.'));
    }
    if (_loadingPreferences) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_preferencesFailed) {
      return Center(
        child: TextButton(
          onPressed: () => _loadPreferences(account),
          child: const Text('Retry loading settings'),
        ),
      );
    }
    return CustomerProfile(
      api: widget.api,
      account: account,
      preferences: _preferences,
      onTab: _selectTab,
      onBusy: (busy) => setState(() => _saving = busy),
      onSaved: (prefs) {
        if (_preferences.needsRegistration) _reload();
        setState(() {
          if (prefs.vehicle != _preferences.vehicle &&
              (_vehicle == null || _vehicle == _preferences.vehicle)) {
            _vehicle = prefs.vehicle;
            _clearRoute();
          }
          _preferences = prefs;
        });
      },
    );
  }

  Widget _rideCard(
    Map<String, dynamic> ride,
    bool canAccept, {
    BuildContext? sheet,
  }) {
    Future<void> respond(bool accept) async {
      if (sheet != null) Navigator.pop(sheet);
      final id = ride['id'] as int;
      await _save(
        () => accept ? widget.api.accept(id) : widget.api.decline(id),
        accept ? 'Ride accepted.' : 'Ride declined.',
      );
    }

    final date = DateTime.tryParse(ride['created_at']?.toString() ?? '')
        ?.toLocal();
    return Card(
      child: ListTile(
        leading: canAccept && ride['negotiated'] != true
            ? IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'Decline ride',
                onPressed: _saving ? null : () => respond(false),
              )
            : widget.driver
            ? null
            : const Icon(Icons.directions_car_outlined),
        title: Text('${ride['pickup']} → ${ride['dropoff']}'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (date != null && (!widget.driver || !canAccept))
              Text(
                '#${ride['id']} · ${MaterialLocalizations.of(context).formatMediumDate(date)} · ${TimeOfDay.fromDateTime(date).format(context)}',
              ),
            Text(
              [
                ?bookingModes[ride['booking_mode']],
                ?bookingVehicles[ride['vehicle_type']],
                _rideStatus(ride),
              ].join(' · '),
            ),
          ],
        ),
        onTap: _saving
            ? null
            : ride['negotiated'] == true && ride['status'] == 'requested'
            ? () => _openOffers(ride['id'] as int)
            : canAccept
            ? null
            : () => _openRide(ride['id'] as int),
        trailing: ride['negotiated'] == true && ride['status'] == 'requested'
            ? TextButton(
                onPressed: _saving
                    ? null
                    : () => _openOffers(ride['id'] as int),
                child: const Text('Fare offers'),
              )
            : canAccept
            ? TextButton(
                onPressed: _saving ? null : () => respond(true),
                child: const Text('Accept'),
              )
            : IconButton(
                tooltip: 'Ride details',
                onPressed: () => _openRide(ride['id'] as int),
                icon: const Icon(Icons.chevron_right),
              ),
      ),
    );
  }
}
