import 'package:flutter_test/flutter_test.dart';
import 'package:meal_and_drinks_planner/model/food.dart';

void main() {
  test(
    'cleans explicitly identified brands at the edges of an online name',
    () {
      expect(onlineFoodName('CROWLEY, WHOLE MILK', ['Crowley']), 'WHOLE MILK');
      expect(onlineFoodName('MILK — HOOD', ['Hood']), 'MILK');
      expect(onlineFoodName('MILK CHOCOLATE', ['Milk']), 'MILK CHOCOLATE');
    },
  );

  test('cleans legacy online names without changing local or manual names', () {
    Food restore(String id, String name) =>
        Food.fromJson({'id': id, 'name': name, 'unit': 'ml', 'values': {}});
    expect(restore('123456', 'MILK · WINN-DIXIE').name, 'MILK');
    expect(restore('manual:123', 'Juice · Homemade').name, 'Juice · Homemade');
  });
  test('preserves punctuation in names saved by the current app', () {
    const food = Food('123456', 'MILK · RECONSTITUTED', 'ml', {});
    expect(Food.fromJson(food.toJson()).name, food.name);
  });
}
