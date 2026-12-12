import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local_planner_store.dart';
import '../data/planner_records.dart';
import '../data/planner_sync_store.dart';
import '../model/food.dart';
import '../model/meal.dart';

final plannerSyncProvider = Provider<PlannerSyncStore?>(
  (ref) => null,
  dependencies: const [],
);

final plannerSyncStateProvider = StreamProvider<PlannerSyncState?>((
  ref,
) async* {
  final store = ref.watch(plannerSyncProvider);
  if (store == null) return;
  await store.start();
  yield* store.states;
}, dependencies: [plannerSyncProvider]);

final plannerProvider = StreamNotifierProvider<PlannerViewModel, PlannerData>(
  PlannerViewModel.new,
  dependencies: [plannerSyncProvider],
);

class PlannerViewModel extends StreamNotifier<PlannerData> {
  final _store = LocalPlannerStore();
  Future<void> _pendingWrite = Future<void>.value();

  @override
  Stream<PlannerData> build() async* {
    final sync = ref.watch(plannerSyncProvider);
    if (sync == null) {
      yield await _store.load();
    } else {
      await sync.start();
      yield* sync.states.map((snapshot) => snapshot.data);
    }
  }

  Future<void> putFood(Food food) =>
      _write(foodPath(food.id), jsonEncode(food.toJson()));

  Future<void> removeFood(String id) => _write(foodPath(id), null);

  Future<void> putMeal(Meal meal) =>
      _write(mealPath(meal.id), jsonEncode(meal.toJson()));

  Future<void> removeMeal(String id) => _write(mealPath(id), null);

  Future<void> putTemplate(Meal meal) =>
      _write(templatePath(meal.id), jsonEncode(meal.toJson()));

  Future<void> removeTemplate(String id) => _write(templatePath(id), null);

  Future<void> _write(String path, String? value) {
    final sync = ref.read(plannerSyncProvider);
    if (sync != null) return sync.apply({path: value});

    final operation = _pendingWrite.then((_) async {
      final next = decodePlannerRecords(
        applyPlannerChanges(encodePlannerRecords(state.requireValue), {
          path: value,
        }),
      );
      await _store.save(next);
      state = AsyncData(next);
    });
    _pendingWrite = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }
}
