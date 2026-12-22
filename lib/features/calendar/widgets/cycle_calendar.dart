import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../../core/extensions/date_extensions.dart';
import '../../../providers/calendar_providers.dart';
import '../../../providers/cycle_providers.dart';
import 'day_cell.dart';
import 'day_detail_sheet.dart';
import 'period_dates_editor.dart';

class CycleCalendar extends ConsumerWidget {
  const CycleCalendar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final focused = ref.watch(focusedMonthProvider);
    final month = DateTime(focused.year, focused.month);
    final current = ref.watch(currentCycleProvider).value;
    final estimate = ref.watch(predictionProvider).value;
    final visible = ref.watch(monthDataCacheProvider(month));
    final days = {
      for (final data in [
        ref.watch(
            monthDataCacheProvider(DateTime(month.year, month.month - 1))),
        visible,
        ref.watch(
            monthDataCacheProvider(DateTime(month.year, month.month + 1))),
      ])
        if (data.value != null)
          for (final day in data.value!.values)
            day.date: calendarDay(day, current, estimate),
    };
    final today = DateTime.now().startOfDay;
    final colors = Theme.of(context).colorScheme;
    final weekday = TextStyle(
        color: colors.onSurfaceVariant,
        fontWeight: FontWeight.w600,
        fontSize: 12);
    final largeText = MediaQuery.textScalerOf(context).scale(12) > 16;

    void showMonth(DateTime day) {
      ref.read(focusedMonthProvider.notifier).state = day.startOfDay;
    }

    // TableCalendar uses UTC midnight for civil dates. The cache uses local
    // midnight. Copy the date fields, never convert the instant to local time.
    DayMark? markFor(DateTime day) => DayMark.forDay(days[day.startOfDay]);
    bool hasSymptoms(DateTime day) =>
        days[day.startOfDay]?.symptomEntries.isNotEmpty ?? false;
    void details(DateTime day) {
      HapticFeedback.selectionClick();
      DayDetailSheet.show(context, day.startOfDay);
    }

    return Column(
      children: [
        _Forecast(onSelect: showMonth),
        const Divider(indent: 8, endIndent: 8),
        Padding(
          padding: const EdgeInsets.only(left: 8, top: 4),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  liveRegion: true,
                  child: Text(
                    largeText || MediaQuery.sizeOf(context).width < 380
                        ? DateFormat.yMMM().format(focused)
                        : focused.monthYear,
                    style: const TextStyle(
                        fontSize: 19,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.4),
                  ),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: colors.accent),
                onPressed: () => focused.monthKey == today.monthKey
                    ? details(today)
                    : showMonth(today),
                child: const Text('Today'),
              ),
              IconButton(
                tooltip: 'Previous month',
                onPressed: focused.year == 2000 && focused.month == 1
                    ? null
                    : () =>
                        showMonth(DateTime(focused.year, focused.month - 1)),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              IconButton(
                tooltip: 'Next month',
                onPressed: focused.year == 2100 && focused.month == 12
                    ? null
                    : () =>
                        showMonth(DateTime(focused.year, focused.month + 1)),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
        ),
        if (visible.hasError)
          TextButton(
            onPressed: () => ref.invalidate(monthDataCacheProvider(month)),
            style: TextButton.styleFrom(foregroundColor: colors.accent),
            child: const Text('Couldn’t load calendar. Retry'),
          ),
        TableCalendar<Object>(
          focusedDay: focused,
          currentDay: today,
          firstDay: DateTime(2000),
          lastDay: DateTime(2100, 12, 31),
          headerVisible: false,
          startingDayOfWeek: StartingDayOfWeek.monday,
          availableGestures: AvailableGestures.horizontalSwipe,
          pageAnimationEnabled: !MediaQuery.disableAnimationsOf(context),
          daysOfWeekHeight: MediaQuery.textScalerOf(context).scale(12) + 16,
          rowHeight: 46,
          daysOfWeekStyle: DaysOfWeekStyle(
            weekdayStyle: weekday,
            weekendStyle: weekday,
            dowTextFormatter: (day, locale) =>
                DateFormat(largeText ? 'EEEEE' : 'EEE', locale).format(day),
          ),
          calendarStyle: const CalendarStyle(outsideDaysVisible: false),
          calendarBuilders: CalendarBuilders<Object>(
            prioritizedBuilder: (context, day, _) {
              final mark = markFor(day);
              bool fertile(int offset) =>
                  markFor(day.add(Duration(days: offset))) == DayMark.fertile;
              return DayCell(
                day: day,
                mark: mark,
                hasSymptoms: hasSymptoms(day),
                isToday: day.isSameDay(today),
                joinLeft: mark == DayMark.fertile &&
                    day.weekday != DateTime.monday &&
                    day.day > 1 &&
                    fertile(-1),
                joinRight: mark == DayMark.fertile &&
                    day.weekday != DateTime.sunday &&
                    day.day != DateUtils.getDaysInMonth(day.year, day.month) &&
                    fertile(1),
              );
            },
            // TableCalendar excludes child semantics from its date label.
            // Sibling markers let screen readers hear both date and status.
            markerBuilder: (context, day, _) => Semantics(
              button: true,
              label: [
                if (day.isSameDay(today)) 'Today',
                if (markFor(day) case final mark?) mark.label,
                if (hasSymptoms(day)) 'Symptoms logged',
              ].join(', '),
            ),
          ),
          onDaySelected: (date, _) => details(date),
          onPageChanged: showMonth,
        ),
        const SizedBox(height: 10),
        const Divider(indent: 8, endIndent: 8),
        const Padding(
            padding: EdgeInsets.symmetric(vertical: 14, horizontal: 10),
            child: CalendarLegend()),
        FilledButton.icon(
          onPressed: () => showPeriodDatesEditor(context, focused),
          style: FilledButton.styleFrom(
              backgroundColor: colors.period,
              foregroundColor: colors.surface,
              minimumSize: const Size(0, 46)),
          icon: const Icon(Icons.edit_calendar_rounded, size: 18),
          label: const Text('Edit period dates'),
        ),
        const SizedBox(height: 14),
      ],
    );
  }
}

class _Forecast extends ConsumerWidget {
  const _Forecast({required this.onSelect});
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(predictionProvider);
    final estimate = result.value;
    final colors = Theme.of(context).colorScheme;
    if (estimate == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
        child: Text(
          result.hasError
              ? 'Couldn’t load your estimates.'
              : result.isLoading
                  ? 'Loading estimates…'
                  : 'Tap a date to log a past period, symptoms or notes.',
          textAlign: TextAlign.center,
        ),
      );
    }
    final fromSettings = ref.watch(isEstimateFromSettingsProvider);
    final past = estimate.predictedEnd.isBeforeToday;

    Widget range(IconData icon, Color color, String label, DateTime start,
        DateTime end) {
      final dates = start.isSameDay(end)
          ? start.shortFormatted
          : start.monthKey == end.monthKey
              ? '${start.shortFormatted}–${end.day}'
              : '${start.shortFormatted} – ${end.shortFormatted}';
      return Expanded(
        child: TextButton(
          onPressed: () => onSelect(start),
          style: TextButton.styleFrom(
            foregroundColor: color,
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 16),
                  const SizedBox(width: 4),
                  Flexible(
                      child: Text(label,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0))),
                ],
              ),
              const SizedBox(height: 4),
              Text(dates,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.4,
                      color: colors.onSurface)),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 12),
      child: Column(
        children: [
          Row(
            children: [
              range(
                  Icons.water_drop_outlined,
                  colors.period,
                  past ? 'Period estimate' : 'Next period',
                  estimate.predictedStart,
                  estimate.predictedEnd),
              const SizedBox(height: 36, child: VerticalDivider(width: 1)),
              range(
                  Icons.eco_outlined,
                  colors.fertile,
                  estimate.fertileWindowEnd.isBeforeToday
                      ? 'Past fertile estimate'
                      : 'Likely fertile',
                  estimate.fertileWindowStart,
                  estimate.fertileWindowEnd),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '${fromSettings ? "Based on your settings" : "Estimated dates"} · Not for contraception',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
