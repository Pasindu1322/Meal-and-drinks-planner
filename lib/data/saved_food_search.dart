import '../model/food.dart';

final _separators = RegExp(r'[^a-z0-9\u0b80-\u0bff\u0d80-\u0dff]+');

List<Food> findSavedFoods(String query, Iterable<Food> saved) {
  final normalized = _normalize(query);
  if (normalized.isEmpty) return const [];
  final terms = normalized.split(' ');
  return saved.where((food) {
    final words = _normalize(food.name).split(' ');
    return terms.every((term) => words.any((word) => word.startsWith(term)));
  }).toList();
}

String _normalize(String text) =>
    text.toLowerCase().replaceAll(_separators, ' ').trim();
