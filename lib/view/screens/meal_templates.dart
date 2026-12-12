import 'package:flutter/material.dart';

import '../widgets/planner_visuals.dart';

class MealTemplates extends StatelessWidget {
  const MealTemplates({
    super.key,
    required this.tiles,
    required this.onOpenPlanner,
  });

  final List<Widget> tiles;
  final VoidCallback onOpenPlanner;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PlannerBanner(
        image: templateBreakfastPhoto,
        title: 'Meals to repeat',
        detail:
            '${tiles.length} saved ${tiles.length == 1 ? 'template' : 'templates'}',
        compact: true,
      ),
      const SizedBox(height: 22),
      if (tiles.isEmpty) ...[
        const Card(
          child: ListTile(
            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            leading: Icon(Icons.bookmark_add_outlined),
            title: Text('Save your first template'),
            subtitle: Text(
              'Open a planned item’s menu and choose Save as template.',
            ),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: onOpenPlanner,
          child: const Text('Open planner'),
        ),
      ] else ...[
        const SectionTitle('Saved templates'),
        ...tiles,
      ],
    ],
  );
}
