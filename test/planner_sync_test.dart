import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:meal_and_drinks_planner/data/planner_records.dart';
import 'package:meal_and_drinks_planner/data/planner_remote.dart';
import 'package:meal_and_drinks_planner/data/planner_sync_store.dart';
import 'package:meal_and_drinks_planner/model/food.dart';
import 'package:meal_and_drinks_planner/model/meal.dart';

const food = Food('food', 'Rice', 'g', {});
const first = Meal('one', food, '2026-12-11', 'Lunch', 100, false);
const edited = Meal('one', food, '2026-12-11', 'Lunch', 200, true);
const second = Meal('two', food, '2026-12-11', 'Dinner', 120, false);

String body(Meal meal) => jsonEncode(meal.toJson());

class TestRemote implements PlannerRemote {
  final connection = StreamController<bool>.broadcast();
  final snapshots = StreamController<Map<String, String>>.broadcast();
  final writes = <Map<String, String?>>[];
  final acknowledgments = <Completer<void>>[];

  @override
  Stream<bool> get connections => connection.stream;

  @override
  Stream<Map<String, String>> get records => snapshots.stream;

  @override
  Future<void> update(Map<String, String?> changes) {
    writes.add(changes);
    final acknowledgment = Completer<void>();
    acknowledgments.add(acknowledgment);
    return acknowledgment.future;
  }

  void finish(int write, Map<String, String> serverRecords) {
    snapshots.add(serverRecords);
    acknowledgments[write].complete();
  }
}

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  test(
    'offline edits and deletes survive a restart and merge with cloud data',
    () async {
      String? cache;
      final remote = TestRemote();
      PlannerSyncStore open() => PlannerSyncStore(
        remote: remote,
        readCache: () async => cache,
        writeCache: (value) async => cache = value,
        readLegacy: () async => const PlannerData(),
      );
      final original = open();
      await original.start();
      await original.apply({
        mealPath(first.id): body(edited),
        mealPath('deleted'): null,
      });
      expect(remote.writes, isEmpty);
      expect((await original.states.first).data.meals.single.amount, 200);
      original.close();

      final restarted = open();
      addTearDown(restarted.close);
      await restarted.start();
      expect((await restarted.states.first).pending, 2);
      remote.connection.add(true);
      remote.snapshots.add({
        mealPath(first.id): body(first),
        mealPath(second.id): body(second),
        mealPath('deleted'): body(first),
      });
      await settle();
      expect(remote.writes.single, {
        mealPath(first.id): body(edited),
        mealPath('deleted'): null,
      });
      expect(
        (await restarted.states.first).data.meals.map((meal) => meal.amount),
        unorderedEquals([200, 120]),
      );
      remote.finish(0, {
        mealPath(first.id): body(edited),
        mealPath(second.id): body(second),
      });
      await settle();
      expect((await restarted.states.first).pending, 0);
    },
  );

  test(
    'retains newer edits and retries rejected writes without data loss',
    () async {
      final remote = TestRemote();
      final store = PlannerSyncStore(
        remote: remote,
        readCache: () async => null,
        writeCache: (_) async {},
        readLegacy: () async => const PlannerData(),
      );
      addTearDown(store.close);
      await store.start();
      remote.connection.add(true);
      remote.snapshots.add({});
      await settle();
      await store.apply({mealPath(first.id): body(first)});
      await store.apply({mealPath(first.id): body(edited)});
      remote.finish(0, {mealPath(first.id): body(first)});
      await settle();
      expect(remote.writes[1], {mealPath(first.id): body(edited)});
      remote.acknowledgments[1].completeError(StateError('write rejected'));
      await settle();
      final failed = await store.states.first;
      expect(failed.failed, isTrue);
      expect(failed.pending, 1);
      expect(failed.data.meals.single.amount, 200);
      store.retry();
      expect(remote.writes[2], remote.writes[1]);
      remote.finish(2, {mealPath(first.id): body(edited)});
      await settle();
      expect((await store.states.first).pending, 0);
    },
  );

  test(
    'imports existing device data once and preserves known cloud records',
    () async {
      final remote = TestRemote();
      final store = PlannerSyncStore(
        remote: remote,
        readCache: () async => null,
        writeCache: (_) async {},
        readLegacy: () async => const PlannerData(meals: [first, second]),
      );
      addTearDown(store.close);
      await store.start();
      expect((await store.states.first).canImport, isTrue);
      remote.connection.add(true);
      remote.snapshots.add({mealPath(edited.id): body(edited)});
      await settle();
      await store.importLegacy();
      await store.importLegacy();
      expect(remote.writes.single, {mealPath(second.id): body(second)});
      expect((await store.states.first).canImport, isFalse);
      remote.finish(0, {
        mealPath(edited.id): body(edited),
        mealPath(second.id): body(second),
      });
      await settle();
      expect(
        (await store.states.first).data.meals.map((meal) => meal.amount),
        unorderedEquals([200, 120]),
      );
    },
  );
}
