import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/meal_summary_api.dart';
import '../../data/planner_sync_store.dart';
import '../../model/food.dart';
import '../../model/meal.dart';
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

enum _MealAction { edit, toggleConsumed, saveTemplate, addToPlan, delete }

class PlannerHome extends ConsumerStatefulWidget {
  const PlannerHome({super.key, this.account, this.onSignOut});

  final User? account;
  final VoidCallback? onSignOut;

  @override
  ConsumerState<PlannerHome> createState() => _PlannerHomeState();
}

class _PlannerHomeState extends ConsumerState<PlannerHome> {
  final _query = TextEditingController();
  final _mealSummaryApi = MealSummaryApi();
  String _searchQuery = '';
  _PlannerTab _tab = _PlannerTab.today;
  DateTime _date = DateTime.now();
  String? _pendingSlot;

  @override
  void initState() {
    super.initState();
    // Start reading the food list before the library opens.
    ref.read(foodCatalogProvider);
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void search() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _searchQuery = _query.text.trim());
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

  Future<void> editFood(Food food) async {
    final result = await showDialog<(Food, bool)>(
      context: context,
      builder: (_) => ManualFoodEditor(
        initialName: food.name,
        initialUnit: food.unit,
        initialFood: food,
      ),
    );
    if (result == null || !mounted) return;
    final (updated, addToPlan) = result;
    final saved = await _save(
      () => ref.read(plannerProvider.notifier).putFood(updated, original: food),
      errorMessage: 'Could not update your food.',
    );
    if (!saved || !mounted) return;
    if (addToPlan) {
      await editMeal(food: updated, slot: _pendingSlot);
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Updated your library.')));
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
              if (food.values.isEmpty)
                TextButton(
                  onPressed: () {
                    Navigator.pop(sheet);
                    addManually(preset: food);
                  },
                  child: const Text('Enter nutrition manually'),
                ),
              FilledButton(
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
    // Open the library first if there is no food to plan.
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
    if (result == null || !mounted) return;
    _pendingSlot = null;
    final controller = ref.read(plannerProvider.notifier);
    if (template == null) {
      await _save(() => controller.putMeal(result, original: existing));
    } else {
      final updated = result.copyWith(eaten: false);
      await _save(() => controller.putTemplate(updated, original: template));
    }
  }

  Future<void> _addTemplateToPlan(Meal template) async {
    final date = await _pickDate();
    if (date == null || !mounted) return;

    // Each use creates a new planned meal and keeps the template.
    final meal = Meal(
      newId(),
      template.food,
      dayKey(date),
      template.slot,
      template.amount,
      false,
    );
    final saved = await _save(
      () => ref.read(plannerProvider.notifier).putMeal(meal),
    );
    if (!saved || !mounted) return;
    setState(() {
      _date = date;
      _tab = _PlannerTab.week;
    });
  }

  Widget mealTile(Meal meal, {required bool template}) {
    final controller = ref.read(plannerProvider.notifier);
    final status = meal.eaten && !template ? ' · Consumed' : '';

    void editItem() {
      if (template) {
        editMeal(template: meal);
      } else {
        editMeal(existing: meal);
      }
    }

    return Card(
      child: ListTile(
        leading: Icon(
          meal.slot == 'Drink'
              ? Icons.local_drink_outlined
              : Icons.restaurant_outlined,
        ),
        title: Text(meal.food.name),
        subtitle: Text(
          '${meal.slot} · ${pretty(meal.amount)} ${meal.food.unit}$status',
        ),
        onTap: editItem,
        trailing: PopupMenuButton<_MealAction>(
          onSelected: (action) {
            switch (action) {
              case _MealAction.edit:
                editItem();
              case _MealAction.addToPlan:
                _addTemplateToPlan(meal);
              case _MealAction.delete:
                _save(
                  () => template
                      ? controller.removeTemplate(meal.id, original: meal)
                      : controller.removeMeal(meal.id, original: meal),
                );
              case _MealAction.saveTemplate:
                final copy = meal.copyWith(id: newId(), eaten: false);
                _save(() => controller.putTemplate(copy));
              case _MealAction.toggleConsumed:
                final updated = meal.copyWith(eaten: !meal.eaten);
                _save(() => controller.putMeal(updated, original: meal));
            }
          },
          itemBuilder: (_) => [
            if (template)
              const PopupMenuItem(
                value: _MealAction.addToPlan,
                child: Text('Add to plan'),
              ),
            const PopupMenuItem(value: _MealAction.edit, child: Text('Edit')),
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

  Future<DateTime?> _pickDate() {
    final first = DateTime(2020);
    final last = DateTime(2100);
    var initial = DateUtils.dateOnly(_date);
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;
    return showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
    );
  }

  Widget dateSelector() => OutlinedButton.icon(
    icon: const Icon(Icons.calendar_today_outlined),
    label: Text(MaterialLocalizations.of(context).formatFullDate(_date)),
    onPressed: () async {
      final date = await _pickDate();
      if (date != null && mounted) setState(() => _date = date);
    },
  );

  Widget content(PlannerData data) {
    final showingToday = _tab == _PlannerTab.today;
    final showingWeek = _tab == _PlannerTab.week;
    final selectedDate = showingToday ? DateTime.now() : _date;
    final date = dayKey(selectedDate);
    final meals = data.meals.where((meal) => meal.day == date).toList();

    return switch (_tab) {
      _PlannerTab.library => FoodLibrary(
        query: _query,
        search: search,
        saved: data.foods,
        searchQuery: _searchQuery,
        onAddManually: addManually,
        onSelect: showFood,
        onEdit: editFood,
        onRemove: (food) => _save(
          () => ref
              .read(plannerProvider.notifier)
              .removeFood(food.id, original: food),
        ),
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
        fetchOnlineSummary: _mealSummaryApi.summarize,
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

  String _syncMessage(PlannerSyncState sync) {
    final error = sync.error;
    if (error != null) {
      if (sync.pending == 0) return error;
      return '$error Changes saved on this device.';
    }
    if (!sync.connected) return 'Offline. Changes will sync when connected.';
    if (sync.pending > 0 || !sync.receivedCloudData) return 'Syncing planner…';
    return sync.notice ?? 'Planner synced';
  }

  Widget _plannerBody(PlannerData data) {
    final sync = ref.watch(plannerSyncStateProvider).valueOrNull;
    final header = <Widget>[
      if (sync != null) ...[
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            sync.failed || !sync.connected
                ? Icons.cloud_off_outlined
                : Icons.cloud_outlined,
          ),
          title: Text(_syncMessage(sync)),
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
    ];
    final page = content(data);
    return CustomScrollView(
      key: ValueKey(_tab),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(20),
          sliver: SliverMainAxisGroup(
            slivers: [
              if (header.isNotEmpty) SliverList.list(children: header),
              if (_tab == _PlannerTab.library)
                page
              else
                SliverToBoxAdapter(child: page),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final planner = ref.watch(plannerProvider);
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
        data: _plannerBody,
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
