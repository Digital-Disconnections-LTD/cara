import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sola/core/enums/flow_color.dart';
import 'package:sola/core/enums/flow_intensity.dart';
import 'package:sola/data/database/app_database.dart';
import 'package:sola/data/database/daos/cycle_dao.dart';
import 'package:sola/data/database/daos/period_log_dao.dart';
import 'package:sola/services/cycle/cycle_detection_service.dart';

void main() {
  late AppDatabase db;
  late PeriodLogDao logs;
  late CycleDao cycles;
  late CycleDetectionService service;
  final day = DateTime(2024, 3, 9);
  final last = DateTime(2024, 3, 12);
  final timestamp = day.toIso8601String();

  CycleDetectionService openService() => CycleDetectionService(
        cycleDao: cycles,
        periodLogDao: logs,
        db: db,
      );

  Future<void> start(DateTime date) => service.savePeriodAction(
      activeStart: null, date: date, flow: FlowIntensity.light);
  Future<void> end(DateTime date) => service.savePeriodAction(
      activeStart: day, date: date, flow: FlowIntensity.medium);

  Future<void> seedSetup(String date) => cycles.insertCycle(
        CyclesTableCompanion.insert(
            startDate: date, createdAt: timestamp, updatedAt: timestamp),
      );

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    logs = PeriodLogDao(db);
    cycles = CycleDao(db);
    service = openService();
  });
  tearDown(() => db.close());

  test('a setup day inside an edited period stays visible and removable',
      () async {
    await seedSetup('2024-03-10');
    final setup = DateTime(2024, 3, 10);
    await service
        .editPeriodDates(added: {day}, removed: {}, flow: FlowIntensity.light);
    expect((await cycles.getMonthData(day)).periodStarts, contains(setup));
    expect((await cycles.periodForDay(setup, null))?.startDate, day);
    expect(await cycles.periodForDay(last, null), isNull);
    await service.editPeriodDates(
        added: {}, removed: {setup}, flow: FlowIntensity.light);
    expect((await cycles.getMonthData(day)).periodStarts, [day]);
    expect((await cycles.getCurrentCycle())?.periodLength, 1);
  });

  test('start survives reopening and end merges runs, preserving edited flow',
      () async {
    await seedSetup('2024-02-10');
    await start(day);
    service = openService();
    expect(await service.watchActivePeriodStart().first, day);
    expect((await cycles.getCompletedCycles()).single.cycleLength, 28);
    expect((await cycles.getCompletedCycles()).single.periodLength, isNull);

    await db.transaction(() async {
      await logs.insertLog(PeriodLogsTableCompanion.insert(
        date: '2024-03-11',
        flowIntensity: 'heavy',
        flowColor: const Value('pink'),
        createdAt: timestamp,
        updatedAt: timestamp,
      ));
      await service.processLog(DateTime(2024, 3, 11), true);
    });
    await end(last);
    expect(await service.watchActivePeriodStart().first, isNull);
    final cycle = (await cycles.getCurrentCycle())!;
    expect(cycle.startDate, day);
    expect(cycle.periodLength, 4);
    expect(cycle.endDate, isNull);
    final entries = await logs.getLogsForCycle(cycle.id);
    expect(entries.map((e) => e.flowIntensity), [
      FlowIntensity.light,
      FlowIntensity.medium,
      FlowIntensity.heavy,
      FlowIntensity.medium,
    ]);
    expect(entries[2].flowColor, FlowColor.pink);
    expect(entries.last.date, last);
    expect(await cycles.getCompletedCycles(), hasLength(1));
  });

  test('same-day end leaves one day and an open cycle', () async {
    await start(day);
    await end(day);
    expect((await cycles.getCurrentCycle())!.periodLength, 1);
    expect(await logs.getLogsForDateRange(day, day), hasLength(1));
    expect(await service.watchActivePeriodStart().first, isNull);
  });

  test('stale and invalid actions cannot rewrite the timeline', () async {
    await start(day);
    await expectLater(start(last), throwsStateError);
    expect(() => end(DateTime(2024, 3, 8)), throwsArgumentError);
    expect(() => end(DateTime.now().add(const Duration(days: 2))),
        throwsArgumentError);
    await end(day);
    await expectLater(end(last), throwsStateError);
    await expectLater(service.undoPeriodStart(day), throwsStateError);
    expect(await logs.getLogsForDateRange(day, last), hasLength(1));
  });

  test('removing first day moves the cycle without breaking foreign keys',
      () async {
    await start(day);
    await end(last);
    await start(day);
    await db.transaction(() async {
      await logs
          .deleteLog((await logs.getLogsForDateRange(day, day)).single.id);
      await service.processLog(day, false);
    });
    expect(await service.watchActivePeriodStart().first, isNull);
    final cycle = (await cycles.getCurrentCycle())!;
    expect(cycle.startDate, DateTime(2024, 3, 10));
    expect(await logs.getLogsForCycle(cycle.id), hasLength(3));
  });

  test('undo restores setup and leaves notes and symptoms in place', () async {
    await seedSetup('2024-03-09');
    await db.into(db.dailyNotesTable).insert(DailyNotesTableCompanion.insert(
          date: '2024-03-09',
          content: 'keep',
          createdAt: timestamp,
          updatedAt: timestamp,
        ));
    await db
        .into(db.symptomEntriesTable)
        .insert(SymptomEntriesTableCompanion.insert(
          date: '2024-03-09',
          symptomId: 1,
          severity: 2,
          createdAt: timestamp,
        ));
    await start(day);
    await service.undoPeriodStart(day);
    expect(await service.watchActivePeriodStart().first, isNull);
    expect(await logs.getLogsForDateRange(day, day), isEmpty);
    expect((await cycles.getCurrentCycle())!.periodLength, isNull);
    expect((await db.select(db.dailyNotesTable).getSingle()).content, 'keep');
    expect((await db.select(db.symptomEntriesTable).getSingle()).severity, 2);
  });

  test('undo removes accidental cycle and restores previous cycle', () async {
    await seedSetup('2024-02-10');
    await start(day);
    await service.undoPeriodStart(day);
    expect((await cycles.getCurrentCycle())!.startDate, DateTime(2024, 2, 10));
    expect(await cycles.getCompletedCycles(), isEmpty);
    expect(await logs.getLogsForDateRange(day, last), isEmpty);
  });

  test('undo never removes independently edited or pre-existing flow',
      () async {
    await start(day);
    final log = (await logs.getLogsForDateRange(day, day)).single;
    await db.transaction(() async {
      await logs.updateLog(log.id,
          const PeriodLogsTableCompanion(flowIntensity: Value('heavy')));
      await service.processLog(day, true);
    });
    await service.undoPeriodStart(day);
    await start(day);
    await service.undoPeriodStart(day);
    expect((await logs.getLogsForDateRange(day, day)).single.flowIntensity,
        FlowIntensity.heavy);
  });

  test('remove verifies dates, clears active and preserves prior periods',
      () async {
    await seedSetup('2024-02-10');
    await start(day);
    final id = (await cycles.getCurrentCycle())!.id;
    await end(last);
    await expectLater(
      service.removePeriod(cycleId: id, start: day, end: day),
      throwsStateError,
    );
    expect(await logs.getLogsForCycle(id), hasLength(4));
    await start(last);
    await service.removePeriod(cycleId: id, start: day, end: last);
    expect(await service.watchActivePeriodStart().first, isNull);
    expect(await logs.getLogsForCycle(id), isEmpty);
    final setup = (await cycles.getCurrentCycle())!;
    expect(setup.startDate, DateTime(2024, 2, 10));
    await service.removePeriod(
        cycleId: setup.id, start: setup.startDate, end: setup.startDate);
    await start(day);
    expect(await cycles.getCompletedCycles(), isEmpty);
  });

  test('remove setup-only date before any logs', () async {
    await seedSetup('2024-03-09');
    await service.removePeriod(
        cycleId: (await cycles.getCurrentCycle())!.id, start: day, end: day);
    expect(await cycles.getCurrentCycle(), isNull);
  });

  test(
      'mixed edits remove active and setup starts, merge days and keep prior flow',
      () async {
    final setup = DateTime(2024, 2, 10);
    await seedSetup('2024-02-10');
    await start(day);
    await end(last);
    await start(day);
    final following = DateTime(2024, 3, 13);
    await service.editPeriodDates(
      added: {following, DateTime(2024, 3, 13, 22)},
      removed: {setup, day},
      flow: FlowIntensity.heavy,
    );
    expect(await service.watchActivePeriodStart().first, isNull);
    expect(await cycles.getCompletedCycles(), isEmpty);
    final cycle = (await cycles.getCurrentCycle())!;
    expect(cycle.periodLength, 4);
    expect(cycle.startDate, DateTime(2024, 3, 10));
    final entries = await logs.getLogsForCycle(cycle.id);
    expect(entries.first.flowIntensity, FlowIntensity.medium);
    expect(entries.last.flowIntensity, FlowIntensity.heavy);
    expect(entries.last.date, following);
  });

  test('stale or future selections reject the entire edit', () async {
    await start(day);
    Future<void> edit(DateTime add, DateTime remove) => service.editPeriodDates(
          added: {add},
          removed: {remove},
          flow: FlowIntensity.light,
        );
    await expectLater(edit(last, DateTime(2024, 3, 8)), throwsStateError);
    await expectLater(edit(day, last), throwsStateError);
    await expectLater(edit(DateTime.now().add(const Duration(days: 2)), day),
        throwsArgumentError);
    expect(await service.watchActivePeriodStart().first, day);
    expect(await logs.getLogsForDateRange(day, last), hasLength(1));
  });

  test('failed final marker write rolls back log and cycle', () async {
    await db.customStatement("""
      CREATE TRIGGER reject_marker BEFORE INSERT ON settings
      WHEN NEW.key = 'active_period_start'
      BEGIN SELECT RAISE(ABORT, 'failure'); END;
    """);
    await expectLater(start(day), throwsA(anything));
    expect(await cycles.getCurrentCycle(), isNull);
    expect(await logs.getLogsForDateRange(day, day), isEmpty);
    expect(await service.watchActivePeriodStart().first, isNull);
  });
}
