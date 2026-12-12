import 'package:flutter/material.dart';

import '../../model/food.dart';

String pretty(double amount) =>
    amount.toStringAsFixed(amount == amount.roundToDouble() ? 0 : 1);

class NutritionCard extends StatelessWidget {
  const NutritionCard({
    super.key,
    required this.values,
    required this.caption,
    this.scale = 1,
  });
  final Map<Nutrient, double> values;
  final String caption;
  final double scale;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(caption, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final nutrient in Nutrient.values)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(nutrient.label),
                  Text(
                    values[nutrient] == null
                        ? 'Unavailable'
                        : '${pretty(values[nutrient]! * scale)} ${nutrient.unit}',
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}
