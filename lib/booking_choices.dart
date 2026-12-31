import 'package:flutter/material.dart';

const bookingModes = {
  'local_city': 'Local City',
  'city_to_city': 'City to City',
};

const bookingVehicles = {
  'bike': 'Bike',
  'rickshaw': 'Rickshaw',
  'non_ac_car': 'Non-AC Car',
  'ac_car': 'AC Car',
  'loader_rickshaw': 'Loader Rickshaw',
  'shehzore': 'Shehzore / Cargo',
};

class VehicleChoices extends StatelessWidget {
  const VehicleChoices({super.key, required this.selected, this.onSelected});

  final String? selected;
  final ValueChanged<String>? onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 520 ? 3 : 2;
        final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final vehicle in bookingVehicles.entries)
              SizedBox(
                width: width,
                child: ChoiceChip(
                  selected: selected == vehicle.key,
                  showCheckmark: false,
                  backgroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  side: BorderSide(
                    color: selected == vehicle.key
                        ? colors.primary
                        : const Color(0xffd9e8e0),
                    width: selected == vehicle.key ? 2 : 1,
                  ),
                  selectedColor: colors.secondaryContainer,
                  onSelected: onSelected == null
                      ? null
                      : (_) => onSelected!(vehicle.key),
                  label: Column(
                    children: [
                      Stack(
                        alignment: Alignment.topRight,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.asset(
                              'assets/vehicles/${vehicle.key}.jpg',
                              height: 70,
                              width: double.infinity,
                              fit: BoxFit.contain,
                              excludeFromSemantics: true,
                            ),
                          ),
                          if (selected == vehicle.key)
                            Icon(
                              Icons.check_circle,
                              color: colors.primary,
                              size: 19,
                            ),
                        ],
                      ),
                      Text(vehicle.value, textAlign: TextAlign.center),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
