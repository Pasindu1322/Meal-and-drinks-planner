import 'dart:convert';
import 'dart:io';

import '../model/food.dart';
import '../model/meal.dart';
import 'planner_api_settings.dart';

class MealSummaryResult {
  const MealSummaryResult({
    required this.plannedMeals,
    required this.plannedTotals,
    required this.consumedMeals,
    required this.consumedTotals,
  });

  final int plannedMeals;
  final Map<Nutrient, double> plannedTotals;
  final int consumedMeals;
  final Map<Nutrient, double> consumedTotals;
}

class MealSummaryApi {
  MealSummaryApi({String? baseUrl, PlannerApiSettings? settings})
    : _baseUrl = baseUrl,
      _settings = settings;

  final String? _baseUrl;
  final PlannerApiSettings? _settings;

  Future<String> _configuredBaseUrl() async {
    // Read the saved laptop address when no build URL is given.
    if (_baseUrl case final value?) return value;
    const buildUrl = String.fromEnvironment('PLANNER_API_URL');
    if (buildUrl.isNotEmpty) return buildUrl;
    final settings = _settings ?? PlannerApiSettings();
    return PlannerApiSettings.baseUrl(await settings.loadHost());
  }

  Future<MealSummaryResult> summarize(List<Meal> meals) async {
    // Send the selected meals to the online summary API.
    if (meals.isEmpty) throw const FormatException('No planned meals.');
    final base = Uri.tryParse(await _configuredBaseUrl());
    if (base == null || base.host.isEmpty) {
      throw const FormatException('Planner API address is not configured.');
    }
    final uri = base.replace(path: '/meal-summary', queryParameters: null);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client
          .postUrl(uri)
          .timeout(const Duration(seconds: 6));
      request.headers.contentType = ContentType.json;
      request.add(
        utf8.encode(
          jsonEncode({
            'meals': [
              for (final meal in meals)
                {
                  'amount': meal.amount,
                  'eaten': meal.eaten,
                  'values': {
                    for (final nutrient in Nutrient.values)
                      if (meal.food.values[nutrient] case final value?)
                        nutrient.name: value,
                  },
                },
            ],
          }),
        ),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 6),
      );
      final body = await response.transform(utf8.decoder).join();
      final json = jsonDecode(body) as Map<String, dynamic>;
      if (response.statusCode != 200) {
        throw FormatException(json['error'] ?? 'Planner API is unavailable.');
      }
      Map<Nutrient, double> parseTotals(String key) {
        final values = json[key] as Map<String, dynamic>;
        return {
          for (final nutrient in Nutrient.values)
            if (values[nutrient.name] case final num amount)
              nutrient: amount.toDouble(),
        };
      }

      return MealSummaryResult(
        plannedMeals: (json['plannedMeals'] as num).toInt(),
        plannedTotals: parseTotals('plannedTotals'),
        consumedMeals: (json['consumedMeals'] as num).toInt(),
        consumedTotals: parseTotals('consumedTotals'),
      );
    } finally {
      client.close(force: true);
    }
  }
}
