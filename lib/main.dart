import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'providers/auth_providers.dart';
import 'providers/local_reset_provider.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CaraRoot());
}

/// A full reset replaces the entire provider container, including the router.
/// No previous screen or cached provider is retained in the new session.
class CaraRoot extends StatefulWidget {
  const CaraRoot({super.key});
  @override
  State<CaraRoot> createState() => _CaraRootState();
}

class _CaraRootState extends State<CaraRoot> {
  int _session = 0;
  void _restart() {
    if (mounted) setState(() => _session++);
  }

  @override
  Widget build(BuildContext context) => ProviderScope(
        key: ValueKey(_session),
        overrides: [restartSessionProvider.overrideWithValue(_restart)],
        child: const SessionGate(),
      );
}

final _startup = FutureProvider<void>((ref) async {
  await ref.read(localResetProvider).resumeIfNeeded();
  if (ref.mounted) await ref.read(authStateProvider.notifier).initialized;
});

/// On interrupted cleanup, never route to a live session or let setup write
/// a new key over an incomplete reset. No reason for the reset is displayed.
class SessionGate extends ConsumerWidget {
  const SessionGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref.watch(_startup).when(
        data: (_) => const SolaApp(),
        loading: () => const ColoredBox(color: Color(0xFF305672)),
        error: (_, __) => MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () {
                  ref.invalidate(authStateProvider);
                  ref.invalidate(_startup);
                },
                child: const Text('Couldn’t open Cara. Try again'),
              ),
            ),
          ),
        ),
      );
}
