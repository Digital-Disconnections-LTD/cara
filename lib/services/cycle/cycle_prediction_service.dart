import 'dart:async';

import '../../core/utils/cycle_utils.dart';
import '../../core/utils/date_utils.dart';
import '../../data/models/cycle_model.dart';
import '../../data/models/cycle_prediction_model.dart';
import '../../data/models/cycle_stats_model.dart';
import 'phase_calculator.dart';

/// Pure prediction engine for menstrual cycle forecasting.
///
/// All public methods are side-effect-free: they accept data as parameters and
/// return results - no database access, no state mutation.
///
/// The single stateful concern is [recalculate], which is deliberately
/// debounced by 5 seconds (Karla Note 6) so that rapid successive calls (e.g.
/// the user logging multiple period days in a row) collapse into one
/// notification-reschedule operation.
class CyclePredictionService {
  /// The callback invoked after the debounce settles.
  ///
  /// Callers (providers / notification service) supply this to act on a fresh
  /// prediction without CyclePredictionService needing a database reference.
  final Future<void> Function()? _onRecalculate;

  Timer? _debounceTimer;

  CyclePredictionService({Future<void> Function()? onRecalculate})
      : _onRecalculate = onRecalculate;

  // ---------------------------------------------------------------------------
  // Public pure API
  // ---------------------------------------------------------------------------

  /// The day after the last completed cycle is the start of the *current*
  /// cycle. Its fertile window precedes the next estimated period.
  CyclePredictionModel? predictNextCycle(
    List<CycleModel> completedCycles, {
    DateTime? currentStart,
    int? defaultCycleLength,
    int? defaultPeriodLength,
  }) {
    final completed = _onlyCompleted(completedCycles)
      ..sort((a, b) => a.startDate.compareTo(b.startDate));
    final lengths = completed.map((c) => c.cycleLength!.toDouble()).toList();
    final weightedLength = CycleUtils.predictNextLength(lengths);
    final length = weightedLength?.round() ?? defaultCycleLength;
    final lastEnd = completed.lastOrNull?.endDate;
    final start =
        currentStart ?? (lastEnd == null ? null : _plusDays(lastEnd, 1));
    if (start == null || length == null) return null;
    final duration = weightedLength == null
        ? defaultPeriodLength
        : _averagePeriodLength(completed).round();
    // The phase calculator needs at least five days before ovulation.
    if (length < 20 || duration == null || duration < 1 || duration >= length) {
      return null;
    }

    final window = PhaseCalculator.getFertileWindow(
      PhaseCalculator.getOvulationDay(length),
    );
    return CyclePredictionModel(
      predictedStart: _plusDays(start, length),
      predictedEnd: _plusDays(start, length + duration - 1),
      fertileWindowStart: _plusDays(start, window.$1 - 1),
      fertileWindowEnd: _plusDays(start, window.$2 - 1),
      confidence: weightedLength == null ? 0 : _calculateConfidence(lengths),
      isIrregular: CycleUtils.isIrregular(lengths),
    );
  }

  static DateTime _plusDays(DateTime day, int offset) =>
      DateTime(day.year, day.month, day.day + offset);

  /// Roll the same forecast forward one cycle at a time.
  List<CyclePredictionModel> predictMultipleCycles(
    List<CycleModel> completedCycles,
    int count,
  ) {
    assert(count >= 1);
    final history = _onlyCompleted(completedCycles).toList()
      ..sort((a, b) => a.startDate.compareTo(b.startDate));
    final results = <CyclePredictionModel>[];
    for (var i = 0; i < count; i++) {
      final prediction = predictNextCycle(history);
      if (prediction == null) break;
      results.add(prediction);
      final start = _plusDays(history.last.endDate!, 1);
      final end = _plusDays(prediction.predictedStart, -1);
      history.add(history.last.copyWith(
        startDate: start,
        endDate: end,
        cycleLength:
            SolaDateUtils.calendarDaysBetween(start, prediction.predictedStart),
        periodLength: SolaDateUtils.calendarDaysBetween(
              prediction.predictedStart,
              prediction.predictedEnd,
            ) +
            1,
        isPredicted: true,
      ));
    }
    return results;
  }

  /// Returns true when the standard deviation of completed cycle lengths
  /// exceeds 5 days, indicating irregular cycles.
  ///
  /// Delegates entirely to [CycleUtils.isIrregular].
  bool isIrregular(List<CycleModel> completedCycles) {
    final lengths = _completedLengths(completedCycles);
    return CycleUtils.isIrregular(lengths);
  }

  /// Computes aggregate statistics over [completedCycles].
  ///
  /// Returns a [CycleStatsModel] or null when no completed cycles exist.
  CycleStatsModel? getStats(List<CycleModel> completedCycles) {
    final cycles = _onlyCompleted(completedCycles);
    if (cycles.isEmpty) return null;

    final lengths =
        cycles.map((c) => c.cycleLength!.toDouble()).toList(growable: false);

    final periodLengths = cycles
        .where((c) => c.periodLength != null)
        .map((c) => c.periodLength!.toDouble())
        .toList(growable: false);

    // Plain mean for summary stats (weighted average is reserved for prediction).
    final avgCycleLength = lengths.reduce((a, b) => a + b) / lengths.length;

    final avgPeriodLength = periodLengths.isNotEmpty
        ? periodLengths.reduce((a, b) => a + b) / periodLengths.length
        : 5.0; // sensible default when no period lengths recorded

    final minCycleLength =
        lengths.map((l) => l.round()).reduce((a, b) => a < b ? a : b);
    final maxCycleLength =
        lengths.map((l) => l.round()).reduce((a, b) => a > b ? a : b);

    return CycleStatsModel(
      avgCycleLength: avgCycleLength,
      avgPeriodLength: avgPeriodLength,
      minCycleLength: minCycleLength,
      maxCycleLength: maxCycleLength,
      totalCycles: cycles.length,
      isIrregular: CycleUtils.isIrregular(lengths),
    );
  }

  // ---------------------------------------------------------------------------
  // Debounced recalculate (Karla Note 6)
  // ---------------------------------------------------------------------------

  /// Triggers a prediction recalculation after a 5-second debounce.
  ///
  /// Multiple rapid calls (e.g. user logging several period days in quick
  /// succession) collapse into a single recalculation that fires 5 seconds
  /// after the last call. This prevents unnecessary notification rescheduling.
  ///
  /// The actual work is performed by the [onRecalculate] callback supplied at
  /// construction time.
  Future<void> recalculate() async {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(seconds: 5), () async {
      if (_onRecalculate != null) {
        await _onRecalculate();
      }
    });
  }

  /// Cancels any pending debounce timer.
  ///
  /// Call this when the service is no longer needed (e.g. in a provider
  /// dispose callback) to avoid a dangling timer.
  void dispose() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
  }

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  /// Returns only the entries from [cycles] that have a non-null [cycleLength]
  /// and [endDate] - i.e. truly completed cycles, not the currently-ongoing one.
  List<CycleModel> _onlyCompleted(List<CycleModel> cycles) => cycles
      .where((c) => c.cycleLength != null && c.endDate != null)
      .toList(growable: false);

  /// Extracts cycle lengths as doubles from completed cycles, oldest-first.
  List<double> _completedLengths(List<CycleModel> cycles) =>
      _onlyCompleted(cycles)
          .map((c) => c.cycleLength!.toDouble())
          .toList(growable: false);

  /// Average period length across completed cycles that have a [periodLength].
  /// Falls back to 5.0 days when none have been recorded.
  double _averagePeriodLength(List<CycleModel> cycles) {
    final periodLengths = _onlyCompleted(cycles)
        .where((c) => c.periodLength != null)
        .map((c) => c.periodLength!.toDouble())
        .toList(growable: false);
    if (periodLengths.isEmpty) return 5.0;
    return periodLengths.reduce((a, b) => a + b) / periodLengths.length;
  }

  /// Confidence score in [0.0, 1.0].
  ///
  /// Formula:
  /// - Count contribution: 3 cycles -> 0.0, 12+ cycles -> 0.5 (linear scale).
  /// - Regularity contribution: std-dev 0 -> +0.5, std-dev 10+ -> +0.0.
  /// - Result clamped to [0.0, 1.0].
  double _calculateConfidence(List<double> lengths) {
    if (lengths.length < 3) return 0.0;

    // Count contribution: 3 cycles -> 0.0, 12+ cycles -> 0.5.
    final countContribution = ((lengths.length - 3) / 9.0).clamp(0.0, 0.5);

    // Regularity contribution: stdDev 0 -> 0.5, stdDev 10+ -> 0.0.
    final sd = CycleUtils.stdDev(lengths);
    final regularityContribution = (1.0 - (sd / 10.0)).clamp(0.0, 1.0) * 0.5;

    return (countContribution + regularityContribution).clamp(0.0, 1.0);
  }
}
