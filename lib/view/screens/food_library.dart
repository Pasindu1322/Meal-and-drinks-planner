import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/saved_food_search.dart';
import '../../model/food.dart';
import '../../viewmodel/planner_view_model.dart';
import '../widgets/planner_visuals.dart';

class FoodLibrary extends ConsumerWidget {
  const FoodLibrary({
    super.key,
    required this.query,
    required this.search,
    required this.saved,
    required this.searchQuery,
    required this.onAddManually,
    required this.onSelect,
    required this.onEdit,
    required this.onRemove,
  });

  final TextEditingController query;
  final VoidCallback search;
  final List<Food> saved;
  final String searchQuery;
  final VoidCallback onAddManually;
  final ValueChanged<Food> onSelect;
  final ValueChanged<Food> onEdit;
  final ValueChanged<Food> onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(catalogSearchProvider(searchQuery));
    final searched = searchQuery.isNotEmpty;
    final personal = searched ? findSavedFoods(searchQuery, saved) : saved;
    final results = catalog.valueOrNull ?? const <Food>[];

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: _searchForm()),
        if (personal.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SectionTitle('Saved items')),
          _items(personal, removable: true),
          const SliverToBoxAdapter(child: SizedBox(height: 18)),
        ],
        if (catalog.isLoading)
          const SliverToBoxAdapter(child: LinearProgressIndicator())
        else if (catalog.hasError)
          SliverToBoxAdapter(
            child: OutlinedButton(
              onPressed: () => ref.invalidate(foodCatalogProvider),
              child: const Text('Retry loading the offline food list'),
            ),
          )
        else if (results.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: SectionTitle(searched ? 'Search results' : 'Foods & drinks'),
          ),
          _items(results, removable: false),
        ] else if (personal.isEmpty)
          const SliverToBoxAdapter(
            child: Card(
              child: ListTile(
                leading: Icon(Icons.search_off),
                title: Text('No matches found.'),
                subtitle: Text('Try another name or add the item manually.'),
              ),
            ),
          ),
      ],
    );
  }

  Widget _searchForm() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const PlannerBanner(
        image: juicePhoto,
        title: 'Explore foods & drinks',
        detail: 'Search foods and drinks offline.',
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
      FilledButton(onPressed: search, child: const Text('Search')),
      const SizedBox(height: 20),
      OutlinedButton.icon(
        onPressed: onAddManually,
        icon: const Icon(Icons.add),
        label: const Text('Add manually'),
      ),
      const SizedBox(height: 22),
    ],
  );

  // Only build cards that are near the screen.
  Widget _items(List<Food> items, {required bool removable}) =>
      SliverList.builder(
        itemCount: items.length,
        itemBuilder: (context, index) {
          final food = items[index];
          return Card(
            child: ListTile(
              leading: Icon(
                food.isDrink
                    ? Icons.local_drink_outlined
                    : Icons.restaurant_outlined,
              ),
              title: Text(food.name),
              subtitle: Text('Nutrition per 100 ${food.unit}'),
              onTap: () => onSelect(food),
              trailing: removable
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Edit saved item',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => onEdit(food),
                        ),
                        IconButton(
                          tooltip: 'Remove saved item',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => onRemove(food),
                        ),
                      ],
                    )
                  : const Icon(Icons.chevron_right),
            ),
          );
        },
      );
}
