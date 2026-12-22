import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sola/features/auth/screens/lock_screen.dart';
import 'package:sola/providers/auth_providers.dart';
import 'package:sola/services/auth/auth_service.dart';
import 'package:sola/services/auth/pin_manager.dart';

class _Pin extends Mock implements PinManager {}

class _Auth extends Mock implements AuthService {}

void main() {
  for (final length in [4, 5, 6]) {
    testWidgets(
        'lock accepts $length digits without early submission or unwanted biometrics',
        (tester) async {
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final pins = _Pin();
      when(() => pins.verifyDuressPin(any())).thenAnswer((_) async => false);
      final auth = _Auth();
      when(() => auth.isBiometricEnabled()).thenAnswer((_) async => false);
      when(() => auth.isOnboardingComplete()).thenAnswer((_) async => true);
      when(() => auth.authenticateWithPin(any()))
          .thenAnswer((_) async => false);
      await tester.pumpWidget(ProviderScope(overrides: [
        authServiceProvider.overrideWithValue(auth),
        pinManagerProvider.overrideWithValue(pins)
      ], child: const MaterialApp(home: LockScreen())));
      await tester.pump();
      verifyNever(() => auth.authenticateWithBiometric());
      for (var i = 0; i < length; i++) {
        verifyNever(() => auth.authenticateWithPin(any()));
        await tester.tap(find.text('5'));
        await tester.pump();
      }
      if (length < 6) {
        await tester.ensureVisible(find.text('Unlock'));
        await tester.tap(find.text('Unlock'));
        await tester.pump();
      }
      verify(() => auth.authenticateWithPin('5' * length)).called(1);
      if (length == 6) {
        verify(() => pins.verifyDuressPin('555555')).called(1);
      } else {
        verifyNever(() => pins.verifyDuressPin(any()));
      }
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
