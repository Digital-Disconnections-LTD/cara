import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/extensions/date_extensions.dart';
import '../../../navigation/route_names.dart';
import '../../../providers/calendar_providers.dart';
import '../../../providers/database_provider.dart';
import '../../../providers/period_action_providers.dart';
import 'day_cell.dart';
import 'period_day_action.dart';

// Notes are deliberately fetched only when a day is opened.
final _dayNote =
    FutureProvider.autoDispose.family<String?, DateTime>((ref, date) async {
  final note = await ref.watch(dailyNoteDaoProvider).getNoteForDate(date);
  return note?.content;
});

class DayDetailSheet extends ConsumerWidget {
  const DayDetailSheet({super.key, required this.date});

  final DateTime date;

  static Future<void> show(BuildContext context, DateTime date) async {
    final edit = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => DayDetailSheet(date: date),
    );
    if (edit == true && context.mounted) context.go(RouteNames.log);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final data = ref.watch(dayDataProvider(date));
    final future = date.isAfterToday;
    final active = ref.watch(activePeriodStartProvider).value;
    final mark = DayMark.forDay(data);
    final symptoms = data?.symptomEntries ?? const [];
    final note = future ? null : ref.watch(_dayNote(date));
    final content = data?.dailyNote?.content ?? note?.value;
    final hasEntry = mark == DayMark.recorded ||
        symptoms.isNotEmpty ||
        (content?.isNotEmpty ?? false);
    final flow = data?.periodLog?.flowIntensity.displayName;
    final description = switch (mark) {
      DayMark.recorded => flow == null ? 'Period start' : '$flow flow',
      DayMark.predicted =>
        'Your period may fall on this day. The exact dates can change.',
      DayMark.fertile =>
        'This day falls in your estimated fertile window. Don’t use these dates for contraception.',
      null when data == null => 'Day details unavailable',
      null when future => 'You can log this day when it arrives.',
      null when active != null && !date.isBefore(active) =>
        'Period in progress since ${active.shortFormatted}.',
      null => 'No period logged',
    };

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                    child: Text(DateFormat.yMMMMEEEEd().format(date),
                        style: theme.textTheme.titleLarge)),
                const CloseButton(),
              ],
            ),
            if (!future && data?.cycleDay != null)
              Text('Cycle day ${data!.cycleDay}',
                  style: TextStyle(color: colors.onSurfaceVariant)),
            const SizedBox(height: 16),
            if (mark != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    DayMarker(mark: mark, size: 15),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(mark.label,
                            style: theme.textTheme.titleMedium)),
                  ],
                ),
              ),
            Text(description, style: TextStyle(color: colors.onSurfaceVariant)),
            if (symptoms.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text('Symptoms', style: theme.textTheme.titleMedium),
              for (final entry in symptoms)
                Text(
                    '${entry.symptom?.name ?? "Symptom"} · ${entry.severity.displayName}'),
            ],
            if (content != null && content.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text('Note', style: theme.textTheme.titleMedium),
              Text(content),
            ] else if (note?.hasError ?? false)
              const Text('Couldn’t load your note.'),
            if (!future) ...[
              const SizedBox(height: 20),
              if (data != null) ...[
                PeriodDayAction(date: date),
                const SizedBox(height: 8),
              ],
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.accent,
                    side: BorderSide(color: colors.accent),
                  ),
                  onPressed: () {
                    ref.read(selectedDateProvider.notifier).state = date;
                    Navigator.of(context).pop(true);
                  },
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: Text(hasEntry ? 'Edit entry' : 'Log this day'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
