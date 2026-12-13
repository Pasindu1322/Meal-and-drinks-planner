import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meal_and_drinks_planner/model/food.dart';
import 'package:meal_and_drinks_planner/model/meal.dart';
import 'package:meal_and_drinks_planner/view/widgets/meal_editor.dart';

void main() {
  const bread = Food('bread', 'Bread, white', 'g', {});
  Future<void> openEditor(
    WidgetTester tester,
    ValueChanged<Meal?> onClose, {
    String? initialSlot,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => onClose(
                await showDialog<Meal>(
                  context: context,
                  builder: (_) => MealEditor(
                    foods: const [bread],
                    day: '2026-12-01',
                    initialSlot: initialSlot,
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('requires choosing a category when adding from the library', (
    tester,
  ) async {
    Meal? result;
    await openEditor(tester, (meal) => result = meal);
    final save = find.widgetWithText(FilledButton, 'Save');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(find.text('Choose a meal category'), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Breakfast').last);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(result?.slot, 'Breakfast');
  });

  testWidgets('preselects the category of the meal add button', (tester) async {
    Meal? result;
    await openEditor(tester, (meal) => result = meal, initialSlot: 'Dinner');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(result?.slot, 'Dinner');
  });
}
