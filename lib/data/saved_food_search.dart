import '../model/food.dart';

final _separators = RegExp(r'[^a-z0-9\u0b80-\u0bff\u0d80-\u0dff]+');

List<Food> findSavedFoods(String query, Iterable<Food> saved) {
  final normalized = _normalize(query);
  if (normalized.isEmpty) return const [];
  final terms = normalized.split(' ');
  final main = <Food>[];
  final related = <Food>[];
  final other = <Food>[];

  for (final food in saved) {
    final name = food.name.toLowerCase();
    final words = _normalize(name).split(' ');
    if (!terms.every((term) => words.any((word) => word.startsWith(term)))) {
      continue;
    }
    // Put plain rice before rice cakes and dishes served with rice.
    if (name == normalized || name.startsWith('$normalized,')) {
      main.add(food);
    } else if (name.startsWith(terms.first)) {
      related.add(food);
    } else {
      other.add(food);
    }
  }
  return [...main, ...related, ...other];
}

String _normalize(String text) =>
    text.toLowerCase().replaceAll(_separators, ' ').trim();
