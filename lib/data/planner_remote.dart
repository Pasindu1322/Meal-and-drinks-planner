import 'package:firebase_database/firebase_database.dart';

abstract interface class PlannerRemote {
  Stream<bool> get connections;
  Stream<Map<String, String>> get records;
  Future<void> update(Map<String, String?> changes);
}

class FirebasePlannerRemote implements PlannerRemote {
  FirebasePlannerRemote(FirebaseDatabase database, String uid)
    : _planner = database.ref('mealPlannerV1/$uid'),
      _connected = database.ref('.info/connected');

  final DatabaseReference _planner;
  final DatabaseReference _connected;

  @override
  Stream<bool> get connections =>
      _connected.onValue.map((event) => event.snapshot.value == true);

  @override
  Stream<Map<String, String>> get records => _planner.onValue.map((event) {
    return {
      for (final collection in event.snapshot.children)
        for (final record in collection.children)
          if (record.value case final String body)
            '${collection.key}/${record.key}': body,
    };
  });

  @override
  Future<void> update(Map<String, String?> changes) => _planner.update(changes);
}
