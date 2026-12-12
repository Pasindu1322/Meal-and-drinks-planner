enum Nutrient {
  energy('Calories', 'kcal', [1008, 2047, 2048]),
  sugar('Total sugar', 'g', [2000, 1063]),
  protein('Protein', 'g', [1003]),
  carbs('Carbs', 'g', [1005]),
  fat('Fat', 'g', [1004]),
  fiber('Fiber', 'g', [1079]),
  sodium('Sodium', 'mg', [1093]);

  const Nutrient(this.label, this.unit, this.ids);
  final String label;
  final String unit;
  final List<int> ids;
}

class Food {
  const Food(
    this.id,
    this.name,
    this.unit,
    this.values, {
    this.source,
    bool? drink,
  }) : isDrink = drink ?? unit == 'ml';
  final String id;
  final String name;
  final String unit;
  final Map<Nutrient, double> values;
  final String? source;
  final bool isDrink;

  factory Food.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String;
    var name = json['name'] as String;
    if (json['nameFormat'] != 'plain' && int.tryParse(id) != null) {
      final mark = name.lastIndexOf(' · ');
      if (mark > 0) {
        name = onlineFoodName(name.substring(0, mark), [
          name.substring(mark + 3),
        ]);
      }
    }
    final values = json['values'] as Map;
    return Food(
      id,
      name,
      json['unit'],
      {
        for (final nutrient in Nutrient.values)
          if (values[nutrient.name] case final num amount)
            nutrient: amount.toDouble(),
      },
      source: json['source'] as String?,
      drink: json['drink'] as bool?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (int.tryParse(id) != null) 'nameFormat': 'plain',
    'unit': unit,
    'drink': isDrink,
    if (source != null) 'source': source,
    'values': {for (final entry in values.entries) entry.key.name: entry.value},
  };
}

String onlineFoodName(String description, Iterable<Object?> brands) {
  var name = description.trim();
  for (final brand in brands.whereType<String>()) {
    final cleanBrand = brand.trim();
    if (cleanBrand.isEmpty) continue;
    final escaped = RegExp.escape(cleanBrand);
    const separator = r'\s*[,·:;|–—-]\s*';
    final leading = RegExp('^$escaped$separator', caseSensitive: false);
    final trailing = RegExp('$separator$escaped\$', caseSensitive: false);
    final trimmed = name
        .replaceFirst(leading, '')
        .replaceFirst(trailing, '')
        .trim();
    if (trimmed.isNotEmpty) name = trimmed;
  }
  return name;
}
