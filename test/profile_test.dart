import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meal_and_drinks_planner/view/screens/profile.dart';

class _TestAccount implements User {
  @override
  String get uid => 'owner-firebase-uid';

  @override
  String get email => 'owner@example.test';

  @override
  String get displayName => 'Planner Owner';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('displays the current account and sign-out option', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ProfileScreen(account: _TestAccount(), canSignOut: true),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Planner Owner'), findsOneWidget);
    expect(find.text('owner@example.test'), findsOneWidget);
    expect(find.text('owner-firebase-uid'), findsOneWidget);
    expect(find.byTooltip('Copy Firebase UID'), findsOneWidget);
    expect(find.text('Laptop API address'), findsOneWidget);
    expect(find.text('Save API address'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
  });
}
