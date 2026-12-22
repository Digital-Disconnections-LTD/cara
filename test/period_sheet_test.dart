import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sola/core/enums/flow_intensity.dart';
import 'package:sola/core/extensions/date_extensions.dart';
import 'package:sola/core/theme/sola_theme.dart';
import 'package:sola/features/calendar/widgets/period_action.dart';
import 'package:sola/providers/cycle_providers.dart';
import 'package:sola/providers/period_action_providers.dart';
import 'package:sola/services/cycle/cycle_detection_service.dart';

class _Service extends Mock implements CycleDetectionService {}

void main() {
  final today = DateTime.now().startOfDay;
  final yesterday = DateTime(today.year, today.month, today.day - 1);
  late _Service service;
  late StreamController<DateTime?> active;

  Future<void> mount(WidgetTester tester, DateTime? initial) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    service = _Service();
    active = StreamController<DateTime?>();
    addTearDown(active.close);
    active.add(initial);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        activePeriodStartProvider.overrideWith((ref) => active.stream),
        cycleDetectionServiceProvider.overrideWithValue(service),
      ],
      child: MaterialApp(
        theme: solaLightTheme(),
        home: const Scaffold(body: Center(child: PeriodAction())),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final button = find.text(label).last;
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('start yesterday and end today with separate flow choices',
      (tester) async {
    await mount(tester, null);
    when(() => service.savePeriodAction(
          activeStart: null,
          date: yesterday,
          flow: FlowIntensity.light,
        )).thenAnswer((_) async => active.add(yesterday));
    when(() => service.savePeriodAction(
          activeStart: yesterday,
          date: today,
          flow: FlowIntensity.heavy,
        )).thenAnswer((_) async => active.add(null));
    await tap(tester, 'Start period');
    await tap(tester, 'Yesterday');
    await tap(tester, 'Light');
    await tap(tester, 'Confirm start');
    await tap(tester, 'End period');
    expect(find.textContaining('2 days'), findsOneWidget);
    await tap(tester, 'Heavy');
    await tap(tester, 'Confirm end');
    expect(find.text('Start period'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('long range requires review and undo requires confirmation',
      (tester) async {
    final old = DateTime(today.year, today.month, today.day - 30);
    await mount(tester, old);
    when(() => service.undoPeriodStart(old))
        .thenAnswer((_) async => active.add(null));
    await tap(tester, 'End period');
    await tap(tester, 'Confirm end');
    await tap(tester, 'Review dates');
    await tap(tester, 'Undo start');
    await tap(tester, 'Cancel');
    verifyZeroInteractions(service);
    await tap(tester, 'Undo start');
    await tap(tester, 'Undo start');
    expect(find.text('Start period'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
