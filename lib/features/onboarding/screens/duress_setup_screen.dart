import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../navigation/route_names.dart';
import '../../../providers/auth_providers.dart';
import '../../settings/widgets/pin_change_dialog.dart';
import '../widgets/security_step.dart';

final _configured = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(pinManagerProvider).hasDuressPin(),
);

class DuressSetupScreen extends ConsumerWidget {
  const DuressSetupScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(_configured);
    final active = configured.value == true;
    void next() => context.go(RouteNames.biometricSetup);
    Future<void> setup() async {
      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const PinChangeDialog(mode: PinChangeMode.enableDuress),
      );
      if (!context.mounted) return;
      ref.invalidate(_configured);
      if (saved == true) next();
    }

    return PopScope(
      canPop: false,
      child: SecurityStep(
        step: 2,
        icon: Icons.shield_outlined,
        title: active ? 'Duress PIN is on' : 'Add a duress PIN?',
        children: [
          const Text(
              'Your regular PIN opens Cara. A separate six-digit duress PIN is for situations where you feel pressured to unlock the app.'),
          const SizedBox(height: 14),
          const Text(
              'Entering it on the lock screen immediately erases your records, settings, reminders and both PINs. Cara returns to the welcome screen without asking for confirmation.'),
          const SizedBox(height: 14),
          const Text(
              'This can’t be undone. Even a test entry erases your data. Backups and files shared outside Cara may still exist.',
              style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 18),
          const Text('You can change this later in Settings → Security.'),
          const SizedBox(height: 20),
          if (configured.hasError)
            TextButton(
                onPressed: () => ref.invalidate(_configured),
                child: const Text('Check PIN status again'))
          else
            FilledButton(
              onPressed: configured.isLoading
                  ? null
                  : active
                      ? next
                      : setup,
              child: Text(active ? 'Continue' : 'Set up duress PIN'),
            ),
          if (!active)
            TextButton(onPressed: next, child: const Text('Skip for now')),
        ],
      ),
    );
  }
}
