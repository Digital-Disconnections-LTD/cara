import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../core/utils/date_utils.dart';
import '../data/models/cycle_model.dart';
import '../data/models/cycle_prediction_model.dart';
import '../data/models/day_data_model.dart';
import '../data/models/period_log_model.dart';
import '../data/models/symptom_entry_model.dart';
import '../services/cycle/phase_calculator.dart';
import '../core/enums/cycle_phase.dart';
import 'cycle_providers.dart';
import 'database_provider.dart';

final selectedDateProvider = StateProvider<DateTime>((ref) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
});

final focusedMonthProvider = StateProvider<DateTime>((ref) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
});

/// Keep only the visible months in memory. Cache logged data independently
/// so an estimate arriving after a month query cannot leave a stale calendar.
final monthDataCacheProvider = FutureProvider.autoDispose
    .family<Map<DateTime, DayDataModel>, DateTime>((ref, month) async {
  final data = await ref.watch(cycleDaoProvider).getMonthData(month);
  final logs = <DateTime, PeriodLogModel>{
    for (final log in data.periodLogs) log.date: log,
  };
  final symptoms = <DateTime, List<SymptomEntryModel>>{};
  for (final entry in data.symptomEntries) {
    symptoms.putIfAbsent(entry.date, () => []).add(entry);
  }
  final lastDay = DateTime(month.year, month.month + 1, 0).day;
  final starts = data.periodStarts.toSet();
  final days = <DateTime, DayDataModel>{};
  for (var day = 1; day <= lastDay; day++) {
    final date = DateTime(month.year, month.month, day);
    days[date] = DayDataModel(
      date: date,
      periodLog: logs[date],
      isPeriodStart: starts.contains(date),
      symptomEntries: symptoms[date] ?? const [],
    );
  }
  return days;
});

final dayDataProvider =
    Provider.autoDispose.family<DayDataModel?, DateTime>((ref, date) {
  final month = DateTime(date.year, date.month);
  final day = ref
      .watch(monthDataCacheProvider(month))
      .value?[DateTime(date.year, date.month, date.day)];
  if (day == null) return null;
  return calendarDay(
    day,
    ref.watch(currentCycleProvider).value,
    ref.watch(predictionProvider).value,
  );
});

DayDataModel calendarDay(
  DayDataModel day,
  CycleModel? current,
  CyclePredictionModel? prediction,
) {
  final date = day.date;
  final recorded = day.periodLog != null || day.isPeriodStart;
  final predicted = !recorded &&
      prediction != null &&
      SolaDateUtils.isInRange(
          date, prediction.predictedStart, prediction.predictedEnd);
  final fertile = !recorded &&
      !predicted &&
      prediction != null &&
      SolaDateUtils.isInRange(
          date, prediction.fertileWindowStart, prediction.fertileWindowEnd);
  CyclePhase? phase;
  int? cycleDay;
  if (recorded || predicted) phase = CyclePhase.menstrual;
  if (current != null &&
      !date.isBefore(current.startDate) &&
      (prediction == null || date.isBefore(prediction.predictedStart))) {
    cycleDay = SolaDateUtils.calendarDaysBetween(current.startDate, date) + 1;
    if (prediction != null) {
      final length = SolaDateUtils.calendarDaysBetween(
          current.startDate, prediction.predictedStart);
      final duration = current.periodLength ??
          SolaDateUtils.calendarDaysBetween(
                  prediction.predictedStart, prediction.predictedEnd) +
              1;
      if (length >= 20 && duration >= 1 && duration < length) {
        phase ??=
            PhaseCalculator.calculatePhaseForDay(cycleDay, duration, length);
      }
    }
  }
  return day.copyWith(
    phase: phase,
    isPredicted: predicted,
    isFertile: fertile,
    cycleDay: cycleDay,
  );
}
