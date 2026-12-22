import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/cycle_model.dart';
import '../data/models/cycle_prediction_model.dart';
import '../data/models/cycle_stats_model.dart';
import '../services/cycle/cycle_detection_service.dart';
import '../services/cycle/cycle_prediction_service.dart';
import 'database_provider.dart';
import 'settings_providers.dart';

// ---------------------------------------------------------------------------
// Services
// ---------------------------------------------------------------------------

/// Provides the singleton [CyclePredictionService].
///
/// The service is pure (no database access). Its [onRecalculate] callback is
/// left null here because rescheduling notifications in response to data
/// changes is coordinated at a higher level (notification_providers.dart).
/// Screens that modify cycle data should call [CyclePredictionService.recalculate]
/// after writes to trigger the 5-second debounced reschedule (Karla Note 6).
final cyclePredictionServiceProvider = Provider<CyclePredictionService>((ref) {
  final service = CyclePredictionService();
  ref.onDispose(service.dispose);
  return service;
});

/// Provides the singleton [CycleDetectionService].
///
/// Used by [LogScreen] (and any other screen that saves period logs) to
/// automatically reconcile cycle boundaries whenever a period log is
/// inserted or deleted. Call [CycleDetectionService.processLog] inside
/// the same database transaction that writes the period log.
final cycleDetectionServiceProvider = Provider<CycleDetectionService>((ref) {
  final db = ref.watch(databaseProvider).requireValue;
  final cycleDao = ref.watch(cycleDaoProvider);
  final periodLogDao = ref.watch(periodLogDaoProvider);
  return CycleDetectionService(
    cycleDao: cycleDao,
    periodLogDao: periodLogDao,
    db: db,
  );
});

// ---------------------------------------------------------------------------
// Reactive data
// ---------------------------------------------------------------------------

/// Watches the currently active cycle and emits on every change.
///
/// Uses [CycleDao.watchCurrentCycle] which applies `.distinct()` to suppress
/// duplicate emissions (Karla Note 7). Emits null when there is no open cycle.
final currentCycleProvider = StreamProvider<CycleModel?>((ref) {
  final cycleDao = ref.watch(cycleDaoProvider);
  return cycleDao.watchCurrentCycle();
});

/// Fetches the most recent completed cycles (up to 6 by default).
///
/// Used as the data source for [predictionProvider] and [cycleStatsProvider].
/// Re-fetched whenever the provider is invalidated (e.g. after a cycle is
/// closed or a new one is started).
final completedCyclesProvider = FutureProvider<List<CycleModel>>((ref) async {
  final cycleDao = ref.watch(cycleDaoProvider);
  return cycleDao.getCompletedCycles();
});

/// Until three full cycles are available, mark forecasts based on the
/// user's settings separately from those derived from their history.
final isEstimateFromSettingsProvider = Provider<bool>((ref) {
  final cycles = ref.watch(completedCyclesProvider).value;
  return cycles == null ||
      cycles.where((c) => c.cycleLength != null && c.endDate != null).length <
          3;
});

final predictionProvider = FutureProvider<CyclePredictionModel?>((ref) async {
  final service = ref.watch(cyclePredictionServiceProvider);
  final (current, history, settings) = await (
    ref.watch(currentCycleProvider.future),
    ref.watch(completedCyclesProvider.future),
    ref.watch(settingsProvider.future),
  ).wait;
  if (current == null || current.isPredicted) return null;
  return service.predictNextCycle(
    history,
    currentStart: current.startDate,
    defaultCycleLength:
        int.tryParse(settings[kSettingDefaultCycleLength] ?? ''),
    defaultPeriodLength:
        int.tryParse(settings[kSettingDefaultPeriodLength] ?? ''),
  );
});

/// Computes aggregate [CycleStatsModel] from the most recent completed cycles.
///
/// Returns null when no completed cycles exist.
final cycleStatsProvider = FutureProvider<CycleStatsModel?>((ref) async {
  final cycles = await ref.watch(completedCyclesProvider.future);
  final service = ref.read(cyclePredictionServiceProvider);
  return service.getStats(cycles);
});
