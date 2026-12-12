import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../data/local_planner_store.dart';
import '../../data/planner_remote.dart';
import '../../data/planner_sync_store.dart';
import '../../firebase_options.dart';
import '../../viewmodel/planner_view_model.dart';
import 'planner_home.dart';
import 'sign_in.dart';

class PlannerAccess extends StatefulWidget {
  const PlannerAccess({super.key});

  @override
  State<PlannerAccess> createState() => _PlannerAccessState();
}

class _PlannerAccessState extends State<PlannerAccess> {
  static const _googleWebClientId =
      '908963759957-pddpfh4rd0bm87chnien18soqjui5lr4.apps.googleusercontent.com';
  static const _syncEnabled = bool.fromEnvironment(
    'PLANNER_SYNC_ENABLED',
    defaultValue: true,
  );
  static const _databaseUrl =
      'https://mealplaner-35138-default-rtdb.asia-southeast1.firebasedatabase.app';
  late Stream<User?> _session = _observeSession();
  bool _signingOut = false;
  bool _googleReady = false;

  Stream<User?> _observeSession() async* {
    await Firebase.initializeApp(options: androidFirebaseOptions);
    yield* FirebaseAuth.instance.authStateChanges();
  }

  Future<void> _signInWithGoogle() async {
    final google = GoogleSignIn.instance;
    try {
      if (!_googleReady) {
        await google.initialize(serverClientId: _googleWebClientId);
        _googleReady = true;
      }
      final account = await google.authenticate();
      final token = account.authentication.idToken;
      if (token == null) {
        throw FirebaseAuthException(code: 'google-token-unavailable');
      }
      await FirebaseAuth.instance.signInWithCredential(
        GoogleAuthProvider.credential(idToken: token),
      );
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return;
      throw FirebaseAuthException(
        code: error.code == GoogleSignInExceptionCode.clientConfigurationError
            ? 'google-configuration'
            : 'google-sign-in-failed',
      );
    }
  }

  Future<void> _signOut() async {
    setState(() => _signingOut = true);
    try {
      await FirebaseAuth.instance.signOut();
    } on FirebaseAuthException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not sign out. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  Widget _signedInHome(User account) {
    final uid = account.uid;
    final home = PlannerHome(
      key: ValueKey(uid),
      account: account,
      onSignOut: _signingOut ? null : _signOut,
    );
    if (!_syncEnabled) return home;

    return ProviderScope(
      key: ValueKey(uid),
      overrides: [
        plannerSyncProvider.overrideWith((ref) {
          final local = LocalPlannerStore();
          final database = FirebaseDatabase.instanceFor(
            app: Firebase.app(),
            databaseURL: _databaseUrl,
          );
          final store = PlannerSyncStore(
            remote: FirebasePlannerRemote(database, uid),
            readCache: () => local.readSyncCache(uid),
            writeCache: (snapshot) => local.writeSyncCache(uid, snapshot),
            readLegacy: local.load,
          );
          ref.onDispose(store.close);
          return store;
        }),
      ],
      child: home,
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: _session,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(title: const Text('Meal & Drink Planner')),
            body: Center(
              child: OutlinedButton(
                onPressed: () => setState(() => _session = _observeSession()),
                child: const Text('Retry loading sign-in'),
              ),
            ),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final account = snapshot.data;
        if (account != null) return _signedInHome(account);
        final auth = FirebaseAuth.instance;
        return SignInScreen(
          signIn: (email, password) =>
              auth.signInWithEmailAndPassword(email: email, password: password),
          register: (email, password) => auth.createUserWithEmailAndPassword(
            email: email,
            password: password,
          ),
          signInWithGoogle: _signInWithGoogle,
          sendPasswordReset: (email) =>
              auth.sendPasswordResetEmail(email: email),
        );
      },
    );
  }
}
