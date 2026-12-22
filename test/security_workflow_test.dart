import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sola/data/database/app_database.dart';
import 'package:sola/features/auth/screens/lock_screen.dart';
import 'package:sola/features/onboarding/screens/onboarding_screen.dart';
import 'package:sola/main.dart';
import 'package:sola/providers/auth_providers.dart';
import 'package:sola/providers/database_provider.dart';
import 'package:sola/providers/export_providers.dart';
import 'package:sola/providers/local_reset_provider.dart';
import 'package:sola/providers/notification_providers.dart';
import 'package:sola/services/auth/auth_service.dart';
import 'package:sola/services/auth/pin_manager.dart';
import 'package:sola/services/export/export_service.dart';
import 'package:sola/services/notification/notification_scheduler.dart';

class _Reports extends Mock implements ExportService {}

class _Alerts extends Mock implements NotificationScheduler {}

class _Database extends AppDatabase {
  _Database() : super(NativeDatabase.memory());
  bool erased = false;
  @override
  Future<void> eraseForConfirmedReset() async {
    erased = true;
    await close();
  }
}

class _Device extends AuthService {
  _Device(PinManager pins) : super(pinManager: pins);
  int prompts = 0;
  @override
  Future<bool> isBiometricAvailable() async => true;
  @override
  Future<bool> enableBiometric() async {
    prompts++;
    await const FlutterSecureStorage()
        .write(key: 'sola_biometric_enabled', value: 'true');
    return true;
  }

  @override
  Future<bool> authenticateWithBiometric() async {
    prompts++;
    return false;
  }
}

void main() {
  for (final enable in [true, false]) {
    testWidgets(
        'onboarding, optional security and lock screen (opt in: $enable)',
        (tester) async {
      final store = <String, String>{};
      FlutterSecureStorage.setMockInitialValues(store);
      final pins = PinManager();
      final auth = _Device(pins);
      final scheduler = _Alerts();
      final reports = _Reports();
      final db = _Database();

      when(() => scheduler.cancelAll()).thenAnswer((_) async {});
      when(() => reports.eraseLocalReports()).thenAnswer((_) async {});
      var restarted = false;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(402, 874);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authServiceProvider.overrideWithValue(auth),
          pinManagerProvider.overrideWithValue(pins),
          databaseProvider.overrideWithBuild((ref, notifier) => db),
          notificationSchedulerProvider.overrideWithValue(scheduler),
          notificationSyncProvider.overrideWith((ref) async {}),
          exportServiceProvider.overrideWithValue(reports),
          restartSessionProvider.overrideWithValue(() {
            restarted = true;
          }),
        ],
        child: const SessionGate(),
      ));
      Future<void> frame() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
      }

      Future<void> tap(String title) async {
        final target = find.text(title).last;
        expect(target, findsOneWidget, reason: title);
        if (target.hitTestable().evaluate().isEmpty) {
          await Scrollable.ensureVisible(tester.element(target),
              alignment: 0.5);
          await frame();
        }
        await tester.tap(target);
        await frame();
      }

      Future<void> digits(String code) async {
        for (final digit in code.split('')) {
          await tap(digit);
        }
      }

      await frame();
      await tap('Skip intro');
      await frame();
      await digits('1234');
      await tap('Continue');
      await frame();
      await digits('1234');
      await tap('Set PIN');
      await frame();
      expect(find.text('Add a duress PIN?'), findsOneWidget);
      if (enable) {
        await tap('Set up duress PIN');
        await frame();
        await digits('1234');
        await tap('Continue');
        await frame();
        await digits('854963');
        await tap('Continue');
        await frame();
        await digits('854963');
        await tap('Continue');
        expect(find.text('Before you activate'), findsOneWidget);
        await tap('Activate duress PIN');
        expect(await pins.hasDuressPin(), isTrue);
      } else {
        await tap('Skip for now');
        expect(await pins.hasDuressPin(), isFalse);
      }
      await frame();
      expect(auth.prompts, 0);
      await tap(enable ? 'Enable biometrics' : 'Use PIN only');
      expect(auth.prompts, enable ? 1 : 0);
      expect(find.text('Set up your cycle'), findsOneWidget);
      await frame();
      await tap('Skip for now');
      await frame();
      expect(find.text('Start period'), findsOneWidget);
      if (enable) {
        await tap('Settings');
        await frame();
        await tester.drag(find.byType(ListView).first, const Offset(0, -440));
        await frame();
        await Scrollable.ensureVisible(tester.element(find.text('Duress PIN')),
            alignment: 0.5);
        await frame();
        await tap('Duress PIN');
        await frame();
        await tap('Change duress PIN');
        await digits('1234');
        await tap('Continue');
        await digits('789012');
        await tap('Continue');
        await digits('789012');
        await tap('Continue');
        await frame();
        await tap('Activate new duress PIN');
        expect(await pins.verifyDuressPin('789012'), isTrue);
        await tap('Duress PIN');
        await tap('Turn off');
        await digits('1234');
        await tap('Continue');
        await frame();
        await tester.tap(find.byTooltip('Cancel'));
        await frame();
        await tap('Lock now');
        await frame();
        expect(find.byType(LockScreen), findsOneWidget);
        expect(auth.prompts, 1,
            reason: 'No automatic biometrics when duress is active');
        await digits('854963');
        await frame();
        expect(restarted, isFalse);
        expect(db.erased, isFalse);
        await digits('78901');
        expect(db.erased, isFalse);
        await digits('2');
        await frame();
        expect(restarted, isTrue);
        expect(store, isEmpty);
        expect(auth.isAuthenticated, isFalse);
        expect(db.erased, isTrue);
        verify(() => scheduler.cancelAll()).called(1);
        verify(() => reports.eraseLocalReports()).called(1);
        expect(find.byType(OnboardingScreen), findsOneWidget);
        await frame();
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
      if (!db.erased) {
        final closed = db.close();
        await frame();
        await closed;
      }
    });
  }
}
