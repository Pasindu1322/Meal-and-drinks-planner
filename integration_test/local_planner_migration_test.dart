import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:meal_and_drinks_planner/data/local_planner_store.dart';
import 'package:meal_and_drinks_planner/model/food.dart';
import 'package:meal_and_drinks_planner/model/meal.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

class _TestPreferences extends SharedPreferencesAsync {
  _TestPreferences(this.prefix);

  final String prefix;

  @override
  Future<String?> getString(String key) => super.getString('$prefix.$key');

  @override
  Future<void> setString(String key, String value) =>
      super.setString('$prefix.$key', value);

  @override
  Future<void> remove(String key) => super.remove('$prefix.$key');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('moves local plans and each account cache to SQLite', (_) async {
    const localKey = 'planner.v1';
    const firstKey = 'planner.sync.v1.first';
    const secondKey = 'planner.sync.v1.second';
    const food = Food('tea', 'Tea', 'ml', {Nutrient.energy: 10});
    const meal = Meal('meal', food, '2026-12-13', 'Drink', 100, false);
    const edited = Meal('meal', food, '2026-12-13', 'Drink', 150, true);
    const template = Meal('template', food, '2026-12-13', 'Drink', 200, false);

    final suffix = DateTime.now().microsecondsSinceEpoch;
    final prefs = _TestPreferences('sqlite-migration-test-$suffix');
    final dbPath = '${await getDatabasesPath()}/planner-test-$suffix.db';
    addTearDown(() async {
      await deleteDatabase(dbPath);
      for (final key in [localKey, firstKey, secondKey]) {
        await prefs.remove(key);
      }
    });

    final local = jsonEncode({
      'foods': [food.toJson()],
      'meals': [meal.toJson()],
      'templates': [template.toJson()],
    });
    final first = jsonEncode({
      'records': {'meals/meal': jsonEncode(meal.toJson())},
      'pending': {
        'meals/meal': jsonEncode(edited.toJson()),
        'meals/deleted': null,
      },
      'imported': true,
    });
    final second = jsonEncode({
      'records': {'foods/tea': jsonEncode(food.toJson())},
      'pending': <String, String?>{},
      'imported': false,
    });
    await prefs.setString(localKey, local);
    await prefs.setString(firstKey, first);
    await prefs.setString(secondKey, second);

    final original = LocalPlannerStore(
      preferences: prefs,
      databasePath: dbPath,
    );
    final migrated = await original.load();
    expect(migrated.foods.single.toJson(), food.toJson());
    expect(migrated.meals.single.toJson(), meal.toJson());
    expect(migrated.templates.single.toJson(), template.toJson());
    expect(await original.readSyncCache('first'), first);
    expect(await original.readSyncCache('second'), second);
    expect(await original.readSyncCache('missing'), isNull);

    await original.save(const PlannerData(foods: [food], meals: [edited]));
    final synced = jsonEncode({
      'records': {'meals/meal': jsonEncode(edited.toJson())},
      'pending': <String, String?>{},
      'imported': true,
    });
    await original.writeSyncCache('first', synced);

    await (await openDatabase(dbPath)).close();
    final reopened = LocalPlannerStore(
      preferences: prefs,
      databasePath: dbPath,
    );
    final saved = await reopened.load();
    expect(saved.meals.single.toJson(), edited.toJson());
    expect(saved.foods.single.toJson(), food.toJson());
    expect(saved.templates, isEmpty);
    expect(await reopened.readSyncCache('first'), synced);
    expect(await reopened.readSyncCache('second'), second);
    expect(await prefs.getString(localKey), local);
    expect(await prefs.getString(firstKey), first);
  });
}
