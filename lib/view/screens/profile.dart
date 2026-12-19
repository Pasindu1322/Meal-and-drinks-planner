import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/planner_api_settings.dart';
import '../widgets/planner_visuals.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.account,
    required this.canSignOut,
  });

  final User? account;
  final bool canSignOut;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _apiHost = TextEditingController(text: PlannerApiSettings.defaultHost);
  PlannerApiSettings? _apiSettings;
  bool _savingApiHost = false;

  PlannerApiSettings get _settings => _apiSettings ??= PlannerApiSettings();

  @override
  void initState() {
    super.initState();
    _loadApiHost();
  }

  @override
  void dispose() {
    _apiHost.dispose();
    super.dispose();
  }

  Future<void> _loadApiHost() async {
    try {
      final host = await _settings.loadHost();
      if (mounted) _apiHost.text = host;
    } catch (_) {
      // Keep the emulator default when the preference store is unavailable.
    }
  }

  Future<void> _saveApiHost() async {
    // Save the laptop address used by the online summary API.
    final host = _apiHost.text.trim();
    if (!PlannerApiSettings.isValidIpv4(host)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid IPv4 address.')),
      );
      return;
    }
    setState(() => _savingApiHost = true);
    try {
      await _settings.saveHost(host);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Laptop API address saved.')),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save the API address.')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingApiHost = false);
    }
  }

  Future<void> _copyUid(BuildContext context, String uid) async {
    await Clipboard.setData(ClipboardData(text: uid));
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Firebase UID copied.')));
    }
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
                    onPressed: () => _copyUid(context, account.uid),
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

  Widget _apiSettingsCard(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Laptop API address',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          const Text(
            'Enter the laptop IPv4 address only. Example: 192.168.137.1',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _apiHost,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
            ],
            maxLength: 15,
            decoration: const InputDecoration(
              labelText: 'IPv4 address',
              hintText: '10.0.2.2',
              prefixIcon: Icon(Icons.laptop_outlined),
              counterText: '',
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _savingApiHost ? null : _saveApiHost,
            icon: _savingApiHost
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_outlined),
            label: Text(_savingApiHost ? 'Saving...' : 'Save API address'),
          ),
        ],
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
                const SectionTitle('Connection'),
                _apiSettingsCard(context),
                if (widget.canSignOut) ...[
                  const SizedBox(height: 20),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).pop(true),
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
