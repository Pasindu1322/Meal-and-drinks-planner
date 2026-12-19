import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/food_catalog.dart';
import '../data/local_planner_store.dart';
import '../data/planner_records.dart';
import '../data/planner_sync_store.dart';
import '../data/saved_food_search.dart';
import '../model/food.dart';
import '../model/meal.dart';

// Read the bundled workbook once. It stays separate from account data.
final foodCatalogProvider = FutureProvider<List<Food>>(
  (ref) => loadFoodCatalog(),
);

final catalogSearchProvider = Provider.autoDispose
    .family<AsyncValue<List<Food>>, String>(
      (ref, query) => ref
          .watch(foodCatalogProvider)
          .whenData(
            (items) => query.isEmpty ? items : findSavedFoods(query, items),
          ),
    );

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
  // Signed-in users already have a store for their account.
  late final _store = LocalPlannerStore();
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

  Future<void> putFood(Food food, {Food? original}) =>
      _write(foodPath(food.id), food.toJson(), original?.toJson());

  Future<void> removeFood(String id, {Food? original}) =>
      _write(foodPath(id), null, original?.toJson());

  Future<void> putMeal(Meal meal, {Meal? original}) =>
      _write(mealPath(meal.id), meal.toJson(), original?.toJson());

  Future<void> removeMeal(String id, {Meal? original}) =>
      _write(mealPath(id), null, original?.toJson());

  Future<void> putTemplate(Meal meal, {Meal? original}) =>
      _write(templatePath(meal.id), meal.toJson(), original?.toJson());

  Future<void> removeTemplate(String id, {Meal? original}) =>
      _write(templatePath(id), null, original?.toJson());

  Future<void> _write(String path, Map? data, Map? original) {
    final value = data == null ? null : jsonEncode(data);
    final changes = {path: value};
    final sync = ref.read(plannerSyncProvider);
    if (sync != null) {
      // The API checks the old value before an edit or delete.
      final previous = original == null ? null : jsonEncode(original);
      return sync.apply(changes, original: previous);
    }

    // Run local saves one at a time.
    final operation = _pendingWrite.then((_) async {
      final records = encodePlannerRecords(state.requireValue);
      final next = decodePlannerRecords(applyPlannerChanges(records, changes));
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
