import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/models/cycle_model.dart';
import 'day_chart.dart';
import 'insight_card.dart';

/// The DAO supplies newest first. Take the latest six before reversing for
/// display. Missing period lengths must not become zeroes or preset defaults.
class CycleLengthChart extends StatelessWidget {
  const CycleLengthChart(
      {super.key, required this.completedCycles, this.periods = false});

  final List<CycleModel> completedCycles;
  final bool periods;

  @override
  Widget build(BuildContext context) {
    final recent = completedCycles.take(6).toList().reversed;
    final title = periods ? 'Period trend' : 'Cycle trend';
    final color = periods ? AppColors.menstrual : chartPlum(context);
    final groups = <DayGroup>[
      for (final cycle in recent)
        (
          label: SolaDateUtils.formatShort(cycle.startDate),
          color: color,
          current: periods ? cycle.periodLength : cycle.cycleLength,
          previous: null
        ),
    ];
    final lengths = groups.map((g) => g.current).whereType<int>().toList();
    if (lengths.isEmpty) {
      return InsightCard(title,
          subtitle: periods
              ? 'Logged period lengths will appear here after each cycle ends.'
              : 'Log your next period to see how your cycles compare.');
    }
    final mean = lengths.reduce((a, b) => a + b) / lengths.length;
    final shortest = lengths.reduce(math.min);
    final longest = lengths.reduce(math.max);
    final count = groups.length;
    final range =
        shortest == longest ? days(shortest) : '$shortest–$longest days';
    final subtitle =
        count == 1 ? '1 completed cycle' : 'Last $count completed cycles';
    return InsightCard(
      title,
      subtitle: '$subtitle  ·  Days by start date',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (lengths.length > 1) ...[
          Wrap(spacing: 22, runSpacing: 8, children: [
            Text('Average  ${days(mean.round())}',
                style: Theme.of(context).textTheme.titleSmall),
            Text('Range  $range',
                style: Theme.of(context).textTheme.titleSmall),
          ]),
          const SizedBox(height: 16),
        ],
        DayChart(groups: groups),
        if (lengths.length < groups.length) ...[
          const SizedBox(height: 8),
          const Text('A dash means the length wasn’t recorded.'),
        ],
      ]),
    );
  }
}
