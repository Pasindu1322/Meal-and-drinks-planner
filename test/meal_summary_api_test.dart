import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meal_and_drinks_planner/data/meal_summary_api.dart';
import 'package:meal_and_drinks_planner/model/food.dart';
import 'package:meal_and_drinks_planner/model/meal.dart';

void main() {
  test('posts planned meals and reads the REST summary', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((request) async {
      expect(request.uri.path, '/meal-summary');
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      expect((body['meals'] as List).single['amount'], 200);
      expect((body['meals'] as List).single['eaten'], false);
      request.response
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'meals': 1,
            'plannedMeals': 1,
            'plannedTotals': {'energy': 258, 'protein': 5.34},
            'consumedMeals': 0,
            'consumedTotals': {},
          }),
        )
        ..close();
    });
    final result =
        await MealSummaryApi(
          baseUrl: 'http://127.0.0.1:${server.port}',
        ).summarize([
          const Meal(
            'meal',
            Food('rice', 'Rice', 'g', {Nutrient.energy: 129}),
            '2026-12-14',
            'Lunch',
            200,
            false,
          ),
        ]);
    expect(result.plannedMeals, 1);
    expect(result.plannedTotals[Nutrient.energy], 258);
    expect(result.plannedTotals[Nutrient.protein], 5.34);
    expect(result.consumedMeals, 0);
    expect(result.consumedTotals, isEmpty);
  });
}
