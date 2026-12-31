import 'package:flutter/material.dart';

import 'ride_api.dart';

class CustomerPayments extends StatefulWidget {
  const CustomerPayments({super.key, required this.api});
  final RideApi api;

  @override
  State<CustomerPayments> createState() => _CustomerPaymentsState();
}

class _CustomerPaymentsState extends State<CustomerPayments> {
  late final _trips = widget.api.list(driver: false);
  final _charges = <int, Future<Map<String, dynamic>>>{};

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Payment History')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _trips,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text('Could not load trips. Please reopen to retry.'),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final trips = snapshot.requireData
              .where((r) => r['status'] == 'completed')
              .toList();
          if (trips.isEmpty) {
            return const Center(child: Text('No completed trips yet.'));
          }
          return ListView.builder(
            itemCount: trips.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Completed trip charges include approved waiting fees. Cash status is recorded by your driver.',
                  ),
                );
              }
              final ride = trips[index - 1];
              final id = ride['id'] as int;
              return ListTile(
                title: Text('${ride["pickup"]} → ${ride["dropoff"]}'),
                subtitle: Text(
                  ride['cash_received_at'] == null
                      ? 'Trip #$id · Cash unconfirmed'
                      : 'Trip #$id · Cash received',
                ),
                trailing: FutureBuilder<Map<String, dynamic>>(
                  future: _charges.putIfAbsent(
                    id,
                    () => widget.api.waitingCharge(id),
                  ),
                  builder: (context, charge) {
                    if (charge.connectionState != ConnectionState.done) {
                      return const Text('…');
                    }
                    final paisa = charge.data?['total_paisa'] as int?;
                    return Text(
                      paisa == null
                          ? 'Unavailable'
                          : 'PKR ${(paisa / 100).toStringAsFixed(2)}',
                    );
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}
