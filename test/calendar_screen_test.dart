import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sola/core/enums/flow_intensity.dart';
import 'package:sola/core/enums/symptom_severity.dart';
import 'package:sola/core/extensions/date_extensions.dart';
import 'package:sola/core/theme/sola_dark_theme.dart';
import 'package:sola/core/theme/sola_theme.dart';
import 'package:sola/data/database/daos/daily_note_dao.dart';
import 'package:sola/data/models/cycle_prediction_model.dart';
import 'package:sola/data/models/day_data_model.dart';
import 'package:sola/data/models/period_log_model.dart';
import 'package:sola/data/models/symptom_entry_model.dart';
import 'package:sola/features/calendar/screens/calendar_screen.dart';
import 'package:sola/features/calendar/widgets/day_cell.dart';
import 'package:sola/features/calendar/widgets/cycle_calendar.dart';
import 'package:sola/navigation/route_names.dart';
import 'package:sola/providers/calendar_providers.dart';
import 'package:sola/providers/cycle_providers.dart';
import 'package:sola/providers/database_provider.dart';
import 'package:sola/providers/period_action_providers.dart';

class _Notes extends Mock implements DailyNoteDao {}

void main() {
  final today = DateTime.now().startOfDay;
  final past = DateTime(today.year - 1, 12, 12);
  final future = DateTime(today.year + 1, 1, 30);

  Future<void> pumpHome(WidgetTester tester,
      {bool compact = false,
      DateTime? activeStart,
      DateTime? fertileStart}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize =
        compact ? const Size(320, 568) : const Size(390, 844);
    addTearDown(tester.view.reset);
    final notes = _Notes();
    when(() => notes.getNoteForDate(past)).thenAnswer((_) async => null);
    when(() => notes.getNoteForDate(today)).thenAnswer((_) async => null);
    final router = GoRouter(
      initialLocation: RouteNames.calendar,
      routes: [
        GoRoute(
            path: RouteNames.calendar,
            builder: (_, __) => const CalendarScreen()),
        GoRoute(
            path: RouteNames.log,
            builder: (_, __) => Consumer(
                builder: (_, ref, __) => Text(
                    'Editing ${ref.watch(selectedDateProvider).formatted}'))),
        GoRoute(
            path: RouteNames.insights,
            builder: (_, __) => const Text('Analysis')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        dailyNoteDaoProvider.overrideWithValue(notes),
        currentCycleProvider.overrideWith((_) => Stream.value(null)),
        activePeriodStartProvider
            .overrideWith((_) => Stream.value(activeStart)),
        focusedMonthProvider.overrideWith((_) => past),
        isEstimateFromSettingsProvider.overrideWithValue(true),
        predictionProvider.overrideWith((_) async => CyclePredictionModel(
              predictedStart: future,
              predictedEnd: DateTime(future.year, 2, 3),
              fertileWindowStart: fertileStart ?? DateTime(future.year, 1, 10),
              fertileWindowEnd: fertileStart == null
                  ? DateTime(future.year, 1, 16)
                  : DateUtils.addDaysToDate(fertileStart, 6),
              confidence: 0,
            )),
        monthDataCacheProvider.overrideWith((ref, month) async {
          final days = <DateTime, DayDataModel>{};
          for (var day = 1;
              day <= DateUtils.getDaysInMonth(month.year, month.month);
              day++) {
            final date = DateTime(month.year, month.month, day);
            days[date] = DayDataModel(
              date: date,
              periodLog: date == past
                  ? PeriodLogModel(
                      id: 1,
                      date: date,
                      flowIntensity: FlowIntensity.medium,
                      createdAt: date,
                      updatedAt: date)
                  : null,
              symptomEntries: [
                if (date == past)
                  SymptomEntryModel(
                      id: 1,
                      date: date,
                      symptomId: 1,
                      severity: SymptomSeverity.mild,
                      createdAt: date),
              ],
            );
          }
          return days;
        }),
      ],
      child: MaterialApp.router(
        theme: compact ? solaDarkTheme() : solaLightTheme(),
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(compact ? 1.6 : 1)),
          child: child!,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder dayNumber(String label) => find.descendant(
      of: find.byType(CycleCalendar), matching: find.text(label));
  DayCell cell(WidgetTester tester, String label) => tester.widget<DayCell>(
      find.ancestor(of: dayNumber(label), matching: find.byType(DayCell)));

  testWidgets(
      'period and symptom marks coexist, editing opens the exact local date',
      (tester) async {
    await pumpHome(tester);
    expect(cell(tester, '12').mark, DayMark.recorded);
    expect(cell(tester, '12').hasSymptoms, isTrue);
    expect(find.bySemanticsLabel(RegExp('Period logged, Symptoms logged')),
        findsOneWidget);
    await tester.tap(dayNumber('12'));
    await tester.pumpAndSettle();
    expect(find.text('Medium flow'), findsOneWidget);
    expect(find.text('Remove period'), findsOneWidget);
    await tester.tap(find.text('Edit entry'));
    await tester.pumpAndSettle();
    expect(find.text('Editing ${past.formatted}'), findsOneWidget);
  });

  testWidgets(
      'forecast jumps to month, explains future days and returns to today',
      (tester) async {
    await pumpHome(tester);
    expect(find.textContaining('Based on your settings'), findsOneWidget);
    await tester.tap(find.text('Jan 30 – Feb 3'));
    await tester.pumpAndSettle();
    expect(find.text(future.monthYear), findsOneWidget);
    expect(cell(tester, '30').mark, DayMark.predicted);
    expect(cell(tester, '15').mark, DayMark.fertile);
    await tester.tap(dayNumber('15'));
    await tester.pumpAndSettle();
    expect(find.textContaining('estimated fertile window'), findsOneWidget);
    expect(find.text('Log this day'), findsNothing);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(find.text(today.monthYear), findsOneWidget);
    expect(cell(tester, '${today.day}').isToday, isTrue);
  });

  testWidgets('counts down to likely fertile days before the next period',
      (tester) async {
    await pumpHome(tester, fertileStart: DateUtils.addDaysToDate(today, 4));
    expect(find.text('Likely fertile in 4 days'), findsOneWidget);
  });

  testWidgets(
      'an active period offers an end date even before the flow is saved',
      (tester) async {
    final start = DateUtils.addDaysToDate(today, -2);
    await pumpHome(tester, activeStart: start);
    expect(find.text('Period day 3'), findsOneWidget);
    expect(find.text('End period'), findsOneWidget);
    await tester.tap(find.text('TODAY'));
    await tester.pumpAndSettle();
    expect(find.text('Period in progress since ${start.shortFormatted}.'),
        findsOneWidget);
    expect(find.text('End period on this day'), findsOneWidget);
  });

  testWidgets('today on the week strip opens today even when browsing history',
      (tester) async {
    await pumpHome(tester);
    expect(find.text(past.monthYear), findsOneWidget);
    await tester.tap(find.text('TODAY'));
    await tester.pumpAndSettle();
    expect(find.text('Start period on this day'), findsOneWidget);
    await tester.tap(find.text('Log this day'));
    await tester.pumpAndSettle();
    expect(find.text('Editing ${today.formatted}'), findsOneWidget);
  });

  testWidgets(
      'Edit dates opens the visible calendar and can jump to last month',
      (tester) async {
    await pumpHome(tester);
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit dates'));
    await tester.pumpAndSettle();
    final previous = DateTime(today.year, today.month - 1);
    final jump = find.text('Go to ${previous.monthYear}');
    await tester.ensureVisible(jump);
    await tester.tap(jump);
    await tester.pumpAndSettle();
    expect(find.text(previous.monthYear).hitTestable(), findsOneWidget);
  });

  testWidgets('the date editor opens and cancels without changing the month',
      (tester) async {
    await pumpHome(tester);
    await tester.ensureVisible(find.text('Edit period dates'));
    await tester.tap(find.text('Edit period dates'));
    await tester.pumpAndSettle();
    expect(find.text(past.monthYear), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text(past.monthYear), findsOneWidget);
    expect(cell(tester, '12').mark, DayMark.recorded);
  });

  testWidgets(
      'compact dark layout scrolls to legend and provides a charts shortcut',
      (tester) async {
    await pumpHome(tester, compact: true);
    await tester.ensureVisible(find.text('Symptoms'));
    await tester.pumpAndSettle();
    expect(find.text('Symptoms').hitTestable(), findsOneWidget);
    await tester.ensureVisible(find.text('Charts'));
    await tester.tap(find.text('Charts'));
    await tester.pumpAndSettle();
    expect(find.text('Analysis'), findsOneWidget);
  });
}
