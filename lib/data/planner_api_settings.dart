import 'package:shared_preferences/shared_preferences.dart';

class PlannerApiSettings {
  PlannerApiSettings({SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();

  static const defaultHost = '10.0.2.2';
  static const port = 8787;
  static const _hostKey = 'planner.api.host';

  final SharedPreferencesAsync _preferences;

  Future<String> loadHost() async {
    // Use the emulator address until the user saves a laptop address.
    final saved = (await _preferences.getString(_hostKey))?.trim();
    return saved == null || saved.isEmpty ? defaultHost : saved;
  }

  // Save the address for the next online request.
  Future<void> saveHost(String host) =>
      _preferences.setString(_hostKey, host.trim());

  static String baseUrl(String host) => 'http://${host.trim()}:$port';

  // Check the simple IPv4 format used by the app.
  static bool isValidIpv4(String value) {
    final parts = value.trim().split('.');
    return parts.length == 4 &&
        parts.every((part) {
          final number = int.tryParse(part);
          return number != null && number >= 0 && number <= 255;
        });
  }
}
