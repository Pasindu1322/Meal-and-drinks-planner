import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../model/food.dart';
import '../model/meal.dart';

class LocalPlannerStore {
  final _preferences = SharedPreferencesAsync();
  static const _key = 'planner.v1';

  Future<String?> readSyncCache(String uid) =>
      _preferences.getString('planner.sync.v1.$uid');

  Future<void> writeSyncCache(String uid, String snapshot) =>
      _preferences.setString('planner.sync.v1.$uid', snapshot);

  Future<PlannerData> load() async {
    final raw = await _preferences.getString(_key);
    if (raw == null) return const PlannerData();
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return PlannerData(
      foods: (json['foods'] as List)
          .map((item) => Food.fromJson(item))
          .toList(),
      meals: (json['meals'] as List)
          .map((item) => Meal.fromJson(item))
          .toList(),
      templates: (json['templates'] as List)
          .map((item) => Meal.fromJson(item))
          .toList(),
    );
  }

  Future<void> save(PlannerData data) => _preferences.setString(
    _key,
    jsonEncode({
      'foods': data.foods.map((food) => food.toJson()).toList(),
      'meals': data.meals.map((meal) => meal.toJson()).toList(),
      'templates': data.templates.map((meal) => meal.toJson()).toList(),
    }),
  );
}
