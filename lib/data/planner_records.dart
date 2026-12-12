import 'dart:convert';

import '../model/food.dart';
import '../model/meal.dart';

String foodPath(String id) => 'foods/r_$id';
String mealPath(String id) => 'meals/r_$id';
String templatePath(String id) => 'templates/r_$id';

Map<String, String> encodePlannerRecords(PlannerData data) => {
  for (final food in data.foods) foodPath(food.id): jsonEncode(food.toJson()),
  for (final meal in data.meals) mealPath(meal.id): jsonEncode(meal.toJson()),
  for (final meal in data.templates)
    templatePath(meal.id): jsonEncode(meal.toJson()),
};

PlannerData decodePlannerRecords(Map<String, String> records) {
  final foods = <Food>[];
  final meals = <Meal>[];
  final templates = <Meal>[];
  for (final entry in records.entries) {
    final value = jsonDecode(entry.value) as Map<String, dynamic>;
    if (entry.key.startsWith('foods/')) {
      foods.add(Food.fromJson(value));
    } else if (entry.key.startsWith('meals/')) {
      meals.add(Meal.fromJson(value));
    } else if (entry.key.startsWith('templates/')) {
      templates.add(Meal.fromJson(value));
    }
  }
  return PlannerData(foods: foods, meals: meals, templates: templates);
}

Map<String, String> applyPlannerChanges(
  Map<String, String> records,
  Map<String, String?> changes,
) {
  final result = Map.of(records);
  for (final entry in changes.entries) {
    if (entry.value case final value?) {
      result[entry.key] = value;
    } else {
      result.remove(entry.key);
    }
  }
  return result;
}
