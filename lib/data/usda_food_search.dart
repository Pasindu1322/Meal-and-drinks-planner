import 'dart:convert';
import 'dart:io';

import '../model/food.dart';
import 'food_search_settings.dart';

class FoodSearchException implements Exception {
  const FoodSearchException(this.message);

  final String message;
}

class FoodSearch {
  FoodSearch({FoodSearchSettings settings = const FoodSearchSettings()})
    : _settings = settings;

  final FoodSearchSettings _settings;

  Future<List<Food>> search(String query) async {
    final backend = await _settings.loadEndpoint();
    if (backend == null) {
      throw const FoodSearchException(
        'Set the Laptop API address in Profile to search online.',
      );
    }
    final uri = backend.replace(
      queryParameters: {...backend.queryParameters, 'query': query},
    );
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 12));
      request.followRedirects = uri.scheme == 'https';
      final response = await request.close().timeout(
        const Duration(seconds: 12),
      );
      if (response.statusCode == 429) {
        throw const FoodSearchException(
          'Search limit reached. Try again later.',
        );
      }
      if (response.statusCode != 200) {
        throw FoodSearchException(
          'Food search is temporarily unavailable. Try again later.',
        );
      }
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 12));
      final json = jsonDecode(body) as Map<String, dynamic>;
      final results = json['foods'] as List;
      final foodsByName = <String, Food>{};
      for (final item in results) {
        final source = item as Map<String, dynamic>;
        final quantities = <int, num>{};
        for (final nutrient in source['foodNutrients'] as List? ?? []) {
          if (nutrient['nutrientId'] case final int id) {
            if (nutrient['value'] case final num amount) {
              quantities[id] = amount;
            }
          }
        }
        final values = <Nutrient, double>{};
        for (final nutrient in Nutrient.values) {
          for (final id in nutrient.ids) {
            final amount = quantities[id];
            if (amount != null) {
              values[nutrient] = amount.toDouble();
              break;
            }
          }
        }

        final name = onlineFoodName(source['description'] as String, [
          source['brandName'],
          source['brandOwner'],
        ]);
        final unit =
            source['dataType'] == 'Branded' &&
                (source['servingSizeUnit'] as String?)?.toLowerCase() == 'ml'
            ? 'ml'
            : 'g';
        final nameKey = name.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
        foodsByName.putIfAbsent(
          nameKey,
          () => Food('${source['fdcId']}', name, unit, values),
        );
      }
      return foodsByName.values.toList();
    } finally {
      client.close(force: true);
    }
  }
}
