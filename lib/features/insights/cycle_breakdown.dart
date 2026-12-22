import '../../core/enums/cycle_phase.dart';
import '../../core/utils/date_utils.dart';
import '../../data/models/cycle_model.dart';
import '../../data/models/cycle_prediction_model.dart';
import '../../services/cycle/phase_calculator.dart';

/// Phase lengths are estimates even for completed cycles. Never substitute
/// an average for an unrecorded historical period.
class CycleBreakdown {
  CycleBreakdown(this.start, this.length, this.period);

  final DateTime start;
  final int length;
  final int? period;

  static CycleBreakdown? forecast(
      CycleModel current, CyclePredictionModel? estimate,
      {required bool inProgress, required int cycleDay}) {
    if (estimate == null) return null;
    final length = SolaDateUtils.calendarDaysBetween(
        current.startDate, estimate.predictedStart);
    final expected = SolaDateUtils.calendarDaysBetween(
            estimate.predictedStart, estimate.predictedEnd) +
        1;
    if (length <= 0 || expected <= 0) return null;
    // A period still being tracked has no known end. Don't place its end
    // in the past or mark a later phase as current.
    if (inProgress && cycleDay > expected) return null;
    return CycleBreakdown(current.startDate, length,
        inProgress ? expected : current.periodLength ?? expected);
  }

  DateTime date(int day) =>
      DateTime(start.year, start.month, start.day + day - 1);

  (int, int)? range(CyclePhase phase) {
    final p = period;
    if (p == null || p < 1) return null;
    if (phase == CyclePhase.menstrual) return (1, p);
    if (length < 20 || p >= length) return null;
    final (first, last) = PhaseCalculator.getPhaseDayRange(phase, p, length);
    // Short cycles can result in overlapping or reversed phase ranges.
    if (first <= p || last < first || last > length) return null;
    return (first, last);
  }

  int? duration(CyclePhase phase) {
    final span = range(phase);
    return span == null ? null : span.$2 - span.$1 + 1;
  }

  CyclePhase? phaseAt(int day) {
    for (final phase in CyclePhase.values) {
      final span = range(phase);
      if (span != null && day >= span.$1 && day <= span.$2) return phase;
    }
    return null;
  }
}

String phaseName(CyclePhase phase) =>
    phase == CyclePhase.menstrual ? 'Period' : phase.displayName;
