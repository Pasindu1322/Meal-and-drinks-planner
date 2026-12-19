import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meal_and_drinks_planner/view/screens/sign_in.dart';

void main() {
  testWidgets('checks email format before submitting each account form', (
    tester,
  ) async {
    final calls = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: SignInScreen(
          signIn: (email, _) async => calls.add(email),
          register: (email, _) async => calls.add(email),
          sendPasswordReset: (email) async => calls.add(email),
          signInWithGoogle: () async {},
        ),
      ),
    );
    Future<void> tap(String text) async {
      final target = find.text(text).last;
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(1), 'Pass1234');
    for (final email in [
      'a@b',
      'a@b..com',
      '.a@b.com',
      'a.@b.com',
      'a..b@test.com',
      'a@-test.com',
      'a@b-.lk',
      'a b@test.lk',
      'a@@test.lk',
      'a@test.12',
      'a@exam_ple.com',
    ]) {
      await tester.enterText(fields.first, email);
      await tap('Sign in');
      expect(find.text('Enter a valid email address.'), findsOneWidget);
    }
    await tap('Create account');
    await tester.enterText(fields.at(1), 'Pass1234');
    await tester.enterText(fields.at(2), 'Pass1234');
    await tap('Create account');
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    await tap('Back to sign in');
    await tap('Forgot password?');
    await tap('Send reset link');
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(calls, isEmpty);
    await tester.enterText(fields.first, ' first.last+plan@my-school.edu.lk ');
    await tap('Send reset link');
    expect(calls, ['first.last+plan@my-school.edu.lk']);
  });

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
