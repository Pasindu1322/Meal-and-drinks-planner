import 'package:flutter/material.dart';

import '../../model/food.dart';
import '../widgets/nutrition_card.dart';
import '../widgets/planner_visuals.dart';

class FoodLibrary extends StatelessWidget {
  const FoodLibrary({
    super.key,
    required this.query,
    required this.search,
    required this.searching,
    required this.error,
    required this.results,
    required this.savedMatches,
    required this.searched,
    required this.onAddManually,
    required this.saved,
    required this.onSelect,
    required this.onRemove,
  });

  final TextEditingController query;
  final VoidCallback search;
  final bool searching;
  final String? error;
  final List<Food> results;
  final List<Food> savedMatches;
  final bool searched;
  final VoidCallback onAddManually;
  final List<Food> saved;
  final ValueChanged<Food> onSelect;
  final ValueChanged<Food> onRemove;

  static const _suggestions = [
    ('Noodles', Icons.dinner_dining_outlined),
    ('Cappuccino', Icons.local_cafe_outlined),
    ('Sushi', Icons.set_meal_outlined),
    ('Cooked rice', Icons.rice_bowl_outlined),
    ('Orange juice', Icons.local_drink_outlined),
    ('Eggs', Icons.egg_outlined),
    ('Banana', Icons.eco_outlined),
  ];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const PlannerBanner(
        image: juicePhoto,
        title: 'Explore foods & drinks',
        detail: 'Look up nutrition by name.',
        compact: true,
      ),
      const SizedBox(height: 16),
      TextField(
        controller: query,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => search(),
        decoration: const InputDecoration(
          labelText: 'Search foods or drinks',
          prefixIcon: Icon(Icons.search),
        ),
      ),
      const SizedBox(height: 9),
      FilledButton(
        onPressed: searching ? null : search,
        child: const Text('Search'),
      ),
      if (searching) ...[
        const SizedBox(height: 10),
        const LinearProgressIndicator(),
      ],
      if (error != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      const SizedBox(height: 20),
      if (!searched) ...[
        const SectionTitle('Quick searches'),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final (name, icon) in _suggestions)
              ActionChip(
                avatar: Icon(icon, size: 17),
                label: Text(name),
                onPressed: () {
                  query.text = name;
                  FocusManager.instance.primaryFocus?.unfocus();
                  search();
                },
              ),
          ],
        ),
        const SizedBox(height: 22),
      ],
      if (savedMatches.isNotEmpty) ...[
        const SectionTitle('Saved matches'),
        for (final food in savedMatches)
          Card(
            child: _FoodRow(food: food, onTap: () => onSelect(food)),
          ),
        const SizedBox(height: 18),
      ],
      if (results.isNotEmpty) ...[
        const SectionTitle('Online results'),
        for (final food in results)
          Card(
            child: _FoodRow(
              food: food,
              onTap: () => onSelect(food),
              showNutritionPreview: true,
            ),
          ),
        const SizedBox(height: 18),
      ],
      if (searched && !searching && savedMatches.isEmpty && results.isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            error == null
                ? 'No matching food found.'
                : 'No saved matches found.',
          ),
        ),
      OutlinedButton.icon(
        onPressed: onAddManually,
        icon: const Icon(Icons.add),
        label: const Text('Add manually'),
      ),
      const SizedBox(height: 22),
      const SectionTitle('Saved items'),
      if (saved.isEmpty)
        const Card(
          child: ListTile(
            contentPadding: EdgeInsets.symmetric(horizontal: 15, vertical: 6),
            leading: Icon(Icons.bookmark_add_outlined),
            title: Text('Your library is empty'),
            subtitle: Text('Save a search result to use it offline.'),
          ),
        ),
      for (final food in saved)
        Card(
          child: _FoodRow(
            food: food,
            onTap: () => onSelect(food),
            onRemove: () => onRemove(food),
          ),
        ),
    ],
  );
}

class _FoodRow extends StatelessWidget {
  const _FoodRow({
    required this.food,
    required this.onTap,
    this.onRemove,
    this.showNutritionPreview = false,
  });
  final Food food;
  final VoidCallback onTap;
  final VoidCallback? onRemove;
  final bool showNutritionPreview;

  String get _subtitle {
    final basis = 'Nutrition per 100 ${food.unit}';
    if (!showNutritionPreview) return basis;
    final calories = food.values[Nutrient.energy];
    final sugar = food.values[Nutrient.sugar];
    return [
      basis,
      if (calories != null) '${pretty(calories)} kcal',
      if (sugar != null) '${pretty(sugar)} g sugar',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(
      food.isDrink ? Icons.local_drink_outlined : Icons.restaurant_outlined,
    ),
    title: Text(food.name),
    subtitle: Text(_subtitle),
    onTap: onTap,
    trailing: onRemove == null
        ? const Icon(Icons.chevron_right)
        : IconButton(
            tooltip: 'Remove saved item',
            icon: const Icon(Icons.delete_outline),
            onPressed: onRemove,
          ),
  );
}
