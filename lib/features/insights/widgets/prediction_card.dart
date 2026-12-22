import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/models/cycle_prediction_model.dart';
import 'insight_card.dart';

class PredictionCard extends StatelessWidget {
  const PredictionCard(
      {super.key,
      required this.prediction,
      required this.fromSettings,
      required this.today,
      this.fertile = false});

  final CyclePredictionModel prediction;
  final bool fromSettings;
  final DateTime today;
  final bool fertile;

  @override
  Widget build(BuildContext context) {
    final start =
        fertile ? prediction.fertileWindowStart : prediction.predictedStart;
    final end = fertile ? prediction.fertileWindowEnd : prediction.predictedEnd;
    final until = SolaDateUtils.calendarDaysBetween(today, start);
    final elapsed = SolaDateUtils.calendarDaysBetween(end, today) > 0;
    final status = switch (until) {
      0 => 'Expected today',
      1 => 'Expected tomorrow',
      > 1 => 'Expected in about $until days',
      _ => 'Estimated dates',
    };
    final theme = Theme.of(context);
    final color = fertile ? AppColors.ovulatory : AppColors.menstrual;
    return InsightCard(
      fertile
          ? 'Fertile window'
          : elapsed
              ? 'Past period estimate'
              : 'Next period',
      subtitle: '$status  ·  ${dateSpan(start, end)}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Center(
            child: Wrap(
                spacing: 5,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
              for (final date in SolaDateUtils.dateRange(start, end))
                Semantics(
                  label: SolaDateUtils.formatFull(date),
                  excludeSemantics: true,
                  child: Container(
                    decoration: BoxDecoration(
                      color: color.withAlpha(47),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                          width: 2,
                          color: DateUtils.isSameDay(today, date)
                              ? color
                              : Colors.transparent),
                    ),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
                    child: Column(children: [
                      Text(DateFormat.E().format(date),
                          style: theme.textTheme.labelMedium),
                      Text('${date.day}', style: theme.textTheme.titleMedium),
                    ]),
                  ),
                ),
            ])),
        const SizedBox(height: 16),
        Text(fromSettings
            ? 'Based on your settings. Cara will use your history after three complete cycles.'
            : prediction.isIrregular
                ? 'Your recent cycle lengths vary, so the estimated dates may shift.'
                : 'Based on your recent cycles. The actual dates may vary.'),
        if (fertile) ...[
          const SizedBox(height: 8),
          const Text(
              'This estimate can’t confirm ovulation. Don’t rely on it for birth control.'),
        ],
      ]),
    );
  }
}
