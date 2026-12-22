import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/extensions/date_extensions.dart';
import '../../../providers/calendar_providers.dart';
import '../../../providers/cycle_providers.dart';
import '../../../providers/database_provider.dart';
import '../../../providers/period_action_providers.dart';
import 'period_action.dart';

/// Keep the selected date through the confirmation sheet. A single-day edit
/// remains available separately from removing a whole period.
class PeriodDayAction extends ConsumerStatefulWidget {
  const PeriodDayAction({super.key, required this.date});
  final DateTime date;

  @override
  ConsumerState<PeriodDayAction> createState() => _PeriodDayActionState();
}

class _PeriodDayActionState extends ConsumerState<PeriodDayAction> {
  bool _busy = false;
  String? _error;

  Future<void> _remove(int? cycleId) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final cycle =
          await ref.read(cycleDaoProvider).periodForDay(widget.date, cycleId);
      if (!mounted) return;
      if (cycle == null) throw StateError('Missing cycle');
      final start = cycle.startDate;
      final end = DateTime(
          start.year, start.month, start.day + (cycle.periodLength ?? 1) - 1);
      if (widget.date.isBefore(start) || widget.date.isAfter(end)) {
        throw StateError('Period changed');
      }
      final dates = start == end
          ? start.formatted
          : '${start.formatted} – ${end.formatted}';
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Remove period?'),
          content: Text(
              'Remove the period logged for $dates? Your symptoms and notes will stay. Cycle dates and estimates will update.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error),
              child: const Text('Remove period'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      await ref.read(cycleDetectionServiceProvider).removePeriod(
            cycleId: cycle.id,
            start: start,
            end: end,
          );
      if (!mounted) return;
      refreshAfterLog(ref);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Period removed.')));
      Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Couldn’t remove this period. Reopen the date to try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final date = widget.date;
    final data = ref.watch(dayDataProvider(date));
    final active = ref.watch(activePeriodStartProvider);
    if (data == null || date.isAfterToday || !active.hasValue) {
      return const SizedBox.shrink();
    }
    final start = active.value;
    final recorded = data.periodLog != null || data.isPeriodStart;
    final canStart = start == null && !recorded;
    final canEnd = start != null && !date.isBefore(start);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (canStart || canEnd)
          FilledButton.icon(
            onPressed: _busy
                ? null
                : () async {
                    final saved = await showPeriodSheet(context,
                        start: start, initialDate: date);
                    if (mounted && saved == true) {
                      Navigator.of(this.context).pop();
                    }
                  },
            icon: const Icon(Icons.water_drop_outlined),
            label: Text(canStart
                ? 'Start period on this day'
                : 'End period on this day'),
          ),
        if (recorded)
          TextButton.icon(
            onPressed: _busy ? null : () => _remove(data.periodLog?.cycleId),
            icon: const Icon(Icons.delete_outline_rounded),
            style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error),
            label: const Text('Remove period'),
          ),
        if (_error != null)
          Text(_error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
    );
  }
}
