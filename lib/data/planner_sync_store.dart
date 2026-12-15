import 'dart:async';
import 'dart:convert';

import '../model/meal.dart';
import 'planner_records.dart';
import 'planner_remote.dart';

class PlannerSyncState {
  const PlannerSyncState({
    required this.data,
    required this.pending,
    required this.connected,
    required this.receivedCloudData,
    required this.failed,
    required this.canImport,
  });

  final PlannerData data;
  final int pending;
  final bool connected;
  final bool receivedCloudData;
  final bool failed;
  final bool canImport;
}

class PlannerSyncStore {
  PlannerSyncStore({
    required this.remote,
    required this.readCache,
    required this.writeCache,
    required this.readLegacy,
  });

  final PlannerRemote remote;
  final Future<String?> Function() readCache;
  final Future<void> Function(String) writeCache;
  final Future<PlannerData> Function() readLegacy;
  final _events = StreamController<PlannerSyncState>.broadcast();

  StreamSubscription<bool>? _connection;
  StreamSubscription<Map<String, String>>? _records;
  Future<void>? _start;
  Future<void> _cacheQueue = Future.value();
  Map<String, String> _cloudRecords = {};
  Map<String, String?> _pendingChanges = {};
  Map<String, String> _legacy = {};
  PlannerSyncState? _current;
  int _snapshotVersion = 0;
  bool _imported = false;
  bool _connected = false;
  bool _received = false;
  bool _failed = false;
  bool _sending = false;
  bool _closed = false;

  Stream<PlannerSyncState> get states => Stream.multi((listener) {
    if (_current case final state?) listener.add(state);
    final subscription = _events.stream.listen(
      listener.add,
      onError: listener.addError,
      onDone: listener.close,
    );
    listener.onCancel = subscription.cancel;
  });

  Future<void> start() => _start ??= _load();

  Future<void> _load() async {
    try {
      // Load saved plans and unsent edits before connecting.
      final raw = await readCache();
      if (raw != null) {
        final cached = jsonDecode(raw) as Map<String, dynamic>;
        _cloudRecords = Map<String, String>.from(cached['records'] as Map);
        _pendingChanges = Map<String, String?>.from(cached['pending'] as Map);
        _imported = cached['imported'] == true;
      }
      if (!_imported) {
        _legacy = encodePlannerRecords(await readLegacy());
      }
      if (_closed) return;
      _publish();
      _connection = remote.connections.listen(
        _connectionChanged,
        onError: _error,
      );
      _records ??= _recordSubscription();
    } catch (_) {
      _start = null;
      rethrow;
    }
  }

  // Save edits on the device before trying to upload them.
  Future<void> apply(Map<String, String?> changes) => _ordered(() async {
    await _saveCache(_cloudRecords, {
      ..._pendingChanges,
      ...changes,
    }, _imported);
    _flush();
  });

  Future<void> importLegacy() => _ordered(() async {
    if (_imported || _legacy.isEmpty || !_received) return;
    final changes = {
      for (final entry in _legacy.entries)
        if (!_cloudRecords.containsKey(entry.key) &&
            !_pendingChanges.containsKey(entry.key))
          entry.key: entry.value,
    };
    await _saveCache(_cloudRecords, {..._pendingChanges, ...changes}, true);
    _flush();
  });

  void retry() {
    if (_closed) return;
    _failed = false;
    _records ??= _recordSubscription();
    _publish();
    _flush();
  }

  void close() {
    _closed = true;
    unawaited(_connection?.cancel());
    unawaited(_records?.cancel());
    unawaited(_events.close());
  }

  Future<void> _ordered(Future<void> Function() action) {
    final job = _cacheQueue.then((_) async {
      if (!_closed) await action();
    });
    _cacheQueue = job.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return job;
  }

  Future<void> _saveCache(
    Map<String, String> records,
    Map<String, String?> pending,
    bool imported,
  ) async {
    await writeCache(
      jsonEncode({
        'records': records,
        'pending': pending,
        'imported': imported,
      }),
    );
    _cloudRecords = records;
    _pendingChanges = pending;
    _imported = imported;
    _publish();
  }

  void _connectionChanged(bool connected) {
    _connected = connected;
    if (connected) {
      _failed = false;
      _records ??= _recordSubscription();
      _flush();
    }
    _publish();
  }

  StreamSubscription<Map<String, String>> _recordSubscription() =>
      remote.records.listen(
        (records) {
          final save = _ordered(() async {
            // Decode before replacing the last usable local copy.
            decodePlannerRecords(records);
            _snapshotVersion++;
            _received = true;
            await _saveCache(records, _pendingChanges, _imported);
            _flush();
          });
          unawaited(save.catchError(_error));
        },
        onError: (Object error) {
          unawaited(_records?.cancel());
          _records = null;
          _received = false;
          _error(error);
        },
      );

  void _flush() {
    if (_closed ||
        !_connected ||
        !_received ||
        _sending ||
        _failed ||
        _pendingChanges.isEmpty) {
      return;
    }
    _sending = true;
    unawaited(_send(Map.of(_pendingChanges), _snapshotVersion));
  }

  Future<void> _send(Map<String, String?> sent, int snapshotVersion) async {
    try {
      await remote.update(sent);
      await _ordered(() async {
        final remaining = Map.of(_pendingChanges);
        for (final entry in sent.entries) {
          if (remaining[entry.key] == entry.value) remaining.remove(entry.key);
        }
        // A newer listener event may contain another device's subsequent edit.
        final records = _snapshotVersion == snapshotVersion
            ? applyPlannerChanges(_cloudRecords, sent)
            : _cloudRecords;
        await _saveCache(records, remaining, _imported);
      });
    } catch (error) {
      _error(error);
    } finally {
      _sending = false;
      _flush();
    }
  }

  void _error(Object _) {
    _failed = true;
    _publish();
  }

  void _publish() {
    if (_closed) return;
    // Show unsent edits on top of the last cloud copy.
    final value = PlannerSyncState(
      data: decodePlannerRecords(
        applyPlannerChanges(_cloudRecords, _pendingChanges),
      ),
      pending: _pendingChanges.length,
      connected: _connected,
      receivedCloudData: _received,
      failed: _failed,
      canImport: !_imported && _legacy.isNotEmpty,
    );
    _current = value;
    _events.add(value);
  }
}
