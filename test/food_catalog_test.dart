import 'package:flutter_test/flutter_test.dart';
import 'package:meal_and_drinks_planner/data/food_catalog.dart';
import 'package:meal_and_drinks_planner/data/saved_food_search.dart';
import 'package:meal_and_drinks_planner/model/food.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<Food> foods;
  setUpAll(() async {
    foods = await loadFoodCatalog();
  });

  test('loads all Excel rows, including the first and last food codes', () {
    expect(foods.length, 5431);
    expect(foods.map((food) => food.id).toSet(), hasLength(5431));
    expect(foods.first.id, 'fndds_11100000');
    expect(foods.last.id, 'fndds_99998210');
    expect(foods.every((food) => food.values.length == 7), isTrue);
  });

  test('common searches bring the matching food or drink to the top', () {
    for (final query in ['rice', 'bread', 'tea', 'milk', 'coffee']) {
      final results = findSavedFoods(query, foods);
      expect(results.first.name.toLowerCase(), startsWith(query));
    }
    expect(findSavedFoods('zzunknownitem', foods), isEmpty);
  });

  test('the full nutrient totals match the workbook after portion scaling', () {
    // Calculated independently from the original workbook and drink weights.
    const totals = {
      Nutrient.energy: 1082529.105,
      Nutrient.protein: 44335.66345,
      Nutrient.carbs: 113369.103292,
      Nutrient.sugar: 37247.347617,
      Nutrient.fiber: 9479.677,
      Nutrient.fat: 50476.85385,
      Nutrient.sodium: 1828423.8325,
    };
    for (final entry in totals.entries) {
      final sum = foods.fold<double>(
        0,
        (total, food) => total + food.values[entry.key]!,
      );
      expect(sum, closeTo(entry.value, 0.00001), reason: entry.key.name);
    }
  });

  test('keeps the seven nutrition values from the cooked white rice row', () {
    final rice = findSavedFoods(
      'WHITE ri',
      foods,
    ).singleWhere((food) => food.id == 'fndds_56205008');
    expect(rice.name, 'Rice, white, cooked, no added fat');
    expect(rice.unit, 'g');
    expect(rice.isDrink, isFalse);
    expect(rice.values, {
      Nutrient.energy: 129,
      Nutrient.protein: 2.67,
      Nutrient.carbs: 27.99,
      Nutrient.sugar: 0.05,
      Nutrient.fiber: 0.4,
      Nutrient.fat: 0.28,
      Nutrient.sodium: 245,
    });
  });

  test('uses specific weights for drinks and keeps grams without a weight', () {
    final milk = foods.singleWhere((food) => food.name == 'Milk, whole');
    expect(milk.isDrink, isTrue);
    expect(milk.unit, 'ml');
    expect(milk.values[Nutrient.energy], closeTo(61 * 30.5 / 30, 0.00001));
    final tea = findSavedFoods(
      'black tea',
      foods,
    ).singleWhere((food) => food.name == 'Tea, hot, leaf, black');
    expect(tea.unit, 'ml');
    expect(tea.values[Nutrient.energy], 1);
    expect(tea.values[Nutrient.sugar], 0);
    final concentrate = foods.singleWhere(
      (food) => food.id == 'fndds_92511000',
    );
    expect(concentrate.unit, 'g');
    expect(concentrate.isDrink, isTrue);
  });
}
