import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meal_and_drinks_planner/data/planner_records.dart';
import 'package:meal_and_drinks_planner/data/planner_remote.dart';
import 'package:meal_and_drinks_planner/data/planner_sync_store.dart';
import 'package:meal_and_drinks_planner/model/food.dart';
import 'package:meal_and_drinks_planner/model/meal.dart';
import 'package:meal_and_drinks_planner/view/screens/planner_home.dart';
import 'package:meal_and_drinks_planner/viewmodel/planner_view_model.dart';

class _Offline extends PlannerRemote {
  @override
  Stream<bool> get connections => Stream.value(false);

  @override
  Stream<Map<String, String>> get records => const Stream.empty();

  @override
  Future<void> update(String key, String? value, String? previous) async {
    fail('Offline changes should wait for a connection.');
  }
}

void main() {
  testWidgets('reuse a template offline without editing the original', (
    tester,
  ) async {
    const food = Food('rice', 'Rice', 'g', {Nutrient.energy: 129});
    const template = Meal('saved', food, '2026-01-03', 'Breakfast', 125, true);
    const data = PlannerData(templates: [template]);
    String cache = jsonEncode({
      'records': encodePlannerRecords(data),
      'pending': {},
      'imported': true,
    });
    final store = PlannerSyncStore(
      remote: _Offline(),
      readCache: () async => cache,
      writeCache: (value) async => cache = value,
      readLegacy: () async => const PlannerData(),
    );
    addTearDown(store.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          plannerSyncProvider.overrideWithValue(store),
          foodCatalogProvider.overrideWith((ref) async => [food]),
        ],
        child: const MaterialApp(home: PlannerHome()),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tap(Finder item) async {
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Templates'));
    await tap(find.byTooltip('Show menu'));
    await tap(find.text('Add to plan'));
    final labels = MaterialLocalizations.of(
      tester.element(find.byType(DatePickerDialog)),
    );
    await tap(find.text(labels.cancelButtonLabel));
    expect(jsonDecode(cache)['pending'], isEmpty);

    await tap(find.byTooltip('Show menu'));
    await tap(find.text('Add to plan'));
    final today = DateTime.now();
    final date = DateTime(today.year, today.month, today.day == 1 ? 2 : 1);
    await tap(
      find.descendant(
        of: find.byType(CalendarDatePicker),
        matching: find.text('${date.day}'),
      ),
    );
    await tap(find.text(labels.okButtonLabel));

    expect(find.text('Weekly Planner'), findsOneWidget);
    expect(find.text('Rice'), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlannerHome)),
      listen: false,
    );
    final planner = container.read(plannerProvider).requireValue;
    final meal = planner.meals.single;
    expect(meal.id, isNot(template.id));
    expect(meal.day, dayKey(date));
    expect(meal.amount, template.amount);
    expect(meal.slot, template.slot);
    expect(meal.eaten, isFalse);
    expect(meal.food.toJson(), food.toJson());
    expect(planner.templates.single.toJson(), template.toJson());
    expect(jsonDecode(cache)['pending'], {
      mealPath(meal.id): jsonEncode(meal.toJson()),
    });
  });
}
