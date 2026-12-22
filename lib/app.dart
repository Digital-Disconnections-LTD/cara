import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/sola_dark_theme.dart';
import 'core/theme/sola_theme.dart';
import 'navigation/app_router.dart';
import 'providers/auth_providers.dart';
import 'providers/settings_providers.dart';
import 'providers/notification_providers.dart';
import 'providers/coffee_providers.dart';

/// Schedule reminders only after authentication and refresh local times on resume.
class SolaApp extends ConsumerStatefulWidget {
  const SolaApp({super.key});

  @override
  ConsumerState<SolaApp> createState() => _SolaAppState();
}

class _SolaAppState extends ConsumerState<SolaApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    final manager = ref.read(appLockManagerProvider);
    _lifecycle = AppLifecycleListener(
      onPause: () {
        if (ref.read(authStateProvider).isAuthenticated) manager.onAppPaused();
      },
      onResume: () {
        if (!ref.read(authStateProvider).isAuthenticated) return;
        final seconds = ref.read(autoLockTimeoutProvider);
        manager.timeout = Duration(seconds: seconds);
        if (seconds > 0 && manager.onAppResumed()) {
          ref.read(authStateProvider.notifier).lock();
          return;
        }
        manager.unlock();
        ref.invalidate(notificationSyncProvider);
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    ref.listen(coffeePurchasesProvider, (_, __) {});
    if (ref.watch(authStateProvider.select((state) => state.isAuthenticated))) {
      ref.watch(autoLockTimeoutProvider);
      ref.listen(notificationSyncProvider, (_, __) {});
    }

    return MaterialApp.router(
      title: 'Cara',
      debugShowCheckedModeBanner: false,
      theme: solaLightTheme(),
      darkTheme: solaDarkTheme(),
      themeMode: ThemeMode.system,
      routerConfig: router,
    );
  }
}
