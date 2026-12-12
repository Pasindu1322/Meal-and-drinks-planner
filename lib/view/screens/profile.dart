import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/food_search_settings.dart';
import '../widgets/planner_visuals.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.account,
    required this.canSignOut,
    this.settings = const FoodSearchSettings(),
  });

  final User? account;
  final bool canSignOut;
  final FoodSearchSettings settings;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _form = GlobalKey<FormState>();
  final _address = TextEditingController();
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadEndpoint();
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _loadEndpoint() async {
    try {
      final endpoint = await widget.settings.loadEndpoint();
      if (mounted) _address.text = FoodSearchSettings.displayAddress(endpoint);
    } catch (_) {
      if (mounted) _showMessage('Could not load the saved API address.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveEndpoint({bool useDefault = false}) async {
    if (_loading || _saving) return;
    Uri? endpoint;
    if (!useDefault) {
      if (!_form.currentState!.validate()) return;
      final entered = FoodSearchSettings.parseEndpoint(_address.text)!;
      endpoint = entered.path.isEmpty || entered.path == '/'
          ? entered.replace(path: '/search')
          : entered;
    }
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      await widget.settings.saveOverride(endpoint);
      if (!mounted) return;
      _form.currentState?.reset();
      _address.text = FoodSearchSettings.displayAddress(
        endpoint ?? FoodSearchSettings.defaultEndpoint,
      );
      _showMessage(
        useDefault ? 'Default API address restored.' : 'API address saved.',
      );
    } catch (_) {
      if (mounted) _showMessage('Could not save the API address.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _copyUid(String uid) async {
    await Clipboard.setData(ClipboardData(text: uid));
    if (mounted) _showMessage('Firebase UID copied.');
  }

  Widget _accountCard(BuildContext context) {
    final account = widget.account;
    final name = account?.displayName?.trim() ?? '';
    final email = account?.email;
    final theme = Theme.of(context);
    final label = name.isNotEmpty ? name : email ?? 'Local planner';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: theme.colorScheme.primaryContainer,
                  foregroundColor: theme.colorScheme.onPrimaryContainer,
                  child: const Icon(Icons.person_outline_rounded),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: theme.textTheme.titleMedium),
                      if (name.isNotEmpty && email != null)
                        Text(email, style: theme.textTheme.bodyMedium),
                    ],
                  ),
                ),
              ],
            ),
            if (account != null) ...[
              const SizedBox(height: 12),
              const Divider(),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Firebase UID', style: theme.textTheme.labelLarge),
                        const SizedBox(height: 4),
                        SelectableText(account.uid),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => _copyUid(account.uid),
                    icon: const Icon(Icons.copy_rounded),
                    tooltip: 'Copy Firebase UID',
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _apiCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              kDebugMode
                  ? 'Enter 10.0.2.2 for the emulator or your laptop’s Wi-Fi IP on a phone.'
                  : 'Enter the HTTPS address of your food search server.',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _address,
              enabled: !_loading && !_saving,
              keyboardType: TextInputType.url,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: kDebugMode ? 'IP address' : 'HTTPS address',
                hintText: kDebugMode
                    ? '10.168.9.1'
                    : 'https://example.com/search',
                prefixIcon: Icon(Icons.link_rounded),
              ),
              validator: (value) =>
                  FoodSearchSettings.parseEndpoint(value ?? '') == null
                  ? (kDebugMode
                        ? 'Enter a private IP address or a valid API URL.'
                        : 'Enter a valid HTTPS URL.')
                  : null,
              onFieldSubmitted: (_) => _saveEndpoint(),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton(
                  onPressed: _loading || _saving ? null : _saveEndpoint,
                  child: const Text('Save'),
                ),
                TextButton(
                  onPressed: _loading || _saving
                      ? null
                      : () => _saveEndpoint(useDefault: true),
                  child: const Text('Use default'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Profile')),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('Account'),
                _accountCard(context),
                const SizedBox(height: 20),
                const SectionTitle('Laptop API address'),
                _apiCard(),
                if (widget.canSignOut) ...[
                  const SizedBox(height: 20),
                  OutlinedButton.icon(
                    onPressed: _saving
                        ? null
                        : () => Navigator.of(context).pop(true),
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Sign out'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
