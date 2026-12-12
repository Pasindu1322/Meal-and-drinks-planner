import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FoodSearchSettings {
  const FoodSearchSettings();

  static const _key = 'foodSearch.endpoint';
  static const _configuredUrl = String.fromEnvironment('USDA_PROXY_URL');
  static const _laptopPort = 8787;
  static const _searchPath = '/search';
  static const _emulatorUrl = 'http://10.0.2.2:$_laptopPort$_searchPath';
  static final _whitespace = RegExp(r'\s');
  static final _hostname = RegExp(r'^[a-zA-Z0-9.-]+$');

  static Uri? get defaultEndpoint => parseEndpoint(
    _configuredUrl.isNotEmpty
        ? _configuredUrl
        : (kDebugMode ? _emulatorUrl : ''),
  );

  static Uri? parseEndpoint(
    String address, {
    bool allowLocalHttp = kDebugMode,
  }) {
    final value = address.trim();
    final enteredIp = allowLocalHttp ? InternetAddress.tryParse(value) : null;
    final uri = enteredIp != null && enteredIp.type == InternetAddressType.IPv4
        ? Uri(
            scheme: 'http',
            host: enteredIp.address,
            port: _laptopPort,
            path: _searchPath,
          )
        : Uri.tryParse(value);
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        uri.port <= 0 ||
        uri.port > 65535 ||
        _whitespace.hasMatch(value)) {
      return null;
    }
    final ip = InternetAddress.tryParse(uri.host);
    if (uri.scheme == 'https') {
      return ip != null || _hostname.hasMatch(uri.host) ? uri : null;
    }
    if (uri.scheme != 'http' || !allowLocalHttp) return null;

    if (ip == null || ip.type != InternetAddressType.IPv4) return null;
    final octets = ip.rawAddress;
    final private =
        octets[0] == 10 ||
        octets[0] == 127 ||
        (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31) ||
        (octets[0] == 192 && octets[1] == 168);
    return private ? uri : null;
  }

  static String displayAddress(Uri? endpoint) {
    if (endpoint == null) return '';
    if (endpoint.scheme == 'http' &&
        endpoint.port == _laptopPort &&
        endpoint.path == _searchPath &&
        !endpoint.hasQuery) {
      return endpoint.host;
    }
    return endpoint.toString();
  }

  Future<String?> readOverride() => SharedPreferencesAsync().getString(_key);

  Future<Uri?> loadEndpoint() async {
    final address = await readOverride();
    return (address == null ? null : parseEndpoint(address)) ?? defaultEndpoint;
  }

  Future<void> saveOverride(Uri? endpoint) {
    final preferences = SharedPreferencesAsync();
    return endpoint == null
        ? preferences.remove(_key)
        : preferences.setString(_key, endpoint.toString());
  }
}
