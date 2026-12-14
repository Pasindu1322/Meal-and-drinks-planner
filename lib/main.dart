import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'view/screens/planner_access.dart';
import 'view/screens/planner_home.dart';

void main() => runApp(const ProviderScope(child: PlannerApp()));

class PlannerApp extends StatelessWidget {
  const PlannerApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xff365b3c),
      surface: const Color(0xfffaf8f0),
    );
    final theme = ThemeData(colorScheme: scheme);
    return MaterialApp(
      title: 'Meal & Drink Planner',
      debugShowCheckedModeBanner: false,
      theme: theme.copyWith(
        appBarTheme: AppBarTheme(
          backgroundColor: scheme.surface,
          foregroundColor: scheme.onSurface,
          titleTextStyle: theme.textTheme.titleLarge?.copyWith(
            color: scheme.onSurface,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.55,
          ),
        ),
        cardTheme: CardThemeData(
          color: scheme.surfaceContainerLowest,
          elevation: 0,
          margin: const EdgeInsets.symmetric(vertical: 3),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(17),
            side: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.65),
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: scheme.surfaceContainerLowest,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(15)),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: scheme.surfaceContainerLowest,
          indicatorColor: scheme.secondaryContainer,
          height: 71,
        ),
      ),
      // Android opens the planner through Firebase sign-in.
      home: !kIsWeb && defaultTargetPlatform == TargetPlatform.android
          ? const PlannerAccess()
          : const PlannerHome(),
    );
  }
}
