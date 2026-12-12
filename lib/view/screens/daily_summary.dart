import 'package:flutter/material.dart';

import '../../model/food.dart';
import '../../model/meal.dart';
import '../widgets/nutrition_card.dart';
import '../widgets/planner_visuals.dart';

class DailySummary extends StatelessWidget {
  const DailySummary({
    super.key,
    required this.dateSelector,
    required this.meals,
  });

  final Widget dateSelector;
  final List<Meal> meals;

  Map<Nutrient, double> totals(List<Meal> meals) => {
    for (final nutrient in Nutrient.values)
      if (meals.isNotEmpty &&
          meals.every((meal) => meal.food.values.containsKey(nutrient)))
        nutrient: meals.fold<double>(
          0,
          (sum, meal) => sum + meal.food.values[nutrient]! * meal.amount / 100,
        ),
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PlannerBanner(
        image: juicePhoto,
        title: 'Nutrition overview',
        detail:
            '${meals.length} planned  ·  ${meals.where((meal) => meal.eaten).length} consumed',
        compact: true,
      ),
      const SizedBox(height: 16),
      dateSelector,
      const SizedBox(height: 18),
      if (meals.isEmpty)
        const Card(
          child: ListTile(
            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            leading: Icon(Icons.insights_outlined),
            title: Text('No nutrition totals for this day'),
            subtitle: Text(
              'Add an item to your plan to see its nutrition here.',
            ),
          ),
        )
      else ...[
        NutritionCard(values: totals(meals), caption: 'Planned'),
        if (meals.any((meal) => meal.eaten))
          NutritionCard(
            values: totals(meals.where((meal) => meal.eaten).toList()),
            caption: 'Consumed',
          )
        else
          const Card(
            child: ListTile(
              leading: Icon(Icons.check_circle_outline),
              title: Text('No items marked as consumed'),
            ),
          ),
      ],
    ],
  );
}
