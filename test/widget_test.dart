import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meal_and_drinks_planner/view/widgets/nutrition_card.dart';
import 'package:meal_and_drinks_planner/model/food.dart';

void main() {
  testWidgets('Nutrition card scales values and marks missing nutrients', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NutritionCard(
            caption: 'Selected portion',
            values: {Nutrient.energy: 130, Nutrient.sugar: 2},
            scale: 1.5,
          ),
        ),
      ),
    );
    expect(find.text('195 kcal'), findsOneWidget);
    expect(find.text('3 g'), findsOneWidget);
    expect(find.text('Unavailable'), findsNWidgets(5));
  });
}
