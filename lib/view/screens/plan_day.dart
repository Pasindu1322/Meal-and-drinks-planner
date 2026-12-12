import 'package:flutter/material.dart';

import '../../model/meal.dart';
import '../widgets/meal_editor.dart';
import '../widgets/planner_visuals.dart';

class PlanDay extends StatelessWidget {
  const PlanDay({
    super.key,
    required this.date,
    this.dateSelector,
    this.onDateSelected,
    required this.meals,
    required this.mealTile,
    required this.onAdd,
  });

  final DateTime date;
  final Widget? dateSelector;
  final ValueChanged<DateTime>? onDateSelected;
  final List<Meal> meals;
  final Widget Function(Meal meal) mealTile;
  final void Function(String? slot) onAdd;

  IconData _slotIcon(String slot) => switch (slot) {
    'Breakfast' => Icons.wb_twilight_outlined,
    'Lunch' => Icons.lunch_dining_outlined,
    'Dinner' => Icons.dinner_dining_outlined,
    'Snack' => Icons.cookie_outlined,
    _ => Icons.local_drink_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final local = MaterialLocalizations.of(context);
    final weekly = onDateSelected != null;
    final firstDay = DateTime(
      date.year,
      date.month,
      date.day - date.weekday + 1,
    );
    final completed = meals.where((meal) => meal.eaten).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlannerBanner(
          image: weekly ? weeklyMealPhoto : tablePhoto,
          title: weekly ? 'Your week, planned' : local.formatMediumDate(date),
          detail: weekly
              ? 'Choose a day to plan its meals.'
              : '${meals.length} planned  ·  $completed consumed',
          compact: weekly,
        ),
        if (weekly) ...[
          const SizedBox(height: 16),
          dateSelector!,
          const SizedBox(height: 10),
          Row(
            children: [
              for (var offset = 0; offset < 7; offset++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: offset == 6 ? 0 : 4),
                    child: _WeekDate(
                      date: DateTime(
                        firstDay.year,
                        firstDay.month,
                        firstDay.day + offset,
                      ),
                      selected: offset + 1 == date.weekday,
                      onTap: onDateSelected!,
                    ),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        FilledButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('Add food or drink'),
          onPressed: () => onAdd(null),
        ),
        const SizedBox(height: 24),
        SectionTitle(
          weekly
              ? 'Meals for ${local.formatShortMonthDay(date)}'
              : 'Meal schedule',
        ),
        for (final slot in slots) ...[
          _MealSlot(
            title: slot,
            icon: _slotIcon(slot),
            meals: meals.where((meal) => meal.slot == slot).toList(),
            mealTile: mealTile,
            onAdd: () => onAdd(slot),
          ),
          const SizedBox(height: 9),
        ],
      ],
    );
  }
}

class _WeekDate extends StatelessWidget {
  const _WeekDate({
    required this.date,
    required this.selected,
    required this.onTap,
  });
  final DateTime date;
  final bool selected;
  final ValueChanged<DateTime> onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final local = MaterialLocalizations.of(context);
    final label = local.narrowWeekdays[date.weekday % 7];
    return Semantics(
      button: true,
      selected: selected,
      onTap: () => onTap(date),
      label: local.formatFullDate(date),
      excludeSemantics: true,
      child: Material(
        color: selected ? colors.primary : colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onTap(date),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    color: selected
                        ? colors.onPrimary
                        : colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${date.day}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: selected ? colors.onPrimary : colors.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MealSlot extends StatelessWidget {
  const _MealSlot({
    required this.title,
    required this.icon,
    required this.meals,
    required this.mealTile,
    required this.onAdd,
  });
  final String title;
  final IconData icon;
  final List<Meal> meals;
  final Widget Function(Meal) mealTile;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: Column(
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 13),
            leading: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Icon(icon, color: colors.onPrimaryContainer, size: 20),
              ),
            ),
            title: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              meals.isEmpty
                  ? 'No entries yet'
                  : '${meals.length} ${meals.length == 1 ? 'entry' : 'entries'}',
            ),
            trailing: IconButton.filledTonal(
              onPressed: onAdd,
              tooltip: 'Add to $title',
              icon: const Icon(Icons.add, size: 19),
            ),
            onTap: meals.isEmpty ? onAdd : null,
          ),
          if (meals.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Column(children: meals.map(mealTile).toList()),
            ),
        ],
      ),
    );
  }
}
