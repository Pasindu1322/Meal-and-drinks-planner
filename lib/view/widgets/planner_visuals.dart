import 'package:flutter/material.dart';

const tablePhoto = 'assets/images/planner-table.png';
const juicePhoto = 'assets/images/citrus-library.png';
const weeklyMealPhoto = 'assets/images/weekly-meal-prep.png';
const templateBreakfastPhoto = 'assets/images/template-breakfast.png';

class PlannerBanner extends StatelessWidget {
  const PlannerBanner({
    super.key,
    required this.image,
    required this.title,
    required this.detail,
    this.compact = false,
  });

  final String image;
  final String title;
  final String detail;
  final bool compact;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(24),
    child: Stack(
      children: [
        Positioned.fill(
          child: Image.asset(
            image,
            fit: BoxFit.cover,
            alignment: Alignment.centerRight,
            excludeFromSemantics: true,
          ),
        ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  const Color(0xff101b14).withValues(alpha: 0.90),
                  const Color(0xff101b14).withValues(alpha: 0.72),
                  const Color(0xff101b14).withValues(alpha: 0.12),
                ],
                stops: const [0, 0.51, 1],
              ),
            ),
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: compact ? 128 : 174),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: 0.68,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(21, 25, 4, 25),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style:
                          (compact
                                  ? Theme.of(context).textTheme.headlineSmall
                                  : Theme.of(context).textTheme.headlineMedium)
                              ?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                height: 1.08,
                              ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      detail,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: const Color(0xfff0f4ec),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      title,
      style: Theme.of(context).textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.45,
      ),
    ),
  );
}
