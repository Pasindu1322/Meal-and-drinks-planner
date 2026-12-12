import 'package:flutter_test/flutter_test.dart';
import 'package:meal_and_drinks_planner/data/saved_food_search.dart';
import 'package:meal_and_drinks_planner/model/food.dart';

void main() {
  test('searches saved and manually entered foods only', () {
    final drink = Food.fromJson(
      const Food('manual:1', 'කිරි තේ', 'ml', {Nutrient.sugar: 5}).toJson(),
    );
    expect(findSavedFoods('කිරි', [drink]).single.values[Nutrient.sugar], 5);
    expect(findSavedFoods('කොත්තු', [drink]), isEmpty);
  });
}
