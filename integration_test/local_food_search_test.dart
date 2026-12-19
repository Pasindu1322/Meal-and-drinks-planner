import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:meal_and_drinks_planner/data/local_planner_store.dart';
import 'package:meal_and_drinks_planner/data/planner_records.dart';
import 'package:meal_and_drinks_planner/data/planner_remote.dart';
import 'package:meal_and_drinks_planner/data/planner_sync_store.dart';
import 'package:meal_and_drinks_planner/model/food.dart';
import 'package:meal_and_drinks_planner/model/meal.dart';
import 'package:meal_and_drinks_planner/view/screens/planner_home.dart';
import 'package:meal_and_drinks_planner/viewmodel/planner_view_model.dart';
import 'package:sqflite/sqflite.dart';

class _OfflineRemote extends PlannerRemote {
  @override
  Stream<bool> get connections => Stream.value(false);

  @override
  Stream<Map<String, String>> get records => const Stream.empty();

  @override
  Future<void> update(String path, String? value, String? previous) async {
    fail('The offline test must keep changes on the device.');
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'searches Excel and saved foods offline without importing the workbook',
    (tester) async {
      const food = Food('rice', 'Cooked red rice', 'g', {});
      const drink = Food('tea', 'කිරි තේ', 'ml', {});
      final suffix = DateTime.now().microsecondsSinceEpoch;
      final uid = 'food-search-test-$suffix';
      final path = '${await getDatabasesPath()}/food-search-test-$suffix.db';
      final local = LocalPlannerStore(databasePath: path);
      addTearDown(() => deleteDatabase(path));
      await local.writeSyncCache(
        uid,
        jsonEncode({
          'records': encodePlannerRecords(
            const PlannerData(foods: [food, drink]),
          ),
          'pending': {},
          'imported': true,
        }),
      );
      final store = PlannerSyncStore(
        remote: _OfflineRemote(),
        readCache: () => local.readSyncCache(uid),
        writeCache: (value) => local.writeSyncCache(uid, value),
        readLegacy: () async => const PlannerData(),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            plannerSyncProvider.overrideWith((ref) {
              ref.onDispose(store.close);
              return store;
            }),
          ],
          child: const MaterialApp(home: PlannerHome()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();
      expect(find.text(food.name), findsOneWidget);
      expect(find.text(drink.name), findsOneWidget);

      Future<void> search(String query) async {
        final field = find.byType(TextField);
        final button = find.widgetWithText(FilledButton, 'Search');
        await tester.ensureVisible(field);
        // Set the query without the emulator keyboard.
        tester.widget<TextField>(field).controller!.text = query;
        await tester.pumpAndSettle();
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      await search(' RED ri ');
      expect(find.text(food.name), findsOneWidget);
      expect(find.text(drink.name), findsNothing);
      await search('කිරි');
      expect(find.text(drink.name), findsOneWidget);
      expect(find.text(food.name), findsNothing);

      await search('white rice cooked no added fat');
      final rice = find.text('Rice, white, cooked, no added fat');
      expect(rice, findsOneWidget);
      await tester.ensureVisible(rice);
      await tester.tap(rice);
      await tester.pumpAndSettle();
      expect(find.text('129 kcal'), findsOneWidget);
      expect(find.text('2.67 g'), findsOneWidget);
      expect(find.text('245 mg'), findsOneWidget);
      await tester.tap(find.text('Add to plan'));
      await tester.pumpAndSettle();
      expect(find.text('Portion (g)'), findsOneWidget);
      final portion = find.byType(TextField).last;
      tester.widget<TextField>(portion).controller!.text = '200';
      tester.widget<TextField>(portion).onChanged!('200');
      await tester.pumpAndSettle();
      expect(find.text('258 kcal'), findsOneWidget);
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lunch').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      await search('black tea hot leaf');
      final tea = find.text('Tea, hot, leaf, black');
      expect(tea, findsOneWidget);
      await tester.ensureVisible(tea);
      await tester.tap(tea);
      await tester.pumpAndSettle();
      expect(find.text('Per 100 ml'), findsOneWidget);
      expect(find.text('1 kcal'), findsOneWidget);
      Navigator.pop(tester.element(find.text('Add to plan')));
      await tester.pumpAndSettle();

      await search('zzunknownitem');
      expect(find.text('No matches found.'), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PlannerHome)),
      );
      await container
          .read(plannerProvider.notifier)
          .putFood(const Food('manual:bread', 'Bread', 'g', {}));
      await tester.pumpAndSettle();
      await search('brea');
      expect(find.text('Bread'), findsOneWidget);
      expect(find.text('No matches found.'), findsNothing);
      expect(find.textContaining('Online search'), findsNothing);
      expect(find.text('Online results'), findsNothing);

      await search('');
      expect(find.text(food.name), findsOneWidget);
      expect(find.text(drink.name), findsOneWidget);
      expect(find.text('Bread'), findsOneWidget);
      final snapshot = jsonDecode((await local.readSyncCache(uid))!) as Map;
      expect(snapshot['records'], hasLength(2));
      final pending = snapshot['pending'] as Map;
      expect(pending, hasLength(2));
      expect(pending[foodPath('manual:bread')], contains('"name":"Bread"'));
      final savedMeal = pending.entries.singleWhere(
        (entry) => (entry.key as String).startsWith('meals/'),
      );
      final meal = Meal.fromJson(jsonDecode(savedMeal.value as String));
      expect(meal.food.id, 'fndds_56205008');
      expect(meal.amount, 200);
      expect(meal.slot, 'Lunch');
      expect(meal.food.values[Nutrient.energy], 129);
    },
  );
}
