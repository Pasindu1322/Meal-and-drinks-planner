import 'food.dart';

class Meal {
  const Meal(this.id, this.food, this.day, this.slot, this.amount, this.eaten);
  final String id;
  final Food food;
  final String day;
  final String slot;
  final double amount;
  final bool eaten;

  Meal copyWith({String? id, bool? eaten}) =>
      Meal(id ?? this.id, food, day, slot, amount, eaten ?? this.eaten);

  factory Meal.fromJson(Map<String, dynamic> json) => Meal(
    json['id'],
    Food.fromJson(json['food']),
    json['day'],
    json['slot'],
    (json['amount'] as num).toDouble(),
    json['eaten'],
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'food': food.toJson(),
    'day': day,
    'slot': slot,
    'amount': amount,
    'eaten': eaten,
  };
}

class PlannerData {
  const PlannerData({
    this.foods = const [],
    this.meals = const [],
    this.templates = const [],
  });
  final List<Food> foods;
  final List<Meal> meals;
  final List<Meal> templates;
}
