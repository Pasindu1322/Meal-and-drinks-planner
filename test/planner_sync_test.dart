import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

class TestRemote extends PlannerRemote {
  final connection = StreamController<bool>.broadcast();
  final snapshots = StreamController<Map<String, String>>.broadcast();
  final writes = <Map<String, String?>>[];
  final originals = <String?>[];
  final acknowledgments = <Completer<void>>[];

  @override
  Stream<bool> get connections => connection.stream;

  @override
  Stream<Map<String, String>> get records => snapshots.stream;

  @override
  Future<void> update(String key, String? value, String? previous) {
    originals.add(previous);
    writes.add({key: value});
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
  test('uses the original cloud text when older data is reformatted', () async {
    final remote = TestRemote();
    final key = mealPath(first.id);
    final oldText = body(first).replaceFirst('100.0', '100');
    final store = PlannerSyncStore(
      remote: remote,
      readCache: () async => null,
      writeCache: (_) async {},
      readLegacy: () async => const PlannerData(),
    );
    addTearDown(store.close);
    await store.start();
    remote.snapshots.add({key: oldText});
    remote.connection.add(true);
    await settle();
    await store.apply({key: body(edited)}, original: body(first));
    expect(remote.originals.single, oldText);
    remote.finish(0, {key: body(edited)});
    await settle();
    expect((await store.states.first).pending, 0);
  });

  test(
    'offline conflict across restart keeps the other meal and a template copy',
    () async {
      final key = mealPath(first.id);
      String? cache = jsonEncode({
        'records': {key: body(first)},
        'pending': {},
        'imported': true,
      });
      PlannerSyncStore open(TestRemote remote) => PlannerSyncStore(
        remote: remote,
        readCache: () async => cache,
        writeCache: (value) async => cache = value,
        readLegacy: () async => const PlannerData(),
      );
      final offline = open(TestRemote());
      await offline.start();
      await offline.apply({key: body(edited)});
      offline.close();

      final remote = TestRemote();
      final store = open(remote);
      addTearDown(store.close);
      await store.start();
      final other = body(
        const Meal('one', food, '2026-12-11', 'Lunch', 150, false),
      );
      remote.snapshots.add({key: other});
      await settle();
      expect(jsonDecode(cache!)['bases'][key], body(first));
      remote.connection.add(true);
      await settle();
      expect(remote.originals.single, body(first));
      remote.acknowledgments.single.completeError(PlannerConflict(other));
      await settle();
      final recovery = remote.writes.last.entries.single;
      expect(recovery.key, startsWith('templates/r_copy_'));
      expect(remote.originals.last, isNull);
      remote.finish(1, {key: other, recovery.key: recovery.value!});
      await settle();
      final result = await store.states.first;
      expect(result.data.meals.single.amount, 150);
      expect(result.data.templates.single.amount, 200);
      expect(result.data.templates.single.eaten, isTrue);
      expect(result.data.templates.single.food.name, contains('Conflict copy'));
      expect(result.pending, 0);
      expect(result.notice, contains('Templates'));
      expect(jsonDecode(cache!)['bases'], isEmpty);
    },
  );

  test(
    'a stale delete keeps the server record, a stale food edit gets a copy',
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
      final key = mealPath(first.id);
      final item = foodPath(food.id);
      final latest = {key: body(edited), item: jsonEncode(food.toJson())};
      remote.connection.add(true);
      remote.snapshots.add(latest);
      await settle();
      await store.apply({key: null}, original: body(first));
      expect(remote.originals.single, body(first));
      remote.acknowledgments.single.completeError(
        PlannerConflict(body(edited)),
      );
      await settle();
      final result = await store.states.first;
      expect(result.data.meals.single.amount, 200);
      expect(result.notice, contains('not deleted'));
      expect(result.pending, 0);
      final local = jsonEncode(
        const Food('food', 'White rice', 'g', {}).toJson(),
      );
      await store.apply({item: local});
      remote.acknowledgments.last.completeError(const PlannerConflict(null));
      await settle();
      final queued = remote.writes.last.entries.single;
      expect(queued.key, startsWith('foods/r_copy_'));
      remote.finish(2, {key: body(edited), queued.key: queued.value!});
      await settle();
      expect(
        (await store.states.first).data.foods.single.name,
        'Conflict copy - White rice',
      );
      expect((await store.states.first).notice, contains('Library'));
    },
  );

  test(
    'API failures show distinct messages and retry keeps local changes',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var status = 401;
      var writeStatus = 403;
      server.listen((request) async {
        final response = request.response;
        await request.drain();
        response.statusCode = request.method == 'GET' ? status : writeStatus;
        response.write(
          status == 200 ? '{"records":{},"syncVersion":2}' : 'error',
        );
        await response.close();
      });
      final remote = RestPlannerRemote(
        uid: 'test',
        token: () async => 'test',
        baseUrl: 'http://127.0.0.1:${server.port}',
      );
      final store = PlannerSyncStore(
        remote: remote,
        readCache: () async => null,
        writeCache: (_) async {},
        readLegacy: () async => const PlannerData(),
      );
      addTearDown(store.close);
      await store.start();
      Future<PlannerSyncState> waitFor(bool Function(PlannerSyncState) check) =>
          store.states.firstWhere(check).timeout(const Duration(seconds: 3));
      await waitFor((s) => s.error?.contains('Sign in again') == true);
      await store.apply({mealPath(first.id): body(first)});
      status = 503;
      store.retry();
      await waitFor((s) => s.error?.contains('server is unavailable') == true);
      status = 200;
      store.retry();
      final denied = await waitFor(
        (s) => s.error?.contains('permissions') == true,
      );
      expect(denied.pending, 1);
      expect(denied.data.meals.single.id, first.id);
      writeStatus = 201;
      store.retry();
      await waitFor((s) => !s.failed && s.pending == 0 && s.connected);
    },
  );

  for (final startOffline in [false, true]) {
    final scenario = startOffline ? 'after reconnecting' : 'while online';
    test('new account uploads its first meal $scenario', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var online = !startOffline;
      final records = <String, String>{};
      final writes = <String>[];
      server.listen((request) async {
        final response = request.response;
        response.headers.contentType = ContentType.json;
        if (!online) {
          response.statusCode = 503;
          response.write('{"error":"Offline"}');
        } else if (request.method == 'GET') {
          expect(request.uri.path, '/api/planner/new-user/records');
          response.write(jsonEncode({'records': records, 'syncVersion': 2}));
        } else {
          writes.add('${request.method} ${request.uri.path}');
          final data = jsonDecode(await utf8.decoder.bind(request).join());
          records['meals/${data['id']}'] = data['value'];
          response.statusCode = 201;
          response.write('{}');
        }
        await response.close();
      });

      final remote = RestPlannerRemote(
        uid: 'new-user',
        token: () async => 'test-token',
        baseUrl: 'http://127.0.0.1:${server.port}',
      );
      addTearDown(remote.close);
      String? cache;
      final store = PlannerSyncStore(
        remote: remote,
        readCache: () async => cache,
        writeCache: (value) async => cache = value,
        readLegacy: () async => const PlannerData(),
      );
      addTearDown(store.close);
      await store.start();
      if (startOffline) {
        final failure = await store.states.firstWhere((s) => s.failed);
        expect(failure.error, contains('server is unavailable'));
        expect(failure.connected, isFalse);
      } else {
        await store.states
            .firstWhere((state) => state.receivedCloudData)
            .timeout(const Duration(seconds: 3));
      }

      await store.apply({mealPath(first.id): body(first)});
      if (startOffline) {
        expect((await store.states.first).pending, 1);
        expect(writes, isEmpty);
        online = true;
      }
      final synced = await store.states
          .firstWhere(
            (s) => s.connected && s.receivedCloudData && s.pending == 0,
          )
          .timeout(const Duration(seconds: 9));
      expect(synced.failed, isFalse);
      expect(synced.data.meals.single.id, first.id);
      expect(writes, ['POST /api/planner/new-user/meals']);
      expect(records, {mealPath(first.id): body(first)});
      expect(jsonDecode(cache!)['pending'], isEmpty);
      expect(jsonDecode(cache!)['records'], records);
    });
  }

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
      expect(remote.writes.single, {mealPath(first.id): body(edited)});
      expect(
        (await restarted.states.first).data.meals.map((meal) => meal.amount),
        unorderedEquals([200, 120]),
      );
      remote.finish(0, {
        mealPath(first.id): body(edited),
        mealPath(second.id): body(second),
        mealPath('deleted'): body(first),
      });
      await settle();
      expect(remote.writes[1], {mealPath('deleted'): null});
      remote.finish(1, {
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
