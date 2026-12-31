import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class PickupMap extends StatelessWidget {
  const PickupMap({
    super.key,
    required this.center,
    required this.onMoved,
    this.tracking = false,
  });

  static const _configured = String.fromEnvironment('MAP_TILE_URL');
  static bool get _trial =>
      kDebugMode && !kIsWeb && Platform.isAndroid && _configured.isEmpty;
  static String get _tiles =>
      _trial ? 'https://tile.openstreetmap.org/{z}/{x}/{y}.png' : _configured;
  static String get _attribution => _trial
      ? '© OpenStreetMap contributors'
      : const String.fromEnvironment('MAP_TILE_ATTRIBUTION');

  static bool get available {
    final uri = Uri.tryParse(_tiles);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        _tiles.contains('{z}') &&
        _tiles.contains('{x}') &&
        _tiles.contains('{y}') &&
        _attribution.trim().isNotEmpty;
  }

  final bool tracking;
  final LatLng center;
  final ValueChanged<LatLng> onMoved;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!tracking) const Text('Move the map to place the pin.'),
        const SizedBox(height: 8),
        SizedBox(
          width: 320,
          height: 200,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Stack(
              fit: StackFit.expand,
              children: [
                FlutterMap(
                  options: MapOptions(
                    initialCenter: center,
                    initialZoom: 16,
                    minZoom: 3,
                    maxZoom: 19,
                    interactionOptions: InteractionOptions(
                      flags: tracking
                          ? InteractiveFlag.none
                          : InteractiveFlag.drag |
                                InteractiveFlag.pinchZoom |
                                InteractiveFlag.doubleTapZoom,
                    ),
                    onPositionChanged: (camera, hasGesture) {
                      if (hasGesture) onMoved(camera.center);
                    },
                  ),
                  children: [
                    TileLayer(
                      urlTemplate: _tiles,
                      userAgentPackageName: const String.fromEnvironment(
                        'AMAN_APPLICATION_ID',
                        defaultValue: 'com.example.aman_drive.trial',
                      ),
                    ),
                    SimpleAttributionWidget(source: Text(_attribution)),
                  ],
                ),
                IgnorePointer(
                  child: Center(
                    child: CircleAvatar(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xff006b50),
                      child: Icon(
                        tracking ? Icons.directions_car : Icons.location_on,
                        semanticLabel: tracking
                            ? 'Driver location'
                            : 'Pickup pin',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
