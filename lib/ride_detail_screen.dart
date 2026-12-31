import 'dart:async';

import 'package:latlong2/latlong.dart';

import 'fare_offers_screen.dart' show parseFarePaisa;
import 'pickup_map.dart';

import 'package:flutter/material.dart';

import 'ride_feedback.dart';

import 'address_lookup.dart';
import 'ride_api.dart';

typedef _ChargeResult = ({Map<String, dynamic>? data, bool failed});
typedef _RideDetails = ({
  Map<String, dynamic> ride,
  Future<_ChargeResult>? waiting,
  Future<_ChargeResult>? destination,
});

class RideDetailScreen extends StatefulWidget {
  const RideDetailScreen({
    super.key,
    required this.api,
    required this.rideId,
    required this.driver,
  });

  final RideApi api;
  final int rideId;
  final bool driver;

  @override
  State<RideDetailScreen> createState() => _RideDetailScreenState();
}

class _RideDetailScreenState extends State<RideDetailScreen> {
  late Future<_RideDetails> _ride;
  bool _saving = false;
  Timer? _timer;
  bool _reading = false;
  bool _active = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    if (!mounted ||
        !_active ||
        _saving ||
        _reading ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    _reading = true;
    final old = _ride;
    try {
      final data = await _loadRide();
      if (mounted && !_saving && old == _ride) {
        setState(() => _ride = Future.value(data));
      }
    } catch (_) {
      if (mounted) setState(() => _locationStale = true);
    } finally {
      _reading = false;
    }
  }

  bool _locationStale = false;

  String _locationTime(Object? value) {
    final instant = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (instant == null) return 'Time unavailable';
    return 'Updated ${TimeOfDay.fromDateTime(instant).format(context)}';
  }

  Future<void> _act(String action, {int? amount, int? stars}) async {
    if (action == 'cash' || action == 'cancel') {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(
            action == 'cash' ? 'Confirm cash received?' : 'Cancel this ride?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Back'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
    }
    await _advance(
      (id) => widget.api.tripAction(id, action, amount: amount, stars: stars),
    );
  }

  Future<void> _offer() async {
    final form = GlobalKey<FormState>();
    int? amount;
    final value = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Propose fare'),
        content: Form(
          key: form,
          child: TextFormField(
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Fare in PKR'),
            validator: (input) {
              amount = parseFarePaisa(input ?? '');
              return amount == null ? 'Enter a positive fare' : null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Back'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(c, amount);
            },
            child: const Text('Send fare'),
          ),
        ],
      ),
    );
    if (mounted && value != null) await _act('propose', amount: value);
  }

  List<Widget> _tripTools(Map<String, dynamic> ride) {
    final status = ride['status'];
    final amount = ride['direct_paisa'] as int?;
    final active = status == 'accepted' || status == 'in_progress';
    final info = ride['driver_info'] as Map?;
    final gps = ride['driver_location'] as Map?;
    final point = gps == null
        ? null
        : LatLng(
            (gps['latitude'] as num).toDouble(),
            (gps['longitude'] as num).toDouble(),
          );
    return [
      if (active && !widget.driver && info != null) ...[
        ListTile(
          leading: const Icon(Icons.directions_car_outlined),
          title: Text(info['name'] ?? 'Assigned driver'),
          subtitle: Text(
            [
              info['vehicle'],
              info['colour'],
              info['plate'],
            ].whereType<String>().join(' · '),
          ),
        ),
        if (point == null || _locationStale)
          const Text('Waiting for a recent driver location')
        else ...[
          ListTile(
            leading: const Icon(Icons.my_location, color: Color(0xff087f5b)),
            title: const Text('Driver location'),
            subtitle: Text(
              '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)} · ${_locationTime(gps?["updated"])}',
            ),
          ),
          if (PickupMap.available)
            PickupMap(
              key: ValueKey(point),
              center: point,
              tracking: true,
              onMoved: (_) {},
            ),
        ],
      ],
      if (active && ride['negotiated'] == false) ...[
        if (amount != null)
          ListTile(
            title: Text(
              ride['direct_confirmed'] == true
                  ? 'Confirmed fare'
                  : 'Proposed fare',
            ),
            trailing: Text(_pkr(amount)),
          ),
        if (ride['direct_confirmed'] != true)
          if (widget.driver)
            OutlinedButton(
              onPressed: _saving ? null : _offer,
              child: Text(
                amount == null ? 'Propose fare' : 'Change proposed fare',
              ),
            )
          else if (amount != null)
            Wrap(
              children: [
                FilledButton(
                  onPressed: _saving
                      ? null
                      : () => _act('confirm', amount: amount),
                  child: const Text('Confirm fare'),
                ),
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => _act('decline', amount: amount),
                  child: const Text('Decline fare'),
                ),
              ],
            )
          else
            const Text('Waiting for the driver to propose a fare.'),
      ],
      if (status == 'requested' || status == 'accepted')
        TextButton(
          onPressed: _saving ? null : () => _act('cancel'),
          child: const Text('Cancel ride'),
        ),
      if (status == 'completed') ...[
        if (ride['cash_received_at'] != null)
          const ListTile(
            leading: Icon(Icons.check_circle_outline),
            title: Text('Driver confirmed cash received'),
          )
        else if (widget.driver &&
            (ride['negotiated'] == true || ride['direct_confirmed'] == true))
          OutlinedButton(
            onPressed: _saving ? null : () => _act('cash'),
            child: const Text('Record cash received'),
          ),
        if (!widget.driver) ...[
          const Text('Rate your trip'),
          Wrap(
            children: [
              for (var i = 1; i <= 5; i++)
                IconButton(
                  tooltip: 'Rate $i out of 5',
                  onPressed: _saving ? null : () => _act('rate', stars: i),
                  icon: Icon(
                    i <= (ride['customer_rating'] as int? ?? 0)
                        ? Icons.star
                        : Icons.star_border,
                  ),
                ),
            ],
          ),
        ],
      ],
    ];
  }

  @override
  void initState() {
    super.initState();
    _ride = _loadRide();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => _poll());
  }

  Future<_RideDetails> _loadRide() async {
    final ride = await widget.api.getRide(widget.rideId);
    final status = ride['status'];
    _active = const {'requested', 'accepted', 'in_progress'}.contains(status);
    _locationStale = false;
    final showCharges =
        mounted && (status == 'in_progress' || status == 'completed');
    return (
      ride: ride,
      waiting: showCharges ? _loadCharge(widget.api.waitingCharge) : null,
      destination: showCharges
          ? _loadCharge(widget.api.destinationChange)
          : null,
    );
  }

  Future<_ChargeResult> _loadCharge(
    Future<Map<String, dynamic>> Function(int) action,
  ) async {
    try {
      return (data: await action(widget.rideId), failed: false);
    } catch (_) {
      return (data: null, failed: true);
    }
  }

  void _refresh() {
    final ride = _loadRide();
    setState(() {
      _ride = ride;
    });
  }

  Future<void> _help() async {
    final key = GlobalKey<FormState>();
    var text = '';
    final send = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Trip support'),
        scrollable: true,
        content: Form(
          key: key,
          child: Column(
            children: [
              const Text(
                'For non-emergencies only. Never share verification codes or ID numbers.',
              ),
              TextFormField(
                minLines: 2,
                maxLines: 5,
                maxLength: 1000,
                decoration: const InputDecoration(
                  labelText: 'Describe the issue',
                ),
                onChanged: (v) => text = v.trim(),
                validator: (_) =>
                    text.length < 5 ? 'Enter at least 5 characters' : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) Navigator.pop(c, true);
            },
            child: const Text('Send'),
          ),
        ],
      ),
    );
    if (mounted && send == true && !_saving) {
      await _advance((id) => widget.api.requestHelp(id, text));
    }
  }

  Widget _support(List<dynamic> messages) => ExpansionTile(
    key: PageStorageKey('support-${widget.rideId}'),
    leading: const Icon(Icons.support_agent),
    title: const Text('Trip support'),
    children: [
      for (final m in messages)
        ListTile(
          title: Text(m['message'] as String),
          subtitle: Text(
            m['reply'] == null
                ? 'Waiting for support'
                : 'Support: ${m["reply"]}',
          ),
        ),
      if (!messages.any((m) => m['reply'] == null))
        OutlinedButton(
          onPressed: _saving ? null : _help,
          child: const Text('Ask for help'),
        ),
    ],
  );
  Future<void> _advance(Future<void> Function(int) action) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await action(widget.rideId);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        _refresh();
      }
    }
  }

  Future<void> _requestWaiting() async {
    final form = GlobalKey<FormState>();
    var text = '';
    final minutes = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Request waiting charge'),
        content: Form(
          key: form,
          child: TextFormField(
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Waiting minutes'),
            onChanged: (value) => text = value.trim(),
            validator: (_) {
              final number = int.tryParse(text);
              return number == null || number < 1 || number > 1440
                  ? 'Enter a whole number from 1 to 1440.'
                  : null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(context, int.parse(text));
              }
            },
            child: const Text('Send request'),
          ),
        ],
      ),
    );
    if (!mounted || minutes == null) return;
    await _advance((id) => widget.api.requestWaitingCharge(id, minutes));
  }

  Future<void> _proposeDestination() async {
    final form = GlobalKey<FormState>();
    var address = '';
    final proposed = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Propose new destination'),
        content: Form(
          key: form,
          child: TextFormField(
            autofocus: true,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'Full address and city',
            ),
            onChanged: (value) => address = value.trim(),
            validator: (_) => address.isEmpty ? 'Enter the new address.' : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(context, address);
              }
            },
            child: const Text('Send proposal'),
          ),
        ],
      ),
    );
    if (!mounted || proposed == null) return;
    await _advance((id) async {
      final point = await AddressLookup.destinationPoint(proposed);
      if (!mounted) return;
      if (point == null) {
        throw Exception('Enter a more specific destination address.');
      }
      await widget.api.proposeDestination(
        id,
        proposed,
        point.latitude,
        point.longitude,
      );
    });
  }

  Widget _destinationDetails(
    Future<_ChargeResult> future,
    String rideStatus,
  ) => FutureBuilder(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      final result = snapshot.requireData;
      if (result.failed) {
        return const Text(
          'Could not load destination changes. Refresh status to retry.',
        );
      }
      final data = result.data!;
      final request = data['request'] as Map<String, dynamic>?;
      final address = request?['proposed_dropoff'] as String?;
      if (request == null || address == null) {
        if (!widget.driver || data['can_request'] != true) {
          return const SizedBox.shrink();
        }
        if (!AddressLookup.available) {
          return const Text(
            'Use the Android app to look up and propose a new destination.',
          );
        }
        return OutlinedButton(
          onPressed: _saving ? null : _proposeDestination,
          child: const Text('Propose new destination'),
        );
      }

      final status = request['status'] as String;
      final nextFare = _pkr(request['fare_paisa'] as int);
      final currentFare = _pkr(data['original_fare_paisa'] as int);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            title: Text('New destination · $address'),
            subtitle: Text(
              'Original fare $currentFare · Revised fare $nextFare\n'
              '${switch (status) {
                'pending' => 'Awaiting customer approval',
                'approved' => 'Destination change approved',
                'declined' => 'Destination change declined',
                'expired' => 'Ride ended before approval',
                _ => status,
              }}',
            ),
          ),
          if (!widget.driver &&
              rideStatus == 'in_progress' &&
              status == 'pending')
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: _saving
                      ? null
                      : () => _advance(
                          (id) =>
                              widget.api.decideDestination(id, approve: true),
                        ),
                  child: Text('Approve destination · $nextFare'),
                ),
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => _advance(
                          (id) =>
                              widget.api.decideDestination(id, approve: false),
                        ),
                  child: const Text('Decline destination change'),
                ),
              ],
            ),
        ],
      );
    },
  );

  String _pkr(int paisa) => 'PKR ${(paisa / 100).toStringAsFixed(2)}';

  Widget _waitingDetails(Future<_ChargeResult> future, String rideStatus) =>
      FutureBuilder(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          final result = snapshot.requireData;
          if (result.failed) {
            return const Text(
              'Could not load waiting charges. Refresh status to retry.',
            );
          }
          final data = result.data!;
          final fare = data['fare_paisa'] as int?;
          if (fare == null) return const SizedBox.shrink();
          final request = data['request'] as Map<String, dynamic>?;
          final status = request?['status'] as String?;
          final amount = request?['amount_paisa'] as int?;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                title: const Text('Agreed fare'),
                trailing: Text(_pkr(fare)),
              ),
              if (request != null && amount != null)
                ListTile(
                  title: Text('Waiting charge · ${_pkr(amount)}'),
                  subtitle: Text(
                    '${request['minutes']} minutes · ${switch (status) {
                      'pending' => 'Awaiting customer approval',
                      'approved' => 'Approved by customer',
                      'declined' => 'Declined by customer',
                      'expired' => 'Ride ended before approval',
                      _ => status ?? '',
                    }}',
                  ),
                ),
              ListTile(
                title: const Text('Total payable'),
                trailing: Text(_pkr(data['total_paisa'] as int)),
              ),
              if (widget.driver && data['can_request'] == true)
                OutlinedButton(
                  onPressed: _saving ? null : _requestWaiting,
                  child: const Text('Request waiting charge'),
                ),
              if (!widget.driver &&
                  rideStatus == 'in_progress' &&
                  status == 'pending' &&
                  amount != null)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      onPressed: _saving
                          ? null
                          : () => _advance(
                              (id) => widget.api.decideWaitingCharge(
                                id,
                                approve: true,
                              ),
                            ),
                      child: Text('Approve ${_pkr(amount)}'),
                    ),
                    OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => _advance(
                              (id) => widget.api.decideWaitingCharge(
                                id,
                                approve: false,
                              ),
                            ),
                      child: const Text('Decline waiting charge'),
                    ),
                  ],
                ),
            ],
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ride details'),
        actions: [
          IconButton(
            onPressed: _saving ? null : _refresh,
            tooltip: 'Refresh status',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<_RideDetails>(
          future: _ride,
          builder: (context, snapshot) {
            if (!snapshot.hasData &&
                snapshot.connectionState != ConnectionState.done) {
              return const Center(
                child: RideFeedback('Loading trip…', loading: true),
              );
            }
            if (snapshot.hasError) {
              return Center(
                child: RideFeedback(
                  'Could not load this trip.',
                  retry: _refresh,
                ),
              );
            }
            final details = snapshot.requireData;
            final ride = details.ride;
            final status = ride['status'] as String;
            final latitude = ride['pickup_latitude'] as num?;
            final longitude = ride['pickup_longitude'] as num?;
            return ListView(
              padding: const EdgeInsets.all(24),
              children: [
                ListTile(
                  leading: const Icon(
                    Icons.trip_origin,
                    color: Color(0xff087f5b),
                  ),
                  title: const Text('Pickup'),
                  subtitle: Text(ride['pickup'] as String),
                ),
                if (latitude != null && longitude != null)
                  ListTile(
                    title: const Text('GPS pickup'),
                    subtitle: Text(
                      '${latitude.toStringAsFixed(5)}, '
                      '${longitude.toStringAsFixed(5)}',
                    ),
                  ),
                ListTile(
                  leading: const Icon(
                    Icons.location_on_outlined,
                    color: Color(0xff087f5b),
                  ),
                  title: const Text('Drop-off'),
                  subtitle: Text(ride['dropoff'] as String),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.route_outlined,
                    color: Color(0xff087f5b),
                  ),
                  title: const Text('Status'),
                  subtitle: Text(status.replaceAll('_', ' ')),
                ),
                ..._tripTools(ride),
                if (details.destination case final destination?)
                  _destinationDetails(destination, status),
                if (details.waiting case final waiting?)
                  _waitingDetails(waiting, status),
                if (widget.driver &&
                    status == 'accepted' &&
                    (ride['negotiated'] == true ||
                        ride['direct_confirmed'] == true))
                  FilledButton(
                    onPressed: _saving
                        ? null
                        : () => _advance(widget.api.start),
                    child: const Text('Start ride'),
                  ),
                if (widget.driver && status == 'in_progress')
                  FilledButton(
                    onPressed: _saving
                        ? null
                        : () => _advance(widget.api.complete),
                    child: const Text('Complete ride'),
                  ),
                if (ride['help'] case final List<dynamic> messages)
                  _support(messages),
              ],
            );
          },
        ),
      ),
    );
  }
}
