import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meal_and_drinks_planner/data/meal_summary_api.dart';
import 'package:meal_and_drinks_planner/model/food.dart';
import 'package:meal_and_drinks_planner/model/meal.dart';
import 'package:meal_and_drinks_planner/view/screens/daily_summary.dart';

const rice = Food('rice', 'Rice', 'g', {Nutrient.energy: 129});
const bread = Food('bread', 'Bread', 'g', {Nutrient.energy: 250});
const lunch = Meal('one', rice, '2026-12-13', 'Lunch', 100, false);

MealSummaryResult totals(double kcal) => MealSummaryResult(
  plannedMeals: 1,
  plannedTotals: {Nutrient.energy: kcal},
  consumedMeals: 0,
  consumedTotals: {},
);

Widget summary(Meal meal, Future<MealSummaryResult> result) {
  return MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: DailySummary(
          dateSelector: Text(meal.day),
          meals: [meal],
          fetchOnlineSummary: (_) => result,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('a late reply cannot replace the new day’s totals', (
    tester,
  ) async {
    const next = Meal('two', bread, '2026-12-14', 'Lunch', 100, false);
    final first = Completer<MealSummaryResult>();
    await tester.pumpWidget(summary(lunch, first.future));
    await tester.tap(find.text('Get online summary'));
    await tester.pump();

    await tester.pumpWidget(summary(next, Future.value(totals(250))));
    await tester.tap(find.text('Get online summary'));
    await tester.pumpAndSettle();
    expect(find.text('250 kcal'), findsOneWidget);

    first.complete(totals(129));
    await tester.pumpAndSettle();
    expect(find.text('129 kcal'), findsNothing);
    expect(find.text('250 kcal'), findsOneWidget);
  });

  testWidgets('a synced food change clears totals even with the same portion', (
    tester,
  ) async {
    final result = Future.value(totals(129));
    await tester.pumpWidget(summary(lunch, result));
    await tester.tap(find.text('Get online summary'));
    await tester.pumpAndSettle();

    // A sync refresh may return the same meal in a new object.
    await tester.pumpWidget(summary(Meal.fromJson(lunch.toJson()), result));
    expect(find.text('129 kcal'), findsOneWidget);

    const edited = Meal('one', bread, '2026-12-13', 'Lunch', 100, false);
    await tester.pumpWidget(summary(edited, Future.value(totals(250))));
    expect(find.text('129 kcal'), findsNothing);
    expect(find.text('Online summary not loaded'), findsOneWidget);
    await tester.tap(find.text('Get online summary'));
    await tester.pumpAndSettle();
    expect(find.text('250 kcal'), findsOneWidget);
  });
}
