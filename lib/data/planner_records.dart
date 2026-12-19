import 'dart:convert';
import 'dart:math';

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
    final value = entry.value;
    if (value == null) {
      result.remove(entry.key);
    } else {
      result[entry.key] = value;
    }
  }
  return result;
}

// Keep meal copies in Templates so daily totals stay the same.
MapEntry<String, String> conflictCopy(String key, String local) {
  final data = jsonDecode(local) as Map<String, dynamic>;
  final isFood = key.startsWith('foods/');
  final food = isFood ? data : data['food'] as Map<String, dynamic>;
  final time = DateTime.now().microsecondsSinceEpoch;
  final suffix = Random.secure().nextInt(1 << 30);
  final id = 'copy_${time}_$suffix';
  data['id'] = id;
  food['name'] = 'Conflict copy - ${food['name']}';
  final path = isFood ? foodPath(id) : templatePath(id);
  return MapEntry(path, jsonEncode(data));
}
