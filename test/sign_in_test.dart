import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meal_and_drinks_planner/view/screens/sign_in.dart';

void main() {
  testWidgets('prefills email and requests a reset only once while sending', (
    tester,
  ) async {
    final pending = Completer<void>();
    final requests = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: SignInScreen(
          signIn: (_, _) async {},
          register: (_, _) async {},
          signInWithGoogle: () async {},
          sendPasswordReset: (email) {
            requests.add(email);
            return pending.future;
          },
        ),
      ),
    );

    await tester.enterText(
      find.byType(TextFormField).first,
      ' person@example.com ',
    );
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsOneWidget);

    await tester.tap(find.text('Send reset link'));
    await tester.pump();
    expect(requests, ['person@example.com']);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );

    pending.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('If an account matches'), findsOneWidget);
    await tester.tap(find.text('Back to sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Forgot password?'), findsOneWidget);
  });

  testWidgets('validates the email and keeps reset errors recoverable', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SignInScreen(
          signIn: (_, _) async {},
          register: (_, _) async {},
          signInWithGoogle: () async {},
          sendPasswordReset: (_) async {
            if (attempts++ == 0) {
              throw FirebaseAuthException(code: 'network-request-failed');
            }
            throw FirebaseAuthException(code: 'user-not-found');
          },
        ),
      ),
    );

    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send reset link'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(attempts, 0);

    await tester.enterText(find.byType(TextFormField), 'person@example.com');
    await tester.tap(find.text('Send reset link'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Check your internet'), findsOneWidget);

    await tester.tap(find.text('Send reset link'));
    await tester.pumpAndSettle();
    expect(find.textContaining('If an account matches'), findsOneWidget);
    expect(attempts, 2);
  });

  testWidgets('opens registration and only submits matching passwords', (
    tester,
  ) async {
    final registrations = <(String, String)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: SignInScreen(
          signIn: (_, _) async {},
          sendPasswordReset: (_) async {},
          signInWithGoogle: () async {},
          register: (email, password) async =>
              registrations.add((email, password)),
        ),
      ),
    );
    final create = find.text('Create account');
    await tester.ensureVisible(create);
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(find.text('Create your account'), findsOneWidget);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'person@example.com');
    await tester.enterText(fields.at(1), 'RoastedRice6');
    await tester.enterText(fields.at(2), 'different');
    final submit = find.widgetWithText(FilledButton, 'Create account');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Enter the same password again.'), findsOneWidget);
    expect(registrations, isEmpty);
    await tester.enterText(fields.at(2), 'RoastedRice6');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(registrations, [('person@example.com', 'RoastedRice6')]);
  });

  testWidgets('starts Google sign-in without requiring the email form', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(375, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var requests = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SignInScreen(
          signIn: (_, _) async {},
          sendPasswordReset: (_) async {},
          register: (_, _) async {},
          signInWithGoogle: () async => requests++,
        ),
      ),
    );
    final google = find.text('Sign in with Google');
    await tester.ensureVisible(google);
    await tester.tap(google);
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(find.text('Enter a valid email address.'), findsNothing);
  });
}
