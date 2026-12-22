import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';

import '../../../core/extensions/date_extensions.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/models/cycle_prediction_model.dart';
import '../../../navigation/route_names.dart';
import '../../../providers/calendar_providers.dart';
import '../../../providers/cycle_providers.dart';
import '../../../providers/period_action_providers.dart';
import 'day_cell.dart';
import 'day_detail_sheet.dart';
import 'period_dates_editor.dart';

/// Today's summary stays anchored to the current cycle while browsing months.
class PhaseBadge extends ConsumerWidget {
  const PhaseBadge({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = DateTime.now().startOfDay;
    final cycle = ref.watch(currentCycleProvider);
    final active = ref.watch(activePeriodStartProvider);
    final prediction = ref.watch(predictionProvider);
    final start = cycle.value?.startDate ?? active.value;
    final cycleDay = start == null
        ? null
        : SolaDateUtils.calendarDaysBetween(start, today) + 1;
    final status = switch ((active.value, prediction.value)) {
      (final period?, _) =>
        'Period day ${SolaDateUtils.calendarDaysBetween(period, today) + 1}',
      (_, final estimate?) => _estimateStatus(today, estimate),
      _ => 'Your cycle',
    };
    final subtitle = switch (cycleDay) {
      final day? when day > 0 && active.value != null =>
        'Cycle day $day  ·  Started ${active.value!.shortFormatted}',
      final day? when day > 0 => 'Cycle day $day',
      _ when cycle.hasError || prediction.hasError =>
        'Couldn’t load your cycle',
      _ when cycle.isLoading || prediction.isLoading => 'Loading your cycle…',
      _ => 'Log your period to see estimates',
    };
    return DefaultTextStyle.merge(
      textAlign: TextAlign.center,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 15,
        height: 1.35,
        fontWeight: FontWeight.w500,
        shadows: [
          Shadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, 1))
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(DateFormat.MMMEd().format(today),
                    textAlign: TextAlign.left,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600)),
                Wrap(children: [
                  for (final action in [
                    (
                      'Edit dates',
                      Icons.edit_calendar_outlined,
                      () => showPeriodDatesEditor(
                          context, ref.read(focusedMonthProvider))
                    ),
                    (
                      'Charts',
                      Icons.bar_chart_rounded,
                      () => context.go(RouteNames.insights)
                    ),
                  ]) ...[
                    const SizedBox(width: 6),
                    TextButton.icon(
                      onPressed: action.$3,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: Colors.white.withAlpha(34),
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        shape: const StadiumBorder(),
                      ),
                      icon: Icon(action.$2, size: 19),
                      label: Text(action.$1),
                    ),
                  ]
                ]),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _WeekStrip(today: today),
          const SizedBox(height: 14),
          Semantics(
            header: true,
            child: Text(
              status,
              style: TextStyle(
                fontSize: status.length > 16 ? 30 : 38,
                height: 1.2,
                fontWeight: FontWeight.w700,
                letterSpacing: -1.3,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(subtitle),
        ],
      ),
    );
  }

  String _estimateStatus(DateTime today, CyclePredictionModel estimate) {
    final untilFertile =
        SolaDateUtils.calendarDaysBetween(today, estimate.fertileWindowStart);
    if (untilFertile > 0) {
      return untilFertile == 1
          ? 'Likely fertile tomorrow'
          : 'Likely fertile in $untilFertile days';
    }
    if (SolaDateUtils.isInRange(
        today, estimate.fertileWindowStart, estimate.fertileWindowEnd)) {
      return 'Likely fertile today';
    }
    final until =
        SolaDateUtils.calendarDaysBetween(today, estimate.predictedStart);
    return switch (until) {
      0 => 'Period expected today',
      1 => 'Period due tomorrow',
      > 1 => 'Period in about $until days',
      _ => 'Period expected ${estimate.predictedStart.shortFormatted}',
    };
  }
}

/// Always centered on today, independent of the month being explored below.
class _WeekStrip extends ConsumerWidget {
  const _WeekStrip({required this.today});
  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dates = List.generate(
        7, (i) => DateTime(today.year, today.month, today.day + i - 3));
    final entries = [
      for (final date in dates) ref.watch(dayDataProvider(date))
    ];
    final marks = entries.map(DayMark.forDay).toList();
    Widget item(int i) {
      final date = dates[i];
      final isToday = i == 3;
      final symptoms = entries[i]?.symptomEntries.isNotEmpty ?? false;
      return Expanded(
        child: Semantics(
          button: true,
          label: [
            if (isToday) 'Today',
            DateFormat.yMMMMEEEEd().format(date),
            if (marks[i] case final mark?) mark.label,
            if (symptoms) 'Symptoms logged',
          ].join(', '),
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: () => DayDetailSheet.show(context, date),
            child: ExcludeSemantics(
              child: Column(
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      isToday ? 'TODAY' : DateFormat('EEEEE').format(date),
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight:
                              isToday ? FontWeight.w800 : FontWeight.w600),
                    ),
                  ),
                  SizedBox(
                    height: 46,
                    child: DayCell(
                      day: date,
                      mark: marks[i],
                      isToday: isToday,
                      onOcean: true,
                      hasSymptoms: symptoms,
                      joinLeft: i > 0 && marks[i - 1] == DayMark.fertile,
                      joinRight: i < 6 && marks[i + 1] == DayMark.fertile,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Row(children: List.generate(7, item));
  }
}
