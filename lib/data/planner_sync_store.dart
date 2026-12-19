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
    required this.error,
    required this.notice,
    required this.canImport,
  });

  final PlannerData data;
  final int pending;
  final bool connected;
  final bool receivedCloudData;
  final String? error;
  final String? notice;
  bool get failed => error != null;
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
  Map<String, String?> _originals = {};
  bool _imported = false;
  bool _connected = false;
  bool _received = false;
  String? _readError;
  String? _writeError;
  String? _notice;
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
        // Older saves kept only the last cloud records.
        final saved = cached['bases'] as Map? ?? _cloudRecords;
        _originals = {
          for (final key in _pendingChanges.keys) key: saved[key] as String?,
        };
        _imported = cached['imported'] == true;
      }
      if (!_imported) {
        _legacy = encodePlannerRecords(await readLegacy());
      }
      if (_closed) return;
      _publish();
      _connection = remote.connections.listen(
        _connectionChanged,
        onError: _readFailed,
      );
      _records ??= _recordSubscription();
    } catch (_) {
      _start = null;
      rethrow;
    }
  }

  String? _originalValue(String key, String? original) {
    final saved = _cloudRecords[key];
    if (original == null || original == saved) return saved;
    if (saved == null) return original;

    // Older records can store the same number as 100 or 100.0.
    final item = decodePlannerRecords({key: saved});
    final formatted = encodePlannerRecords(item)[key];
    return formatted == original ? saved : original;
  }

  Future<void> apply(Map<String, String?> changes, {String? original}) =>
      _ordered(() async {
        _notice = null;
        // Keep the version from before the first offline edit.
        final originals = Map.of(_originals);
        for (final key in changes.keys) {
          if (!originals.containsKey(key)) {
            originals[key] = _originalValue(key, original);
          }
        }
        final pending = {..._pendingChanges, ...changes};
        await _saveCache(
          _cloudRecords,
          pending,
          _imported,
          originals: originals,
        );
        unawaited(_flush());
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
    unawaited(_flush());
  });

  void retry() {
    if (_closed) return;
    // Reconnect first if the laptop API was offline.
    if (_connected) {
      unawaited(_flush());
    } else {
      unawaited(remote.refresh());
    }
  }

  void close() {
    _closed = true;
    unawaited(_connection?.cancel());
    unawaited(_records?.cancel());
    unawaited(remote.close());
    unawaited(_events.close());
  }

  Future<void> _ordered(Future<void> Function() action) {
    // Save one change at a time.
    final job = _cacheQueue.then((_) async {
      if (!_closed) await action();
    });
    _cacheQueue = job.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return job;
  }

  Future<void> _saveCache(
    Map<String, String> records,
    Map<String, String?> pending,
    bool imported, {
    Map<String, String?>? originals,
  }) async {
    originals ??= {for (final key in pending.keys) key: _originals[key]};
    await writeCache(
      jsonEncode({
        'records': records,
        'pending': pending,
        'bases': originals,
        'imported': imported,
      }),
    );
    _cloudRecords = records;
    _pendingChanges = pending;
    _originals = originals;
    _imported = imported;
    _publish();
  }

  void _connectionChanged(bool connected) {
    if (_closed) return;
    _connected = connected;
    _readError = null;
    if (connected) {
      _records ??= _recordSubscription();
      unawaited(_flush());
    }
    _publish();
  }

  void _readFailed(Object error) {
    _connected = false;
    _readError = SyncError.describe(error);
    _publish();
  }

  StreamSubscription<Map<String, String>> _recordSubscription() =>
      remote.records.listen((records) {
        final save = _ordered(() async {
          decodePlannerRecords(records);
          _received = true;
          await _saveCache(records, _pendingChanges, _imported);
          unawaited(_flush());
        });
        unawaited(save.catchError(_readFailed));
      }, onError: _readFailed);

  Future<void> _flush() async {
    if (_closed || !_connected || !_received) return;
    if (_sending || _pendingChanges.isEmpty) return;

    final entry = _pendingChanges.entries.first;
    _sending = true;
    try {
      await _send(entry.key, entry.value);
    } catch (error) {
      // Leave the change on the phone for the next retry.
      _writeError = SyncError.describe(error);
      _publish();
      return;
    } finally {
      _sending = false;
    }
    unawaited(_flush());
  }

  Future<void> _send(String key, String? sent) async {
    try {
      await remote.update(key, sent, _originals[key]);
    } on PlannerConflict catch (conflict) {
      await _ordered(() => _resolveConflict(key, conflict.current));
      return;
    }

    await _ordered(() async {
      final records = applyPlannerChanges(_cloudRecords, {key: sent});
      final pending = Map.of(_pendingChanges);
      final originals = Map.of(_originals);
      if (pending[key] == sent) {
        pending.remove(key);
        originals.remove(key);
      } else {
        // Keep any newer edit made while this one was uploading.
        originals[key] = sent;
      }
      _writeError = null;
      await _saveCache(records, pending, _imported, originals: originals);
    });
  }

  Future<void> _resolveConflict(String key, String? current) async {
    final records = applyPlannerChanges(_cloudRecords, {key: current});
    decodePlannerRecords(records);
    final pending = Map.of(_pendingChanges);
    final local = pending.remove(key);
    final originals = Map.of(_originals)..remove(key);
    if (local == null && current != null) {
      _notice = 'Another device edited this item. It was not deleted.';
    } else if (local != null && local != current) {
      // Save the phone's edit as a copy and keep the server version.
      final copy = conflictCopy(key, local);
      pending[copy.key] = copy.value;
      originals[copy.key] = null;
      final location = copy.key.startsWith('foods/') ? 'Library' : 'Templates';
      _notice = 'Another device changed this item. Your copy is in $location.';
    }
    _writeError = null;
    await _saveCache(records, pending, _imported, originals: originals);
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
      error: _readError ?? _writeError,
      notice: _notice,
      canImport: !_imported && _legacy.isNotEmpty,
    );
    _current = value;
    _events.add(value);
  }
}
