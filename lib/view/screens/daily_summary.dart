import 'dart:convert';

import 'package:flutter/material.dart';

import '../../data/meal_summary_api.dart';
import '../../model/meal.dart';
import '../widgets/nutrition_card.dart';
import '../widgets/planner_visuals.dart';

class DailySummary extends StatefulWidget {
  const DailySummary({
    super.key,
    required this.dateSelector,
    required this.meals,
    required this.fetchOnlineSummary,
  });

  final Widget dateSelector;
  final List<Meal> meals;
  final Future<MealSummaryResult> Function(List<Meal>) fetchOnlineSummary;

  @override
  State<DailySummary> createState() => _DailySummaryState();
}

class _DailySummaryState extends State<DailySummary> {
  MealSummaryResult? _online;
  String? _error;
  bool _loading = false;

  int _requestId = 0;

  @override
  void didUpdateWidget(covariant DailySummary oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Check the food and nutrition too, even if the portion stayed the same.
    if (jsonEncode(oldWidget.meals) == jsonEncode(widget.meals)) return;
    _requestId++;
    _loading = false;
    _online = null;
    _error = null;
  }

  Future<void> _loadOnlineSummary() async {
    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
      _online = null;
    });
    MealSummaryResult? result;
    try {
      result = await widget.fetchOnlineSummary(widget.meals);
    } catch (_) {
      result = null;
    }
    // Ignore a late reply after the date or meals changed.
    if (!mounted || requestId != _requestId) return;
    setState(() {
      _loading = false;
      _online = result;
      if (result == null) _error = 'Online summary is unavailable.';
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PlannerBanner(
        image: juicePhoto,
        title: 'Nutrition overview',
        detail: _online == null
            ? 'Load planned and consumed totals online'
            : '${_online!.plannedMeals} planned  ·  ${_online!.consumedMeals} consumed',
        compact: true,
      ),
      const SizedBox(height: 16),
      widget.dateSelector,
      const SizedBox(height: 18),
      if (widget.meals.isEmpty)
        const Card(
          child: ListTile(
            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            leading: Icon(Icons.cloud_outlined),
            title: Text('No planned meals to load online'),
            subtitle: Text(
              'Add an item to your plan, then load the online summary.',
            ),
          ),
        )
      else ...[
        OutlinedButton.icon(
          onPressed: _loading ? null : _loadOnlineSummary,
          icon: _loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.cloud_outlined),
          label: Text(
            _loading ? 'Loading online summary...' : 'Get online summary',
          ),
        ),
        if (_error case final error?)
          Card(
            child: ListTile(
              leading: const Icon(Icons.cloud_off_outlined),
              title: Text(error),
            ),
          ),
        if (_online case final online?) ...[
          NutritionCard(values: online.plannedTotals, caption: 'Planned'),
          if (online.consumedMeals > 0)
            NutritionCard(values: online.consumedTotals, caption: 'Consumed')
          else
            const Card(
              child: ListTile(
                leading: Icon(Icons.check_circle_outline),
                title: Text('No items marked as consumed online'),
              ),
            ),
        ] else if (!_loading && _error == null)
          const Card(
            child: ListTile(
              leading: Icon(Icons.cloud_download_outlined),
              title: Text('Online summary not loaded'),
              subtitle: Text(
                'Tap the button to view planned and consumed totals.',
              ),
            ),
          ),
      ],
    ],
  );
}
