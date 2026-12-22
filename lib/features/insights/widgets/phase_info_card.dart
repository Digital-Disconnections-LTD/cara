import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/phase_tips.dart';
import '../../../core/enums/cycle_phase.dart';
import '../../../services/cycle/phase_calculator.dart';
import '../cycle_breakdown.dart';
import 'insight_card.dart';

class PhaseInfoCard extends StatelessWidget {
  const PhaseInfoCard(
      {super.key,
      required this.cycle,
      required this.day,
      required this.fromSettings,
      required this.periodLogged});

  final CycleBreakdown cycle;
  final int day;
  final bool fromSettings;
  final bool periodLogged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final phase = cycle.phaseAt(day);
    final source = fromSettings ? 'settings' : 'history';
    final span = dateSpan(cycle.start, cycle.date(cycle.length));
    return InsightCard(
      'Current cycle',
      trailing: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          color: chartPlum(context).withAlpha(26),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 10),
          child: Text('Day $day',
              style: theme.textTheme.titleSmall!
                  .copyWith(color: chartPlum(context))),
        ),
      ),
      subtitle: '$span  ·  ${days(cycle.length)} estimated',
      child: Column(children: [
        LayoutBuilder(builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
          final count = constraints.maxWidth >= 288 * scale
              ? 4
              : constraints.maxWidth >= 132 * scale
                  ? 2
                  : 1;
          final width = constraints.maxWidth / count;
          return Wrap(runSpacing: 16, children: [
            for (final item in CyclePhase.values)
              SizedBox(
                  width: width,
                  child: _PhaseRing(
                    phase: item,
                    cycle: cycle,
                    active: phase == item,
                    size: math.min(width - 10, 70 * scale),
                  )),
          ]);
        }),
        const SizedBox(height: 14),
        Text(
          day > cycle.length
              ? 'Your cycle has passed the estimate. Log your next period to update it.'
              : '${periodLogged ? "Period logged. Other dates" : "Dates"} estimated from your $source.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall!
              .copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ]),
    );
  }
}

class _PhaseRing extends StatelessWidget {
  const _PhaseRing(
      {required this.phase,
      required this.cycle,
      required this.active,
      required this.size});
  final CyclePhase phase;
  final CycleBreakdown cycle;
  final bool active;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = PhaseCalculator.getPhaseColor(phase);
    final span = cycle.range(phase);
    final duration = cycle.duration(phase);
    final dates = span == null
        ? 'Unknown'
        : dateSpan(cycle.date(span.$1), cycle.date(span.$2));
    final label = phaseName(phase);
    return Semantics(
      excludeSemantics: true,
      label:
          '${active ? "Today, " : ""}$label, ${duration == null ? "unavailable" : "${days(duration)}, $dates"}',
      child: Column(children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: active ? color.withAlpha(28) : null,
            shape: BoxShape.circle,
          ),
          child: Stack(alignment: Alignment.center, children: [
            Positioned.fill(
                child: Padding(
              padding: const EdgeInsets.all(3),
              child: CircularProgressIndicator(
                value: ((duration ?? 0) / cycle.length).clamp(0, 1),
                strokeWidth: 5,
                strokeCap: StrokeCap.round,
                backgroundColor: color.withAlpha(44),
                color: color,
              ),
            )),
            Padding(
              padding: const EdgeInsets.all(8),
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(children: [
                    Text(duration?.toString() ?? '–',
                        style: theme.textTheme.headlineMedium!
                            .copyWith(height: 1)),
                    if (duration != null)
                      Text(duration == 1 ? 'day' : 'days',
                          style: theme.textTheme.bodySmall!.copyWith(
                              color: theme.colorScheme.onSurfaceVariant)),
                  ])),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Text(label, style: theme.textTheme.titleSmall!.copyWith(fontSize: 13)),
        Text(dates,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall!
                .copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ]),
    );
  }
}

class PhaseTip extends StatelessWidget {
  const PhaseTip({super.key, required this.phase, required this.day});
  final CyclePhase phase;
  final int day;

  @override
  Widget build(BuildContext context) {
    final tips = kPhaseTips[phase]!;
    return InsightCard(
      'Today’s estimated phase',
      subtitle: phase.description,
      child: Text(tips[day % tips.length]),
    );
  }
}
