import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/enums/export_range.dart';
import '../../../core/utils/date_utils.dart';
import '../../../providers/cycle_providers.dart';
import '../../../providers/period_action_providers.dart';
import '../../../providers/symptom_providers.dart';
import '../../settings/widgets/coffee_support.dart';
import '../../shared/widgets/sola_scaffold.dart';
import '../cycle_breakdown.dart';
import '../widgets/cycle_length_chart.dart';
import '../widgets/cycle_summary_card.dart';
import '../widgets/insight_card.dart';
import '../widgets/phase_info_card.dart';
import '../widgets/prediction_card.dart';
import '../widgets/symptom_frequency_chart.dart';

class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cycleState = ref.watch(currentCycleProvider);
    final historyState = ref.watch(completedCyclesProvider);
    final active = ref.watch(activePeriodStartProvider);
    final forecast = ref.watch(predictionProvider);
    final fromSettings = ref.watch(isEstimateFromSettingsProvider);
    final symptoms = ref.watch(symptomStatsProvider(ExportRange.threeMonths));
    final today = DateUtils.dateOnly(DateTime.now());
    final current = cycleState.value;
    final history = (historyState.value ?? [])
        .where(
            (c) => !c.isPredicted && c.cycleLength != null && c.endDate != null)
        .toList();
    final latest = history.firstOrNull;
    final estimate = forecast.value;
    final day = current == null
        ? 0
        : SolaDateUtils.calendarDaysBetween(current.startDate, today) + 1;
    final tracking =
        current != null && DateUtils.isSameDay(active.value, current.startDate);
    final breakdown = current == null
        ? null
        : CycleBreakdown.forecast(current, estimate,
            inProgress: tracking, cycleDay: day);
    final phase = breakdown?.phaseAt(day);

    Widget page(String name, List<Widget> children) => RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(currentCycleProvider);
            ref.invalidate(activePeriodStartProvider);
            ref.invalidate(completedCyclesProvider);
            ref.invalidate(predictionProvider);
            ref.invalidate(symptomStatsProvider);
          },
          child: ListView.separated(
            key: PageStorageKey(name),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(top: 12, bottom: 24),
            itemCount: children.length,
            itemBuilder: (_, i) => children[i],
            separatorBuilder: (_, __) => const SizedBox(height: 12),
          ),
        );

    final failed = cycleState.hasError ||
        historyState.hasError ||
        active.hasError ||
        forecast.hasError;
    final loading = cycleState.isLoading ||
        historyState.isLoading ||
        active.isLoading ||
        forecast.isLoading;
    final unavailable = InsightCard(
      'Cycle estimates',
      subtitle: failed
          ? 'Couldn’t load your cycle. Pull down to retry.'
          : loading
              ? 'Loading your cycle…'
              : current == null
                  ? 'Log your first period to see cycle estimates.'
                  : 'Keep logging your periods to update your estimates.',
    );

    final period = current?.periodLength;
    final periodCard = current == null
        ? unavailable
        : InsightCard(
            tracking ? 'Period in progress' : 'Most recent period',
            subtitle: tracking
                ? 'Day $day  ·  Started ${SolaDateUtils.formatShort(current.startDate)}'
                : period == null
                    ? 'Started ${SolaDateUtils.formatShort(current.startDate)}. Length not recorded.'
                    : '${days(period)} logged  ·  ${dateSpan(current.startDate, DateUtils.addDaysToDate(current.startDate, period - 1))}',
          );
    final nextPeriod = estimate == null
        ? unavailable
        : PredictionCard(
            prediction: estimate, fromSettings: fromSettings, today: today);
    final showCycle = !failed && !loading && current != null && day > 0;
    final accent = chartPlum(context);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: DecoratedBox(
        decoration: BoxDecoration(
            gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.darkBackground.withAlpha(130), Colors.transparent],
          stops: const [0, .35],
        )),
        child: SolaScaffold(
          padding: EdgeInsets.symmetric(
              horizontal: MediaQuery.sizeOf(context).width < 360 ? 8 : 16),
          child: Center(
              child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: DefaultTabController(
                length: 3,
                child: Column(children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Semantics(
                        header: true,
                        child: Text('Cycle analysis',
                            style: theme.textTheme.headlineMedium!.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.bold))),
                  ),
                  Material(
                    color: theme.colorScheme.surface.withAlpha(245),
                    borderRadius: BorderRadius.circular(18),
                    clipBehavior: Clip.antiAlias,
                    child: TabBar(
                      indicatorColor: accent,
                      labelColor: accent,
                      indicatorWeight: 3,
                      labelPadding: EdgeInsets.zero,
                      dividerColor: Colors.transparent,
                      unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
                      labelStyle:
                          theme.textTheme.titleSmall!.copyWith(height: 1.2),
                      tabs: const [
                        Tab(text: 'Cycle'),
                        Tab(text: 'Period'),
                        Tab(text: 'Fertile')
                      ],
                    ),
                  ),
                  Expanded(
                      child: TabBarView(children: [
                    page('cycle', [
                      if (!showCycle)
                        unavailable
                      else if (breakdown != null)
                        PhaseInfoCard(
                            cycle: breakdown,
                            day: day,
                            fromSettings: fromSettings,
                            periodLogged: !tracking && period != null)
                      else
                        periodCard,
                      if (showCycle && latest != null && breakdown != null)
                        CycleSummaryCard(
                            current: breakdown,
                            previous: CycleBreakdown(latest.startDate,
                                latest.cycleLength!, latest.periodLength))
                      else if (showCycle && estimate != null)
                        nextPeriod,
                      if (showCycle || history.isNotEmpty)
                        CycleLengthChart(completedCycles: history),
                      symptoms.when(
                        loading: () => const InsightCard('Symptom patterns',
                            subtitle: 'Loading your symptoms…'),
                        error: (_, __) => const InsightCard('Symptom patterns',
                            subtitle:
                                'Couldn’t load symptoms. Pull down to retry.'),
                        data: (stats) => SymptomFrequencyChart(stats: stats),
                      ),
                      if (showCycle && phase != null)
                        PhaseTip(phase: phase, day: day),
                      const CoffeeSupport.reminder(),
                    ]),
                    page('period', [
                      if (!showCycle)
                        unavailable
                      else ...[
                        periodCard,
                        if (estimate != null) nextPeriod,
                      ],
                      if (showCycle || history.isNotEmpty)
                        CycleLengthChart(
                            completedCycles: history, periods: true),
                    ]),
                    page('fertile', [
                      if (!showCycle || estimate == null)
                        unavailable
                      else ...[
                        PredictionCard(
                            prediction: estimate,
                            fromSettings: fromSettings,
                            today: today,
                            fertile: true),
                        if (breakdown != null)
                          PhaseInfoCard(
                              cycle: breakdown,
                              day: day,
                              fromSettings: fromSettings,
                              periodLogged: !tracking && period != null),
                      ],
                    ]),
                  ])),
                ])),
          )),
        ),
      ),
    );
  }
}
