import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/usda_food_search.dart';
import '../model/food.dart';

final foodSearchProvider =
    NotifierProvider<FoodSearchViewModel, FoodSearchState>(
      FoodSearchViewModel.new,
    );

class FoodSearchState {
  const FoodSearchState({
    this.query = '',
    this.searching = false,
    this.online = const [],
    this.error,
  });

  final String query;
  final bool searching;
  final List<Food> online;
  final String? error;
}

class FoodSearchViewModel extends Notifier<FoodSearchState> {
  final _online = FoodSearch();
  int _request = 0;

  @override
  FoodSearchState build() {
    ref.onDispose(() => _request++);
    return const FoodSearchState();
  }

  Future<void> search(String input) async {
    final query = input.trim();
    final request = ++_request;
    if (query.isEmpty) {
      state = const FoodSearchState();
      return;
    }
    state = FoodSearchState(query: query, searching: true);

    FoodSearchState result;
    try {
      final foods = await _online.search(query);
      result = FoodSearchState(query: query, online: foods);
    } on FoodSearchException catch (error) {
      result = FoodSearchState(query: query, error: error.message);
    } catch (error) {
      debugPrint('Food search failed (${error.runtimeType}).');
      result = FoodSearchState(
        query: query,
        error: 'Online search unavailable. Check your connection.',
      );
    }
    if (request == _request) state = result;
  }
}
