import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/period_log_model.dart';
import 'calendar_providers.dart';
import 'cycle_providers.dart';
import 'database_provider.dart';

/// Explicitly started bleeding, independent of the current menstrual cycle.
final activePeriodStartProvider = StreamProvider<DateTime?>((ref) {
  final database = ref.watch(databaseProvider);
  if (database.hasError) return Stream.error(database.error!);
  if (!database.hasValue) return const Stream.empty();
  return ref.watch(cycleDetectionServiceProvider).watchActivePeriodStart();
});

/// The Log tab stays mounted while the calendar can change its period entry.
final selectedPeriodLogProvider = FutureProvider<PeriodLogModel?>((ref) async {
  final date = ref.watch(selectedDateProvider);
  final logs =
      await ref.watch(periodLogDaoProvider).getLogsForDateRange(date, date);
  return logs.firstOrNull;
});

void refreshAfterLog(WidgetRef ref) {
  ref.invalidate(selectedPeriodLogProvider);
  ref.invalidate(completedCyclesProvider);
  ref.invalidate(monthDataCacheProvider);
  unawaited(ref.read(cyclePredictionServiceProvider).recalculate());
}
