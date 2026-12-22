import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../data/models/symptom_stat_model.dart';
import 'insight_card.dart';

class SymptomFrequencyChart extends StatelessWidget {
  const SymptomFrequencyChart(
      {super.key, required this.stats, this.maxItems = 8});

  final List<SymptomStat> stats;
  final int maxItems;

  @override
  Widget build(BuildContext context) {
    if (stats.isEmpty) {
      return const InsightCard('Symptom patterns',
          subtitle: 'Log symptoms to see which ones come up most often.');
    }
    final sorted = List.of(stats)
      ..sort((a, b) => b.occurrenceCount.compareTo(a.occurrenceCount));
    final maxCount = sorted.first.occurrenceCount;
    return InsightCard(
      'Symptom patterns',
      subtitle: 'Times logged in the last 3 months',
      child: Column(spacing: 12, children: [
        for (final stat in sorted.take(maxItems))
          Column(children: [
            Row(children: [
              Expanded(child: Text(stat.symptomName)),
              Text('${stat.occurrenceCount}',
                  style: Theme.of(context).textTheme.titleSmall),
            ]),
            const SizedBox(height: 4),
            ExcludeSemantics(
                child: LinearProgressIndicator(
              minHeight: 8,
              borderRadius: BorderRadius.circular(8),
              value: maxCount > 0 ? stat.occurrenceCount / maxCount : 0,
              color: stat.averageSeverity >= 2.5
                  ? AppColors.menstrual
                  : stat.averageSeverity >= 1.5
                      ? AppColors.ovulatory
                      : AppColors.follicular,
              backgroundColor:
                  Theme.of(context).colorScheme.onSurface.withAlpha(16),
            )),
          ]),
      ]),
    );
  }
}
