import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({
    super.key,
    required this.signIn,
    required this.sendPasswordReset,
    required this.register,
    required this.signInWithGoogle,
  });

  final Future<void> Function(String, String) signIn;
  final Future<void> Function(String, String) register;
  final Future<void> Function(String) sendPasswordReset;
  final Future<void> Function() signInWithGoogle;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

enum _AuthPage { signIn, register, reset }

class _SignInScreenState extends State<SignInScreen> {
  static bool _validEmail(String email) {
    final parts = email.split('@');
    if (email.length > 254 || parts.length != 2) return false;

    // Check the part before @.
    final name = parts.first;
    if (name.isEmpty || name.length > 64) return false;
    if (name.startsWith('.') || name.endsWith('.') || name.contains('..')) {
      return false;
    }
    final local = RegExp(r"^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+$");
    if (!local.hasMatch(name)) return false;

    // Check each part of the domain, including the ending.
    final domain = parts.last.split('.');
    if (domain.length < 2) return false;
    final label = RegExp(r'^[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$');
    if (!domain.every(label.hasMatch)) return false;
    final ending = RegExp(r'^(?:[a-zA-Z]{2,63}|xn--[a-zA-Z0-9-]+)$');
    return ending.hasMatch(domain.last);
  }

  static const _resetConfirmation =
      'If an account matches that email, you’ll receive a password reset link. '
      'Check your inbox and spam folder.';
  static const _ink = Color(0xff24382a);
  static const _muted = Color(0xff556259);
  static const _border = Color(0xffd4dbce);
  static const _paper = Color(0xfffaf8f1);

  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  _AuthPage _page = _AuthPage.signIn;
  bool _busy = false;
  bool _showPassword = false;
  String? _message;
  bool _hasError = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  void _open(_AuthPage page) {
    FocusScope.of(context).unfocus();
    _password.clear();
    _confirmation.clear();
    setState(() {
      _page = page;
      _message = null;
      _hasError = false;
      _showPassword = false;
    });
  }

  Future<void> _submit({bool google = false}) async {
    if (_busy || (!google && !_form.currentState!.validate())) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _message = null;
      _hasError = false;
    });
    final page = _page;
    final email = _email.text.trim();
    String? message;
    var hasError = false;
    try {
      if (google) {
        await widget.signInWithGoogle();
      } else {
        switch (page) {
          case _AuthPage.signIn:
            await widget.signIn(email, _password.text);
            TextInput.finishAutofillContext();
          case _AuthPage.register:
            await widget.register(email, _password.text);
            TextInput.finishAutofillContext();
          case _AuthPage.reset:
            await widget.sendPasswordReset(email);
            message = _resetConfirmation;
        }
      }
    } on FirebaseAuthException catch (error) {
      // Show the same reset message for unknown emails.
      if (page == _AuthPage.reset && error.code == 'user-not-found') {
        message = _resetConfirmation;
      } else {
        hasError = true;
        message = switch (error.code) {
          'network-request-failed' =>
            'Check your internet connection and try again.',
          'too-many-requests' => 'Too many attempts. Please try again later.',
          'invalid-email' => 'Enter a valid email address.',
          'email-already-in-use' =>
            'This email is already registered. Sign in instead.',
          'weak-password' => 'Choose a stronger password.',
          'account-exists-with-different-credential' =>
            'Use the sign-in method you originally used for this email.',
          'google-configuration' =>
            'Google sign-in is unavailable in this build.',
          _ when google => 'Could not sign in with Google. Please try again.',
          _ when page == _AuthPage.reset =>
            'Could not request a reset link. Please try again.',
          _ when page == _AuthPage.register =>
            'Could not create your account. Please try again.',
          'invalid-credential' ||
          'wrong-password' ||
          'user-not-found' ||
          'user-disabled' => 'The email or password is incorrect.',
          _ => 'Could not sign in. Please try again.',
        };
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = message;
          _hasError = hasError;
        });
      }
    }
  }

  InputDecoration _field(String label, IconData icon, {Widget? trailing}) =>
      InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 20),
        suffixIcon: trailing,
        filled: true,
        fillColor: Colors.white,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _border),
        ),
        contentPadding: const EdgeInsets.symmetric(
          vertical: 15,
          horizontal: 14,
        ),
      );

  Widget _fields() {
    final registering = _page == _AuthPage.register;
    final reset = _page == _AuthPage.reset;
    return AutofillGroup(
      key: ValueKey(_page),
      onDisposeAction: AutofillContextAction.cancel,
      child: Form(
        key: _form,
        child: Column(
          children: [
            TextFormField(
              controller: _email,
              enabled: !_busy,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textInputAction: reset
                  ? TextInputAction.done
                  : TextInputAction.next,
              decoration: _field('Email address', Icons.mail_outline_rounded),
              validator: (value) => _validEmail(value?.trim() ?? '')
                  ? null
                  : 'Enter a valid email address.',
              onFieldSubmitted: reset ? (_) => _submit() : null,
            ),
            if (!reset) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _password,
                enabled: !_busy,
                obscureText: !_showPassword,
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: [
                  registering
                      ? AutofillHints.newPassword
                      : AutofillHints.password,
                ],
                textInputAction: registering
                    ? TextInputAction.next
                    : TextInputAction.done,
                decoration: _field(
                  'Password',
                  Icons.lock_outline_rounded,
                  trailing: IconButton(
                    tooltip: _showPassword ? 'Hide password' : 'Show password',
                    onPressed: _busy
                        ? null
                        : () => setState(() => _showPassword = !_showPassword),
                    icon: Icon(
                      _showPassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 20,
                    ),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Enter your password.';
                  }
                  if (registering && value.length < 6) {
                    return 'Use at least 6 characters.';
                  }
                  return null;
                },
                onFieldSubmitted: registering ? null : (_) => _submit(),
              ),
            ],
            if (registering) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _confirmation,
                enabled: !_busy,
                obscureText: !_showPassword,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.done,
                decoration: _field(
                  'Confirm password',
                  Icons.lock_outline_rounded,
                ),
                validator: (value) =>
                    value != null && value.isNotEmpty && value == _password.text
                    ? null
                    : 'Enter the same password again.',
                onFieldSubmitted: (_) => _submit(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _panel(BuildContext context) {
    final theme = Theme.of(context);
    final (title, subtitle, action) = switch (_page) {
      _AuthPage.signIn => (
        'Welcome back',
        'Sign in to plan your meals and drinks.',
        'Sign in',
      ),
      _AuthPage.register => (
        'Create your account',
        'Start planning your meals and drinks.',
        'Create account',
      ),
      _AuthPage.reset => (
        'Reset password',
        'Enter the email you use for your account.',
        'Send reset link',
      ),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontFamily: 'serif',
              fontWeight: FontWeight.w700,
              color: _ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: theme.textTheme.bodyMedium?.copyWith(color: _muted),
          ),
          const SizedBox(height: 18),
          _fields(),
          if (_page == _AuthPage.signIn)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: _busy ? null : () => _open(_AuthPage.reset),
                child: const Text('Forgot password?'),
              ),
            )
          else
            const SizedBox(height: 16),
          if (_message case final message?) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                style: TextStyle(
                  color: _hasError ? theme.colorScheme.error : _ink,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          FilledButton(
            onPressed: _busy ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: _ink,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 50),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: _busy
                ? const SizedBox.square(
                    dimension: 19,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(action),
          ),
          if (_page == _AuthPage.signIn) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 9),
              child: Row(
                children: [
                  Expanded(child: Divider(color: _border)),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: Text('or', style: TextStyle(color: _muted)),
                  ),
                  Expanded(child: Divider(color: _border)),
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _submit(google: true),
              icon: Image.asset(
                'assets/images/google-g.png',
                width: 18,
                height: 18,
              ),
              label: const Text('Sign in with Google'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                foregroundColor: const Color(0xff1f1f1f),
                backgroundColor: Colors.white,
                side: const BorderSide(color: Color(0xff747775)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
            Center(
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.center,
                children: [
                  const Text('New here?', style: TextStyle(color: _muted)),
                  TextButton(
                    onPressed: _busy ? null : () => _open(_AuthPage.register),
                    child: const Text('Create account'),
                  ),
                ],
              ),
            ),
          ] else
            TextButton(
              onPressed: _busy ? null : () => _open(_AuthPage.signIn),
              child: const Text('Back to sign in'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _page == _AuthPage.signIn && !_busy,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _page != _AuthPage.signIn && !_busy) {
        _open(_AuthPage.signIn);
      }
    },
    child: Scaffold(
      backgroundColor: _paper,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 850;
            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: wide ? 920 : 480),
                  child: wide
                      ? Row(
                          children: [
                            const Expanded(child: _AuthHero(height: 520)),
                            const SizedBox(width: 14),
                            Expanded(child: _panel(context)),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _AuthHero(height: 148),
                            _panel(context),
                          ],
                        ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

class _AuthHero extends StatelessWidget {
  const _AuthHero({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(24),
    child: SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/images/weekly-meal-prep.png',
            fit: BoxFit.cover,
            alignment: Alignment.centerRight,
            excludeFromSemantics: true,
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xee14251d), Color(0x1014251d)],
              ),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.bottomStart,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.restaurant_menu_rounded,
                    color: Color(0xfff2d394),
                    size: 24,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Meal & Drink\nPlanner',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      height: 1.15,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
