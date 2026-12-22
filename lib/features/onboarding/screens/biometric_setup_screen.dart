import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../navigation/route_names.dart';
import '../../../providers/auth_providers.dart';
import '../widgets/security_step.dart';

final _options = FutureProvider.autoDispose((ref) async {
  final auth = ref.watch(authServiceProvider);
  final pins = ref.watch(pinManagerProvider);
  final (available, enabled, manual) = await (
    auth.isBiometricAvailable(),
    auth.isBiometricEnabled(),
    pins.hasDuressPin(),
  ).wait;
  return (available: available, enabled: enabled, manual: manual);
});

class BiometricSetupScreen extends ConsumerStatefulWidget {
  const BiometricSetupScreen({super.key});

  @override
  ConsumerState<BiometricSetupScreen> createState() => _BiometricSetupState();
}

class _BiometricSetupState extends ConsumerState<BiometricSetupScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _choose(bool biometric) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = ref.read(authServiceProvider);
    try {
      if (biometric) {
        if (!await auth.enableBiometric()) {
          if (!mounted) return;
          setState(() {
            _busy = false;
            _error =
                'Biometrics couldn’t be confirmed. You can try again or keep using your PIN.';
          });
          return;
        }
      } else {
        await auth.disableBiometric();
      }
      if (mounted) context.go(RouteNames.cycleSetup);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Couldn’t save your choice. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = ref.watch(_options);
    final data = options.value;
    return PopScope(
      canPop: false,
      child: SecurityStep(
        step: 3,
        onBack: _busy ? null : () => context.go(RouteNames.duressSetup),
        icon: Icons.fingerprint_rounded,
        title: 'How will you unlock Cara?',
        children: [
          const Text('PIN only', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text(
              'Choose PIN only for better protection if someone might use your face or finger without your consent. Cara will always ask for your code.'),
          const SizedBox(height: 16),
          const Text('Face or fingerprint',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text(
              'Biometrics make everyday access quicker. Your regular PIN still works, too.'),
          if (data?.manual == true) ...[
            const SizedBox(height: 12),
            const Text(
                'With a duress PIN set, Cara always shows the keypad first. Tap Use biometric when you want it.'),
          ],
          const SizedBox(height: 12),
          if (!options.isLoading && data?.available != true)
            const Text(
                'Biometrics aren’t available right now. You can enable them later in Settings → Security.'),
          if (_error != null)
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 18),
          FilledButton(
              onPressed: _busy ? null : () => _choose(false),
              child: const Text('Use PIN only')),
          if (data != null && data.available)
            TextButton(
              onPressed: _busy
                  ? null
                  : data.enabled
                      ? () => context.go(RouteNames.cycleSetup)
                      : () => _choose(true),
              child: Text(
                  data.enabled ? 'Keep biometrics on' : 'Enable biometrics'),
            ),
        ],
      ),
    );
  }
}
