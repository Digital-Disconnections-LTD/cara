import 'package:drift/drift.dart';

import '../../core/enums/flow_intensity.dart';
import '../../core/extensions/date_extensions.dart';
import '../../core/utils/date_utils.dart';
import '../../data/database/app_database.dart';
import '../../data/database/daos/cycle_dao.dart';
import '../../data/database/daos/period_log_dao.dart';
import '../../data/database/daos/settings_dao.dart';

class CycleDetectionService {
  final CycleDao _cycleDao;
  final PeriodLogDao _periodLogDao;
  final AppDatabase _db;

  CycleDetectionService({
    required CycleDao cycleDao,
    required PeriodLogDao periodLogDao,
    required AppDatabase db,
  })  : _cycleDao = cycleDao,
        _periodLogDao = periodLogDao,
        _db = db;

  // A period ends on the last bleeding day. A cycle stays open until
  // the next period starts, so its endDate cannot track this state.
  static const _activeStart = 'active_period_start';
  static const _createdStartLog = 'period_start_created_log_id';
  static const _setupStart = SettingsDao.cycleSetupStart;

  // An orphaned marker must never recreate a deleted day.
  Selectable<TypedResult> _activeQuery() {
    final settings = _db.settingsTable;
    final logs = _db.periodLogsTable;
    return _db.select(settings).join([
      innerJoin(logs, logs.date.equalsExp(settings.value), useColumns: false),
    ])
      ..where(settings.key.equals(_activeStart));
  }

  DateTime? _readStart(TypedResult? row) {
    if (row == null) return null;
    final start = DateTime.tryParse(row.readTable(_db.settingsTable).value);
    return start == null || start.isAfterToday ? null : start.startOfDay;
  }

  Stream<DateTime?> watchActivePeriodStart() =>
      _activeQuery().watchSingleOrNull().map(_readStart).distinct();

  /// With no [activeStart], record just the first day. With one, fill in
  /// missing days up to and including [date]. Never replace daily edits.
  Future<void> savePeriodAction({
    required DateTime? activeStart,
    required DateTime date,
    required FlowIntensity flow,
  }) {
    final day = date.startOfDay;
    final start = activeStart?.startOfDay ?? day;
    if (day.isAfterToday || day.isBefore(start) || start.year < 2000) {
      throw ArgumentError('Invalid period dates');
    }
    return _db.transaction(() async {
      final current = _readStart(await _activeQuery().getSingleOrNull());
      if (current != activeStart?.startOfDay) {
        throw StateError('Period changed since the sheet opened');
      }

      final now = DateTime.now().toIso8601String();
      final existing = await _periodLogDao.getLogsForDateRange(start, day);
      final recorded = existing.map((log) => log.date).toSet();
      final days = SolaDateUtils.dateRange(start, day);
      int? insertedId;
      for (final date in days.where((date) => !recorded.contains(date))) {
        insertedId =
            await _periodLogDao.insertLog(PeriodLogsTableCompanion.insert(
          date: SolaDateUtils.toIso8601Date(date),
          flowIntensity: flow.name,
          createdAt: now,
          updatedAt: now,
        ));
      }
      await _reconcileCycles();
      if (activeStart == null) {
        final settings = SettingsDao(_db);
        await settings.setSetting(
            _activeStart, SolaDateUtils.toIso8601Date(day));
        await settings.setSetting(
            _createdStartLog, insertedId?.toString() ?? '');
      } else {
        await _clearActive();
      }
    });
  }

  Future<void> _clearActive() async {
    await (_db.delete(_db.settingsTable)
          ..where((t) => t.key.isIn([_activeStart, _createdStartLog])))
        .go();
  }

  /// Only the particular row created by Start is eligible for removal.
  /// Pre-existing entries and entries subsequently edited in Log stay put.
  Future<void> undoPeriodStart(DateTime start) => _db.transaction(() async {
        if (_readStart(await _activeQuery().getSingleOrNull()) != start) {
          throw StateError('Period changed since the sheet opened');
        }
        final id = await SettingsDao(_db).getSetting(_createdStartLog);
        final logs = await _periodLogDao.getLogsForDateRange(start, start);
        if (id == logs.single.id.toString()) {
          await _periodLogDao.deleteLog(logs.single.id);
          await _reconcileCycles();
        }
        await _clearActive();
      });

  /// Re-check the exact days shown for confirmation before deleting. An
  /// onboarding start can be the only evidence for one day of the run.
  Future<void> removePeriod({
    required int cycleId,
    required DateTime start,
    required DateTime end,
  }) =>
      _db.transaction(() async {
        final period = await _cycleDao.periodForDay(start, cycleId);
        final length = SolaDateUtils.calendarDaysBetween(start, end) + 1;
        if (period == null ||
            !period.startDate.isSameDay(start) ||
            (period.periodLength ?? 1) != length) {
          throw StateError('Period dates changed');
        }
        final settings = SettingsDao(_db);
        final setup =
            DateTime.tryParse(await settings.getSetting(_setupStart) ?? '');
        final includesSetup =
            setup != null && SolaDateUtils.isInRange(setup, start, end);
        final logs = await _periodLogDao.getLogsForCycle(cycleId);
        final recorded = <DateTime>{
          for (final log in logs) log.date,
          if (includesSetup) setup,
          if (period.periodLength == null) period.startDate,
        };
        if (recorded.length != length ||
            recorded
                .any((date) => !SolaDateUtils.isInRange(date, start, end))) {
          throw StateError('Period entries changed');
        }

        await _clearRemovedMarkers(recorded);
        await (_db.delete(_db.periodLogsTable)
              ..where((t) => t.cycleId.equals(cycleId)))
            .go();
        await (_db.delete(_db.cyclesTable)..where((t) => t.id.equals(cycleId)))
            .go();
        await _reconcileCycles();
      });

  /// Apply only the changed dates. If the saved calendar no longer matches
  /// the edits, reject the entire change and let the editor reload.
  Future<void> editPeriodDates({
    required Set<DateTime> added,
    required Set<DateTime> removed,
    required FlowIntensity flow,
  }) async {
    final insert = added.map((day) => day.startOfDay).toSet();
    final delete = removed.map((day) => day.startOfDay).toSet();
    final changed = {...insert, ...delete};
    if (changed.isEmpty) return;
    if (insert.intersection(delete).isNotEmpty ||
        changed.any((day) => day.year < 2000 || day.isAfterToday)) {
      throw ArgumentError('Invalid period dates');
    }
    await _db.transaction(() async {
      final keys = changed.map(SolaDateUtils.toIso8601Date);
      final logs = await (_db.select(_db.periodLogsTable)
            ..where((t) => t.date.isIn(keys)))
          .get();
      final starts = await (_db.select(_db.cyclesTable)
            ..where((t) => t.startDate.isIn(keys) & t.isPredicted.equals(0)))
          .get();
      final setup = DateTime.tryParse(
          await SettingsDao(_db).getSetting(_setupStart) ?? '');
      final recorded = {
        if (setup != null && changed.contains(setup)) setup,
        for (final log in logs) DateTime.parse(log.date),
        for (final cycle in starts) DateTime.parse(cycle.startDate),
      };
      if (!recorded.containsAll(delete) ||
          recorded.intersection(insert).isNotEmpty) {
        throw StateError('Period entries changed');
      }
      if (delete.isNotEmpty) {
        await _clearRemovedMarkers(delete);
        await (_db.delete(_db.periodLogsTable)
              ..where(
                  (t) => t.date.isIn(delete.map(SolaDateUtils.toIso8601Date))))
            .go();
        // Remove a setup-only anchor before reconciliation can adopt it.
        await (_db.delete(_db.cyclesTable)
              ..where((t) =>
                  t.startDate.isIn(delete.map(SolaDateUtils.toIso8601Date)) &
                  t.periodLength.isNull() &
                  t.isPredicted.equals(0)))
            .go();
      }
      final now = DateTime.now().toIso8601String();
      for (final date in insert) {
        await _periodLogDao.insertLog(PeriodLogsTableCompanion.insert(
          date: SolaDateUtils.toIso8601Date(date),
          flowIntensity: flow.name,
          createdAt: now,
          updatedAt: now,
        ));
      }
      await _reconcileCycles();
    });
  }

  Future<void> _clearRemovedMarkers(Set<DateTime> removed) async {
    final settings = SettingsDao(_db);
    final setup =
        DateTime.tryParse(await settings.getSetting(_setupStart) ?? '');
    if (removed.contains(setup)) {
      await (_db.delete(_db.settingsTable)
            ..where((t) => t.key.equals(_setupStart)))
          .go();
    }
    final active =
        DateTime.tryParse(await settings.getSetting(_activeStart) ?? '');
    if (removed.contains(active)) await _clearActive();
  }

  /// Called inside the same transaction as a daily log edit.
  Future<void> processLog(DateTime date, bool isPeriodDay) async {
    final settings = SettingsDao(_db);
    if (await settings.getSetting(_activeStart) ==
        SolaDateUtils.toIso8601Date(date)) {
      if (isPeriodDay) {
        await settings.setSetting(_createdStartLog, '');
      } else {
        await _clearActive();
      }
    }
    await _reconcileCycles();
  }

  Future<void> _reconcileCycles() async {
    final logs = await _periodLogDao.getLogsForDateRange(
      DateTime(2000),
      DateTime(2100, 12, 31),
    );
    final cycles = await _db.select(_db.cyclesTable).get();
    final byStart = {
      for (final cycle in cycles) DateTime.parse(cycle.startDate): cycle,
    };

    // Onboarding records a start without a daily flow or known duration.
    // Keep it in the timeline even after later periods are logged.
    final settings = SettingsDao(_db);
    var setupStart = await settings.getSetting(_setupStart);
    if (setupStart == null) {
      final setup = cycles
          .where(
              (cycle) => cycle.periodLength == null && cycle.isPredicted == 0)
          .firstOrNull;
      if (setup != null) {
        setupStart = setup.startDate;
        await settings.setSetting(_setupStart, setupStart);
      }
    }
    final logged = logs.map((log) => log.date).toSet();
    final dates = {
      ...logged,
      if (setupStart != null) DateTime.parse(setupStart),
    }.toList()
      ..sort();

    final runs = <List<DateTime>>[];
    for (final day in dates) {
      if (runs.isEmpty ||
          SolaDateUtils.calendarDaysBetween(runs.last.last, day) > 1) {
        runs.add([]);
      }
      runs.last.add(day);
    }

    final now = DateTime.now().toIso8601String();
    for (int i = 0; i < runs.length; i++) {
      final run = runs[i];
      final start = run.first;
      final periodLength =
          run.length == 1 && !logged.contains(start) ? null : run.length;
      final next = i + 1 < runs.length ? runs[i + 1].first : null;
      final end = next == null
          ? null
          : SolaDateUtils.toIso8601Date(
              DateTime(next.year, next.month, next.day - 1));
      final length =
          next == null ? null : SolaDateUtils.calendarDaysBetween(start, next);
      final existing = byStart.remove(start);
      int id;
      if (existing == null) {
        id = await _cycleDao.insertCycle(CyclesTableCompanion.insert(
          startDate: SolaDateUtils.toIso8601Date(start),
          endDate: Value(end),
          cycleLength: Value(length),
          periodLength: Value(periodLength),
          createdAt: now,
          updatedAt: now,
        ));
      } else {
        id = existing.id;
        if (existing.periodLength != periodLength ||
            existing.endDate != end ||
            existing.cycleLength != length) {
          await _cycleDao.updateCycle(
            id,
            CyclesTableCompanion(
              endDate: Value(end),
              cycleLength: Value(length),
              periodLength: Value(periodLength),
              updatedAt: Value(now),
            ),
          );
        }
      }

      await (_db.update(_db.periodLogsTable)
            ..where((t) =>
                t.date.isBetweenValues(
                  SolaDateUtils.toIso8601Date(start),
                  SolaDateUtils.toIso8601Date(run.last),
                ) &
                (t.cycleId.isNull() | t.cycleId.equals(id).not())))
          .write(PeriodLogsTableCompanion(
              cycleId: Value(id), updatedAt: Value(now)));
    }

    // A correction can move a start or merge two runs. Only delete obsolete
    // cycle rows once every remaining log has been reassigned (foreign keys).
    for (final cycle in byStart.values) {
      if (cycle.isPredicted == 0) {
        await (_db.delete(_db.cyclesTable)..where((t) => t.id.equals(cycle.id)))
            .go();
      }
    }
  }
}
