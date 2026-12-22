import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sola/core/enums/symptom_category.dart';
import 'package:sola/core/theme/sola_dark_theme.dart';
import 'package:sola/core/theme/sola_theme.dart';
import 'package:sola/data/models/cycle_model.dart';
import 'package:sola/data/models/symptom_stat_model.dart';
import 'package:sola/features/insights/screens/insights_screen.dart';
import 'package:sola/features/insights/widgets/day_chart.dart';
import 'package:sola/providers/cycle_providers.dart';
import 'package:sola/providers/period_action_providers.dart';
import 'package:sola/providers/symptom_providers.dart';
import 'package:sola/services/cycle/cycle_prediction_service.dart';

void main() {
  final today = DateUtils.dateOnly(DateTime.now());
  final start = DateUtils.addDaysToDate(today, -3);
  final current =
      CycleModel(id: 1, startDate: start, createdAt: start, updatedAt: start);
  final history = <CycleModel>[];
  var cursor = start;
  for (final length in [29, 28, 31, 27, 30, 27, 34]) {
    final previous = DateUtils.addDaysToDate(cursor, -length);
    history.add(current.copyWith(
        id: 2 + history.length,
        startDate: previous,
        endDate: DateUtils.addDaysToDate(cursor, -1),
        cycleLength: length,
        periodLength: history.length == 2 ? null : 5));
    cursor = previous;
  }

  Future<void> pumpInsights(WidgetTester tester,
      {CycleModel? cycle,
      int count = 0,
      bool active = false,
      bool compact = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize =
        compact ? const Size(320, 568) : const Size(390, 844);
    addTearDown(tester.view.reset);
    final data = history.take(count).toList();
    final estimate = cycle == null
        ? null
        : CyclePredictionService().predictNextCycle(data,
            currentStart: cycle.startDate,
            defaultCycleLength: 28,
            defaultPeriodLength: 5);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentCycleProvider.overrideWith((_) => Stream.value(cycle)),
        activePeriodStartProvider.overrideWith(
            (_) => Stream.value(active ? cycle!.startDate : null)),
        completedCyclesProvider.overrideWith((_) async => data),
        predictionProvider.overrideWith((_) async => estimate),
        symptomStatsProvider.overrideWith((_, range) async => [
              if (count > 0)
                const SymptomStat(
                    symptomId: 1,
                    symptomName: 'Headache',
                    category: SymptomCategory.pain,
                    iconName: 'pain',
                    occurrenceCount: 3,
                    averageSeverity: 2),
            ]),
      ],
      child: MaterialApp(
        theme: compact ? solaDarkTheme() : solaLightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(compact ? 2 : 1)),
          child: child!,
        ),
        home: const InsightsScreen(),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('empty state gives a next step without inventing dates',
      (tester) async {
    await pumpInsights(tester);
    expect(find.textContaining('first period'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(DayChart), findsNothing);
  });

  testWidgets(
      'settings forecast distinguishes unrecorded length and offers a fertile date range',
      (tester) async {
    await pumpInsights(tester, cycle: current);
    expect(find.byType(CircularProgressIndicator), findsNWidgets(4));
    expect(find.textContaining('Dates estimated from your settings'),
        findsOneWidget);
    expect(find.byType(DayChart), findsNothing);
    await tester.tap(find.widgetWithText(Tab, 'Period'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Length not recorded'), findsOneWidget);
    await tester.tap(find.widgetWithText(Tab, 'Fertile'));
    await tester.pumpAndSettle();
    expect(find.text('Fertile window'), findsOneWidget);
    expect(find.textContaining('birth control'), findsOneWidget);
  });

  testWidgets(
      'current vs latest, then the newest six oldest-first and logged symptoms',
      (tester) async {
    await pumpInsights(tester,
        cycle: current.copyWith(periodLength: 4), count: 7);

    final charts = tester.widgetList<DayChart>(find.byType(DayChart));
    final pairs = charts.first.groups;
    expect(pairs.first.previous, 29);
    expect(pairs[1].current, 4);
    expect(pairs[1].previous, 5);

    await tester.drag(
        find.byKey(const PageStorageKey('cycle')), const Offset(0, -520));
    await tester.pumpAndSettle();
    expect(
        tester
            .widgetList<DayChart>(find.byType(DayChart))
            .last
            .groups
            .map((g) => g.current),
        [27, 30, 27, 31, 28, 29]);
    await tester.drag(
        find.byKey(const PageStorageKey('cycle')), const Offset(0, -330));
    await tester.pumpAndSettle();
    expect(find.text('Headache'), findsOneWidget);
    await tester.tap(find.widgetWithText(Tab, 'Period'));
    await tester.pumpAndSettle();
    await tester.drag(
        find.byKey(const PageStorageKey('period')), const Offset(0, -330));
    await tester.pumpAndSettle();
    final period = tester.widget<DayChart>(find.byType(DayChart));
    expect(period.groups[3].current, isNull);
  });

  testWidgets(
      'period still active past estimated end does not imply a later phase',
      (tester) async {
    final earlier = DateUtils.addDaysToDate(today, -8);
    await pumpInsights(tester,
        cycle: current.copyWith(startDate: earlier, periodLength: 1),
        active: true);
    expect(find.text('Period in progress'), findsOneWidget);
    expect(find.textContaining('Day 9'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('passed estimates never advance the cycle without a log',
      (tester) async {
    final earlier = DateUtils.addDaysToDate(today, -40);
    await pumpInsights(tester, cycle: current.copyWith(startDate: earlier));
    expect(find.text('Day 41'), findsOneWidget);
    expect(find.textContaining('passed the estimate'), findsOneWidget);
    await tester.tap(find.widgetWithText(Tab, 'Period'));
    await tester.pumpAndSettle();
    expect(find.text('Past period estimate'), findsOneWidget);
  });

  testWidgets('small dark display with doubled text and a running period',
      (tester) async {
    await pumpInsights(tester,
        cycle: current.copyWith(periodLength: 1),
        count: 6,
        active: true,
        compact: true);
    expect(find.text('Day 4'), findsOneWidget);
    for (int i = 0; i < 5; i++) {
      await tester.drag(
          find.byKey(const PageStorageKey('cycle')), const Offset(0, -350));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.widgetWithText(Tab, 'Period'));
    await tester.pumpAndSettle();
    expect(find.text('Period in progress'), findsOneWidget);
    expect(find.textContaining('1 day logged'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.widgetWithText(Tab, 'Fertile'));
    await tester.pumpAndSettle();
    expect(find.text('Fertile window'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
