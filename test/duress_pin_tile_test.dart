import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sola/core/theme/sola_dark_theme.dart';
import 'package:sola/features/settings/widgets/duress_pin_tile.dart';
import 'package:sola/features/settings/widgets/pin_change_dialog.dart';
import 'package:sola/providers/auth_providers.dart';
import 'package:sola/services/auth/auth_service.dart';
import 'package:sola/services/auth/pin_manager.dart';

class _Pins extends Mock implements PinManager {}

class _Auth extends Mock implements AuthService {}

void main() {
  late _Pins pins;
  late _Auth auth;
  late bool enabled;
  setUp(() {
    pins = _Pins();
    auth = _Auth();
    enabled = false;
    when(() => pins.hasDuressPin()).thenAnswer((_) async => enabled);
    when(() => pins.verifyPin(any()))
        .thenAnswer((call) async => call.positionalArguments.first == '1234');
    when(() => pins.configureDuressPin('1234', any())).thenAnswer((call) async {
      enabled = call.positionalArguments.last != null;
    });
  });

  Future<void> open(WidgetTester tester,
      {bool compact = false, bool regular = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize =
        compact ? const Size(320, 568) : const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        pinManagerProvider.overrideWithValue(pins),
        authServiceProvider.overrideWithValue(auth),
      ],
      child: MaterialApp(
        theme: solaDarkTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(compact ? 1.6 : 1)),
          child: child!,
        ),
        home: Scaffold(
            body: regular ? const PinChangeDialog() : const DuressPinTile()),
      ),
    ));
    await tester.pumpAndSettle();
    if (!regular) await tap(tester, 'Duress PIN');
  }

  testWidgets(
      'activation requires a verified regular PIN, two matching codes and explicit consent',
      (tester) async {
    await open(tester);
    await enter(tester, '0000');
    expect(find.textContaining('Incorrect PIN'), findsOneWidget);
    await enter(tester, '1234');
    await enter(tester, '3456');
    expect(find.text('Enter all 6 digits.'), findsOneWidget);
    await enter(tester, '78');
    await enter(tester, '345670');
    expect(find.textContaining('PINs do not match'), findsOneWidget);
    await enter(tester, '345678');
    expect(find.textContaining('immediately deletes'), findsOneWidget);
    expect(
        find.textContaining('external exports, backups or app store records'),
        findsOneWidget);
    expect(find.textContaining('biometric unlock'), findsOneWidget);
    verifyNever(() => pins.configureDuressPin(any(), any()));
    await tap(tester, 'Activate duress PIN');
    verify(() => pins.configureDuressPin('1234', '345678')).called(1);
    expect(find.text('On · Change or turn off'), findsOneWidget);
  });

  testWidgets(
      'a regular PIN prefix is rejected and cancel leaves an existing code unchanged',
      (tester) async {
    enabled = true;
    await open(tester);
    await tap(tester, 'Change duress PIN');
    await enter(tester, '1234');
    await enter(tester, '123456');
    expect(find.textContaining('match your regular PIN'), findsOneWidget);
    await enter(tester, '789012');
    await enter(tester, '789012');
    expect(find.text('Activate new duress PIN'), findsOneWidget);
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    verifyNever(() => pins.configureDuressPin(any(), any()));
    expect(find.text('On · Change or turn off'), findsOneWidget);
  });

  testWidgets(
      'turning off requires verification and a separate action on a compact screen',
      (tester) async {
    enabled = true;
    await open(tester, compact: true);
    await tap(tester, 'Turn off');
    await enter(tester, '0000');
    expect(find.textContaining('Incorrect PIN'), findsOneWidget);
    await enter(tester, '1234');
    verifyNever(() => pins.configureDuressPin(any(), any()));
    await tap(tester, 'Turn off duress PIN');
    verify(() => pins.configureDuressPin('1234', null)).called(1);
    expect(find.textContaining('Off ·'), findsOneWidget);
  });

  testWidgets('normal PIN changes show the specific conflict from the service',
      (tester) async {
    when(() => auth.changePIn('1234', '5432'))
        .thenThrow(ArgumentError('Conflicting first four digits.'));
    await open(tester, regular: true);
    await enter(tester, '1234');
    await enter(tester, '5432');
    await enter(tester, '5432', action: 'Change PIN');
    expect(find.text('Conflicting first four digits.'), findsOneWidget);
    verifyNever(() => pins.configureDuressPin(any(), any()));
  });
}

Future<void> tap(WidgetTester tester, String label) async {
  final target = find.text(label).last;
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> enter(WidgetTester tester, String digits,
    {String action = 'Continue'}) async {
  for (final digit in digits.split('')) {
    await tap(tester, digit);
  }
  await tap(tester, action);
}
