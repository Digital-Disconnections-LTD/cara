import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sola/core/utils/date_utils.dart';
import 'package:sola/data/database/app_database.dart';
import 'package:sola/data/models/cycle_model.dart';
import 'package:sola/data/models/day_data_model.dart';
import 'package:sola/providers/calendar_providers.dart';
import 'package:sola/providers/cycle_providers.dart';
import 'package:sola/providers/database_provider.dart';
import 'package:sola/providers/settings_providers.dart';
import 'package:sola/services/cycle/cycle_prediction_service.dart';

void main() {
  final service = CyclePredictionService();
  final start = DateTime(2026, 3, 1);
  CycleModel cycle(DateTime date, int length) => CycleModel(
        id: date.month,
        startDate: date,
        endDate: DateTime(date.year, date.month, date.day + length - 1),
        cycleLength: length,
        periodLength: 4,
        createdAt: date,
        updatedAt: date,
      );

  test('newest history has most weight and estimates follow the current start',
      () {
    final history = [
      cycle(DateTime(2026, 1, 28), 32),
      cycle(DateTime(2025, 12, 31), 28),
      cycle(DateTime(2025, 12, 7), 24)
    ];
    final prediction = service.predictNextCycle(history)!;
    expect(prediction.predictedStart, DateTime(2026, 3, 30));
    expect(prediction.predictedEnd, DateTime(2026, 4, 2));
    expect(prediction.fertileWindowStart, DateTime(2026, 3, 10));
    expect(prediction.fertileWindowEnd, DateTime(2026, 3, 16));
    expect(service.predictNextCycle(history.reversed.toList()), prediction);
    final forecasts = service.predictMultipleCycles(history, 2);
    expect(forecasts.first, prediction);
    expect(forecasts.last.fertileWindowStart.isAfter(prediction.predictedEnd),
        isTrue);
    expect(history, hasLength(3));
  });

  test('before sufficient history require a start and use configured lengths',
      () {
    expect(service.predictNextCycle([]), isNull);
    expect(
        service.predictNextCycle([],
            currentStart: start,
            defaultCycleLength: 12,
            defaultPeriodLength: 5),
        isNull);
    final prediction = service.predictNextCycle([],
        currentStart: start, defaultCycleLength: 28, defaultPeriodLength: 5)!;
    expect(prediction.predictedStart, DateTime(2026, 3, 29));
    expect(prediction.predictedEnd, DateTime(2026, 4, 2));
    final today = cycle(start, 28).copyWith(endDate: null, cycleLength: null);
    DayDataModel on(int d, {bool logged = false}) => calendarDay(
        DayDataModel(date: DateTime(2026, 3, d), isPeriodStart: logged),
        today,
        prediction);
    expect(on(8).isFertile, isFalse);
    expect(on(9).isFertile, isTrue);
    expect(on(15).isFertile, isTrue);
    expect(on(16).isFertile, isFalse);
    expect(on(16).cycleDay, 16);
    expect(on(29).isPredicted, isTrue);
    expect(on(33).isPredicted, isTrue);
    expect(on(34).isPredicted, isFalse);
    expect(on(29, logged: true).isPredicted, isFalse);
    expect(on(9, logged: true).isFertile, isFalse);
    expect(
        SolaDateUtils.dateRange(start, DateTime(2026, 3, 31)), hasLength(31));
  });

  test('setup and period length edits refresh a previously loaded month',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithBuild((ref, notifier) => db),
    ]);
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    await container.read(databaseProvider.future);
    final dao = container.read(cycleDaoProvider);
    await dao.insertCycle(CyclesTableCompanion.insert(
        startDate: '2026-03-01',
        createdAt: start.toIso8601String(),
        updatedAt: start.toIso8601String()));
    final sub = container.listen(monthDataCacheProvider(start), (_, __) {});
    addTearDown(sub.close);
    final data = await container.read(monthDataCacheProvider(start).future);
    expect(data[start]!.isPeriodStart, isTrue);
    expect(data[start]!.periodLog, isNull);
    final predictions = container.listen(predictionProvider, (_, __) {});
    addTearDown(predictions.close);
    final forecast = await container.read(predictionProvider.future);
    expect(forecast!.predictedEnd, DateTime(2026, 4, 2));
    expect(container.read(dayDataProvider(DateTime(2026, 3, 10)))!.isFertile,
        isTrue);
    final update = container.read(settingsDaoProvider);
    final refreshed = expectLater(
        update
            .watchSetting(kSettingDefaultPeriodLength)
            .firstWhere((s) => s == '3'),
        completion('3'));
    await update.setSetting(kSettingDefaultPeriodLength, '3');
    await refreshed;
    await container.pump();
    expect((await container.read(predictionProvider.future))!.predictedEnd,
        DateTime(2026, 3, 31));
  });
}
