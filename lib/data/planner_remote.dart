import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'planner_api_settings.dart';
import 'planner_records.dart';

class PlannerConflict implements Exception {
  const PlannerConflict(this.current);
  final String? current;
}

class SyncError implements Exception {
  const SyncError(this.message);
  final String message;

  static String describe(Object error) {
    if (error is SyncError) return error.message;
    if (error is SocketException || error is HttpException) {
      return 'Cannot reach the laptop API. Check the network and IP address.';
    }
    if (error is TimeoutException) {
      return 'Sync timed out. Check your connection.';
    }
    if (error is FormatException || error is TypeError) {
      return 'Invalid planner data. Check the laptop API.';
    }
    return 'Could not sync your planner. Please retry.';
  }

  factory SyncError.http(int status) => SyncError(switch (status) {
    401 => 'Your session expired. Sign in again.',
    403 => 'This account cannot access the planner. Check permissions.',
    404 || 405 || 428 => 'Check the laptop IP and restart the updated API.',
    429 => 'Too many requests. Try again shortly.',
    408 || 504 => 'Sync timed out. Check your connection.',
    >= 500 => 'The sync server is unavailable. Try again shortly.',
    _ => 'The API rejected a planner change. Check your entries.',
  });
}

abstract class PlannerRemote {
  Stream<bool> get connections;
  Stream<Map<String, String>> get records;
  Future<void> update(String path, String? value, String? previous);
  Future<void> refresh() async {}
  Future<void> close() async {}
}

class RestPlannerRemote extends PlannerRemote {
  RestPlannerRemote({
    required this.uid,
    required this.token,
    this.baseUrl = const String.fromEnvironment('PLANNER_API_URL'),
    PlannerApiSettings? settings,
  }) : _settings = settings;

  final String uid;
  final Future<String?> Function() token;
  final String baseUrl;
  PlannerApiSettings? _settings;
  final _connectionEvents = StreamController<bool>.broadcast();
  final _recordEvents = StreamController<Map<String, String>>.broadcast();
  Timer? _poller;
  Map<String, String>? _lastRecords;
  bool _writing = false;
  Future<void>? _refreshing;
  bool _closed = false;

  @override
  Stream<bool> get connections {
    _ensurePolling();
    return _connectionEvents.stream;
  }

  @override
  Stream<Map<String, String>> get records {
    _ensurePolling();
    return _recordEvents.stream;
  }

  void _ensurePolling() {
    // Check the API regularly for changes from another device.
    if (_poller != null || _closed) return;
    unawaited(refresh());
    _poller = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(refresh());
    });
  }

  Future<String> _baseUrl() async {
    if (baseUrl.isNotEmpty) return baseUrl;
    final settings = _settings ??= PlannerApiSettings();
    return PlannerApiSettings.baseUrl(await settings.loadHost());
  }

  Future<String> _getToken() async {
    try {
      final idToken = await token().timeout(const Duration(seconds: 8));
      if (idToken == null || idToken.isEmpty) throw SyncError.http(401);
      return idToken;
    } on FirebaseAuthException catch (error) {
      if (error.code == 'network-request-failed') {
        throw const SyncError(
          'Cannot reach Firebase. Check your internet connection.',
        );
      }
      throw SyncError.http(401);
    }
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Object? body,
  }) async {
    // Send the signed-in user's token with each planner request.
    final idToken = await _getToken();
    final base = Uri.parse(await _baseUrl());
    final uri = base.replace(path: path);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client
          .openUrl(method, uri)
          .timeout(const Duration(seconds: 6));
      request.headers
        ..set(HttpHeaders.authorizationHeader, 'Bearer $idToken')
        ..contentType = ContentType.json;
      if (body != null) request.add(utf8.encode(jsonEncode(body)));
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 6));
      if (response.statusCode == 409) {
        // Another device changed or deleted this item.
        final conflict = jsonDecode(text) as Map;
        if (!conflict.containsKey('current')) throw const FormatException();
        throw PlannerConflict(conflict['current'] as String?);
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw SyncError.http(response.statusCode);
      }
      return jsonDecode(text) as Map<String, dynamic>;
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<void> refresh() {
    if (_closed || _writing) return Future.value();
    return _refreshing ??= _load();
  }

  Future<void> _load() async {
    try {
      final result = await _request('GET', '/api/planner/$uid/records');
      if (_closed) return;
      if (result['syncVersion'] != 2) {
        throw const SyncError(
          'Restart the laptop API with the updated server.',
        );
      }
      final records = Map<String, String>.from(result['records'] as Map);
      // A new account must receive the first empty list too.
      if (!mapEquals(records, _lastRecords)) {
        decodePlannerRecords(records);
        _lastRecords = Map.of(records);
        _recordEvents.add(records);
      }
      _connectionEvents.add(true);
    } catch (error) {
      _lastRecords = null;
      if (!_closed) _connectionEvents.addError(error);
    } finally {
      _refreshing = null;
    }
  }

  @override
  Future<void> update(String key, String? value, String? previous) async {
    _writing = true;
    try {
      await _refreshing;
      final records = _lastRecords;
      if (_closed || records == null) {
        throw const SyncError('Reconnect to the planner API to sync.');
      }
      final parts = key.split('/');
      if (parts.length != 2) {
        throw const FormatException('Invalid planner path.');
      }
      final collection = '/api/planner/$uid/${parts.first}';
      final path = '$collection/${parts.last}';
      if (value == null && previous == null) {
        // The user deleted a new item before its first upload.
        if (records[key] != null) throw PlannerConflict(records[key]);
        return;
      }
      if (value == null) {
        await _request('DELETE', path, body: {'previous': previous});
        records.remove(key);
        return;
      }

      // New records use POST. Edits include the original value.
      if (previous == null) {
        await _request(
          'POST',
          collection,
          body: {'id': parts.last, 'value': value},
        );
      } else {
        await _request(
          'PUT',
          path,
          body: {'value': value, 'previous': previous},
        );
      }
      records[key] = value;
    } on PlannerConflict catch (conflict) {
      if (conflict.current == null) {
        _lastRecords?.remove(key);
      } else {
        _lastRecords?[key] = conflict.current!;
      }
      rethrow;
    } finally {
      _writing = false;
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _poller?.cancel();
    await _connectionEvents.close();
    await _recordEvents.close();
  }
}
