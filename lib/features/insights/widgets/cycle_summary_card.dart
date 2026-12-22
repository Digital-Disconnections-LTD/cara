import 'package:flutter/material.dart';

import '../../../core/enums/cycle_phase.dart';
import '../../../services/cycle/phase_calculator.dart';
import '../cycle_breakdown.dart';
import 'day_chart.dart';
import 'insight_card.dart';

class CycleSummaryCard extends StatelessWidget {
  const CycleSummaryCard(
      {super.key, required this.current, required this.previous});
  final CycleBreakdown current;
  final CycleBreakdown previous;

  @override
  Widget build(BuildContext context) {
    final plum = chartPlum(context);
    final theme = Theme.of(context);
    Widget legend(Color color, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                    color: color, borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 4),
            Flexible(child: Text(label, style: theme.textTheme.bodyMedium)),
          ],
        );
    return InsightCard(
      'Current vs last cycle',
      subtitle: 'Cycle and phase lengths in days',
      child: Column(children: [
        DayChart(paired: true, groups: [
          (
            label: 'Cycle',
            color: plum,
            current: current.length,
            previous: previous.length
          ),
          for (final phase in CyclePhase.values)
            (
              label: phaseName(phase),
              color: PhaseCalculator.getPhaseColor(phase),
              current: current.duration(phase),
              previous: previous.duration(phase)
            ),
        ]),
        const SizedBox(height: 14),
        Wrap(
            spacing: 18,
            runSpacing: 4,
            alignment: WrapAlignment.center,
            children: [
              legend(plum.withAlpha(95), 'Last cycle'),
              legend(plum, 'Current estimate'),
            ]),
        if (CyclePhase.values.any((phase) =>
            current.duration(phase) == null ||
            previous.duration(phase) == null)) ...[
          const SizedBox(height: 10),
          const Text('A dash means there isn’t enough data to compare.'),
        ],
      ]),
    );
  }
}
