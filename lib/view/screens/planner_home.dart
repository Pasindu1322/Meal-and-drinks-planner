import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/saved_food_search.dart';
import '../../model/food.dart';
import '../../model/meal.dart';
import '../../viewmodel/food_search_view_model.dart';
import '../../viewmodel/planner_view_model.dart';
import '../widgets/manual_food_editor.dart';
import '../widgets/meal_editor.dart';
import '../widgets/nutrition_card.dart';
import 'daily_summary.dart';
import 'food_library.dart';
import 'meal_templates.dart';
import 'plan_day.dart';
import 'profile.dart';

String dayKey(DateTime date) => date.toIso8601String().split('T').first;

enum _PlannerTab {
  today('Today', 'Today', Icons.today_outlined),
  week('Weekly Planner', 'Plan', Icons.calendar_month_outlined),
  library('Food & Drink Library', 'Library', Icons.restaurant_menu),
  templates('Meal Templates', 'Templates', Icons.bookmarks_outlined),
  summary('Daily Summary', 'Summary', Icons.insights_outlined);

  const _PlannerTab(this.title, this.label, this.icon);

  final String title;
  final String label;
  final IconData icon;
}

enum _MealAction { toggleConsumed, saveTemplate, delete }

class PlannerHome extends ConsumerStatefulWidget {
  const PlannerHome({super.key, this.account, this.onSignOut});

  final User? account;
  final VoidCallback? onSignOut;

  @override
  ConsumerState<PlannerHome> createState() => _PlannerHomeState();
}

class _PlannerHomeState extends ConsumerState<PlannerHome> {
  final _query = TextEditingController();
  _PlannerTab _tab = _PlannerTab.today;
  DateTime _date = DateTime.now();
  String? _pendingSlot;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> search() async {
    FocusManager.instance.primaryFocus?.unfocus();
    await ref.read(foodSearchProvider.notifier).search(_query.text);
  }

  Future<void> _openProfile() async {
    final signOut = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          account: widget.account,
          canSignOut: widget.onSignOut != null,
        ),
      ),
    );
    if (mounted && signOut == true) widget.onSignOut?.call();
  }

  Future<void> addManually({Food? preset}) async {
    final result = await showDialog<(Food, bool)>(
      context: context,
      builder: (_) => ManualFoodEditor(
        initialName: preset?.name ?? _query.text.trim(),
        initialUnit: preset?.unit ?? 'g',
      ),
    );
    if (result == null || !mounted) return;
    final (food, addToPlan) = result;
    final saved = await _save(
      () => ref.read(plannerProvider.notifier).putFood(food),
      errorMessage: 'Could not save your food.',
    );
    if (!saved || !mounted) return;
    if (addToPlan) {
      await editMeal(food: food, slot: _pendingSlot);
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Saved to your library.')));
    }
  }

  Future<bool> _save(
    Future<void> Function() operation, {
    String errorMessage = 'Could not save your changes.',
  }) async {
    try {
      await operation();
      return true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorMessage)));
      }
      return false;
    }
  }

  Future<void> showFood(Food food) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(food.name, style: Theme.of(sheet).textTheme.headlineSmall),
              if (food.source case final source?)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    source,
                    style: Theme.of(sheet).textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: 12),
              NutritionCard(
                values: food.values,
                caption: 'Per 100 ${food.unit}',
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () {
                  Navigator.pop(sheet);
                  _save(() => ref.read(plannerProvider.notifier).putFood(food));
                },
                child: const Text('Save to library'),
              ),
              if (food.values.isEmpty)
                TextButton(
                  onPressed: () {
                    Navigator.pop(sheet);
                    addManually(preset: food);
                  },
                  child: const Text('Enter nutrition manually'),
                ),
              OutlinedButton(
                onPressed: () {
                  Navigator.pop(sheet);
                  editMeal(food: food, slot: _pendingSlot);
                },
                child: const Text('Add to plan'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> editMeal({
    Food? food,
    Meal? existing,
    Meal? template,
    String? slot,
  }) async {
    final data = ref.read(plannerProvider).requireValue;
    final items = {for (final item in data.foods) item.id: item};
    final initial = existing?.food ?? template?.food ?? food;
    if (initial != null) items[initial.id] = initial;
    if (items.isEmpty) {
      setState(() {
        _pendingSlot = slot;
        _tab = _PlannerTab.library;
      });
      return;
    }
    final result = await showDialog<Meal>(
      context: context,
      builder: (context) => MealEditor(
        foods: items.values.toList(),
        day: dayKey(_date),
        existing: existing,
        template: template,
        initial: initial,
        initialSlot: slot,
      ),
    );
    if (result != null && mounted) {
      _pendingSlot = null;
      await _save(() => ref.read(plannerProvider.notifier).putMeal(result));
    }
  }

  Widget mealTile(Meal meal, {required bool template}) {
    final controller = ref.read(plannerProvider.notifier);
    return Card(
      child: ListTile(
        leading: Icon(
          meal.slot == 'Drink'
              ? Icons.local_drink_outlined
              : Icons.restaurant_outlined,
        ),
        title: Text(meal.food.name),
        subtitle: Text(
          '${meal.slot} · ${pretty(meal.amount)} ${meal.food.unit}${meal.eaten && !template ? ' · Consumed' : ''}',
        ),
        onTap: template
            ? () => editMeal(template: meal)
            : () => editMeal(existing: meal),
        trailing: PopupMenuButton<_MealAction>(
          onSelected: (action) {
            _save(
              () => switch (action) {
                _MealAction.delete =>
                  template
                      ? controller.removeTemplate(meal.id)
                      : controller.removeMeal(meal.id),
                _MealAction.saveTemplate => controller.putTemplate(
                  meal.copyWith(id: newId(), eaten: false),
                ),
                _MealAction.toggleConsumed => controller.putMeal(
                  meal.copyWith(eaten: !meal.eaten),
                ),
              },
            );
          },
          itemBuilder: (_) => [
            if (!template)
              PopupMenuItem(
                value: _MealAction.toggleConsumed,
                child: Text(
                  meal.eaten ? 'Mark as planned' : 'Mark as consumed',
                ),
              ),
            if (!template)
              const PopupMenuItem(
                value: _MealAction.saveTemplate,
                child: Text('Save as template'),
              ),
            const PopupMenuItem(
              value: _MealAction.delete,
              child: Text('Delete'),
            ),
          ],
        ),
      ),
    );
  }

  Widget dateSelector() => OutlinedButton.icon(
    icon: const Icon(Icons.calendar_today_outlined),
    label: Text(MaterialLocalizations.of(context).formatFullDate(_date)),
    onPressed: () async {
      final date = await showDatePicker(
        context: context,
        initialDate: _date,
        firstDate: DateTime(2020),
        lastDate: DateTime(2100),
      );
      if (date != null && mounted) setState(() => _date = date);
    },
  );

  Widget content(PlannerData data) {
    final searchState = ref.watch(foodSearchProvider);
    final showingToday = _tab == _PlannerTab.today;
    final showingWeek = _tab == _PlannerTab.week;
    final selectedDate = showingToday ? DateTime.now() : _date;
    final date = dayKey(selectedDate);
    final meals = data.meals.where((meal) => meal.day == date).toList();

    return switch (_tab) {
      _PlannerTab.library => FoodLibrary(
        query: _query,
        search: search,
        searching: searchState.searching,
        error: searchState.error,
        results: searchState.online,
        savedMatches: findSavedFoods(searchState.query, data.foods),
        searched: searchState.query.isNotEmpty,
        onAddManually: addManually,
        saved: data.foods,
        onSelect: showFood,
        onRemove: (food) =>
            _save(() => ref.read(plannerProvider.notifier).removeFood(food.id)),
      ),
      _PlannerTab.templates => MealTemplates(
        onOpenPlanner: () => setState(() => _tab = _PlannerTab.week),
        tiles: [
          for (final meal in data.templates) mealTile(meal, template: true),
        ],
      ),
      _PlannerTab.summary => DailySummary(
        dateSelector: dateSelector(),
        meals: meals,
      ),
      _PlannerTab.today || _PlannerTab.week => PlanDay(
        date: selectedDate,
        dateSelector: showingWeek ? dateSelector() : null,
        onDateSelected: showingWeek
            ? (date) => setState(() => _date = date)
            : null,
        meals: meals,
        mealTile: (meal) => mealTile(meal, template: false),
        onAdd: (slot) {
          if (showingToday) _date = DateTime.now();
          editMeal(slot: slot);
        },
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final planner = ref.watch(plannerProvider);
    final sync = ref.watch(plannerSyncStateProvider).valueOrNull;
    return Scaffold(
      appBar: AppBar(
        title: Text(_tab.title, style: const TextStyle(fontSize: 26)),
        actions: [
          IconButton(
            onPressed: _openProfile,
            tooltip: 'Profile',
            icon: const Icon(Icons.account_circle_outlined),
          ),
        ],
      ),
      body: planner.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: OutlinedButton(
            onPressed: () {
              ref.invalidate(plannerSyncStateProvider);
              ref.invalidate(plannerProvider);
            },
            child: const Text('Retry loading saved plans'),
          ),
        ),
        data: (data) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (sync != null) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  sync.failed || !sync.connected
                      ? Icons.cloud_off_outlined
                      : Icons.cloud_outlined,
                ),
                title: Text(
                  sync.failed
                      ? 'Sync failed. Changes are saved on this device.'
                      : !sync.connected
                      ? 'Offline. Changes will sync when connected.'
                      : sync.pending > 0 || !sync.receivedCloudData
                      ? 'Syncing planner…'
                      : 'Planner synced',
                ),
                trailing: sync.failed
                    ? TextButton(
                        onPressed: ref.read(plannerSyncProvider)?.retry,
                        child: const Text('Retry'),
                      )
                    : null,
              ),
              if (sync.canImport)
                OutlinedButton(
                  onPressed: sync.receivedCloudData
                      ? () {
                          final store = ref.read(plannerSyncProvider)!;
                          _save(store.importLegacy);
                        }
                      : null,
                  child: const Text('Import plans saved on this device'),
                ),
            ],
            content(data),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab.index,
        onDestinationSelected: (index) => setState(() {
          _pendingSlot = null;
          _tab = _PlannerTab.values[index];
        }),
        destinations: [
          for (final tab in _PlannerTab.values)
            NavigationDestination(icon: Icon(tab.icon), label: tab.label),
        ],
      ),
    );
  }
}
