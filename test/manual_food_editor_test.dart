import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meal_and_drinks_planner/model/food.dart';
import 'package:meal_and_drinks_planner/view/widgets/manual_food_editor.dart';

void main() {
  testWidgets('a dish with unknown nutrition can be saved for planning', (
    tester,
  ) async {
    (Food, bool)? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showDialog<(Food, bool)>(
                  context: context,
                  builder: (_) =>
                      const ManualFoodEditor(initialName: 'Homemade curry'),
                );
              },
              child: const Text('Open editor'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save & add to plan'));
    await tester.pumpAndSettle();
    expect(result?.$1.name, 'Homemade curry');
    expect(result?.$1.values, isEmpty);
    expect(result?.$2, isTrue);
  });
  testWidgets('keeps entered nutrition and leaves blank values unavailable', (
    tester,
  ) async {
    (Food, bool)? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showDialog<(Food, bool)>(
                  context: context,
                  builder: (_) =>
                      const ManualFoodEditor(initialName: 'Homemade soup'),
                );
              },
              child: const Text('Open editor'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Calories (kcal)'),
      '85',
    );
    await tester.tap(find.text('Save & add to plan'));
    await tester.pumpAndSettle();
    final saved = Food.fromJson(result!.$1.toJson());
    expect(saved.values[Nutrient.energy], 85);
    expect(saved.values[Nutrient.sugar], isNull);
  });

  testWidgets('loads and updates an existing saved food', (tester) async {
    const existing = Food('manual:existing', 'Homemade soup', 'g', {
      Nutrient.energy: 85,
      Nutrient.sodium: 120,
    }, source: 'Entered manually');
    (Food, bool)? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showDialog<(Food, bool)>(
                  context: context,
                  builder: (_) => ManualFoodEditor(
                    initialName: existing.name,
                    initialFood: existing,
                  ),
                );
              },
              child: const Text('Open editor'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    expect(find.text('Edit saved food'), findsOneWidget);
    expect(
      find.widgetWithText(TextFormField, 'Calories (kcal)'),
      findsOneWidget,
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Calories (kcal)'),
      '110',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(result?.$1.id, existing.id);
    expect(result?.$1.name, existing.name);
    expect(result?.$1.values[Nutrient.energy], 110);
    expect(result?.$1.values[Nutrient.sodium], 120);
    expect(result?.$2, isFalse);
  });
}
