import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../model/food.dart';
import '../model/meal.dart';

class LocalPlannerStore {
  LocalPlannerStore({SharedPreferencesAsync? preferences, String? databasePath})
    : _preferences = preferences ?? SharedPreferencesAsync(),
      _databasePath = databasePath;

  final SharedPreferencesAsync _preferences;
  final String? _databasePath;

  static const _key = 'planner.v1';
  static const _table = 'planner_snapshots';

  Future<Database?> _openDatabase() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS &&
            defaultTargetPlatform != TargetPlatform.macOS)) {
      return null;
    }
    final path = _databasePath ?? '${await getDatabasesPath()}/planner.db';
    return openDatabase(
      path,
      version: 1,
      onCreate: (db, _) => db.execute(
        'CREATE TABLE $_table ('
        'storage_key TEXT NOT NULL PRIMARY KEY, '
        'snapshot TEXT NOT NULL'
        ')',
      ),
    );
  }

  Future<String?> _read(String key) async {
    final db = await _openDatabase();
    if (db == null) return _preferences.getString(key);

    return db.transaction((transaction) async {
      final rows = await transaction.query(
        _table,
        columns: ['snapshot'],
        where: 'storage_key = ?',
        whereArgs: [key],
        limit: 1,
      );
      if (rows.isNotEmpty) return rows.single['snapshot'] as String;

      // Copy the old snapshot the first time this key is opened.
      final legacy = await _preferences.getString(key);
      if (legacy != null) {
        await transaction.insert(_table, {
          'storage_key': key,
          'snapshot': legacy,
        });
      }
      return legacy;
    });
  }

  Future<void> _write(String key, String snapshot) async {
    final db = await _openDatabase();
    if (db == null) {
      await _preferences.setString(key, snapshot);
      return;
    }

    await db.insert(_table, {
      'storage_key': key,
      'snapshot': snapshot,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<String?> readSyncCache(String uid) => _read('planner.sync.v1.$uid');

  Future<void> writeSyncCache(String uid, String snapshot) =>
      _write('planner.sync.v1.$uid', snapshot);

  Future<PlannerData> load() async {
    final raw = await _read(_key);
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

  Future<void> save(PlannerData data) => _write(
    _key,
    jsonEncode({
      'foods': data.foods.map((food) => food.toJson()).toList(),
      'meals': data.meals.map((meal) => meal.toJson()).toList(),
      'templates': data.templates.map((meal) => meal.toJson()).toList(),
    }),
  );
}
