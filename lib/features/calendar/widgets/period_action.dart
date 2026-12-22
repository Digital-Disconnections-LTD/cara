import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/enums/flow_intensity.dart';
import '../../../core/extensions/date_extensions.dart';
import '../../../core/utils/date_utils.dart';
import '../../../providers/cycle_providers.dart';
import '../../../providers/period_action_providers.dart';

final _actionStyle = FilledButton.styleFrom(
  backgroundColor: const Color(0xFF823DA0),
  foregroundColor: Colors.white,
  minimumSize: const Size(double.infinity, 50),
  shape: const StadiumBorder(),
  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
);

class PeriodAction extends ConsumerWidget {
  const PeriodAction({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activePeriodStartProvider);
    final start = active.value;
    return FilledButton.icon(
      style: _actionStyle.copyWith(
        backgroundColor: const WidgetStatePropertyAll(Colors.white),
        foregroundColor: const WidgetStatePropertyAll(Color(0xFF422452)),
        iconColor: const WidgetStatePropertyAll(Color(0xFFC0365D)),
      ),
      icon: active.isLoading
          ? const SizedBox.square(
              dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : Icon(active.hasError ? Icons.refresh : Icons.water_drop_rounded),
      label: Text(active.hasError
          ? 'Retry period status'
          : start == null
              ? 'Start period'
              : 'End period'),
      onPressed: active.isLoading
          ? null
          : active.hasError
              ? () => ref.invalidate(activePeriodStartProvider)
              : () => showPeriodSheet(context, start: start),
    );
  }
}

Future<bool?> showPeriodSheet(
  BuildContext context, {
  required DateTime? start,
  DateTime? initialDate,
}) =>
    showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _PeriodSheet(start: start, initialDate: initialDate),
    );

class _PeriodSheet extends ConsumerStatefulWidget {
  const _PeriodSheet({required this.start, required this.initialDate});
  final DateTime? initialDate;
  final DateTime? start;

  @override
  ConsumerState<_PeriodSheet> createState() => _PeriodSheetState();
}

class _PeriodSheetState extends ConsumerState<_PeriodSheet> {
  final _today = DateTime.now().startOfDay;
  late DateTime _date = widget.initialDate != null &&
          SolaDateUtils.isInRange(
              widget.initialDate!, widget.start ?? DateTime(2000), _today)
      ? widget.initialDate!.startOfDay
      : _today;
  FlowIntensity _flow = FlowIntensity.medium;
  bool _saving = false;
  String? _error;

  int get _days =>
      SolaDateUtils.calendarDaysBetween(widget.start ?? _date, _date) + 1;

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      firstDate: widget.start ?? DateTime(2000),
      lastDate: _today,
      initialDate: _date,
      helpText: widget.start == null
          ? 'First day of bleeding'
          : 'Last day of bleeding',
    );
    if (mounted && picked != null) setState(() => _date = picked);
  }

  Future<void> _confirm({bool undo = false}) async {
    if (_saving) return;
    final start = widget.start;
    if (undo) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Undo period start?'),
          content: Text(
              'This removes the start you added on ${start!.formatted}. Existing logs, daily edits, symptoms and notes are kept.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Undo start')),
          ],
        ),
      );
      if (!mounted || proceed != true) return;
    } else if (_days > 14) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Log $_days days of bleeding?'),
          content: Text(
              'This fills every missing day from ${start!.formatted} through ${_date.formatted} with ${_flow.displayName.toLowerCase()} flow.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Review dates')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Log all days')),
          ],
        ),
      );
      if (!mounted || proceed != true) return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final service = ref.read(cycleDetectionServiceProvider);
      if (undo) {
        await service.undoPeriodStart(start!);
      } else {
        await service.savePeriodAction(
            activeStart: start, date: _date, flow: _flow);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save. Close and reopen to check your dates.';
      });
      return;
    }
    if (!mounted) return;
    refreshAfterLog(ref);
    HapticFeedback.mediumImpact();
    Navigator.pop(context, true);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(undo
          ? 'Period start undone.'
          : 'Period ${start == null ? 'started' : 'ended'} on ${_date.formatted}.'),
    ));
  }

  Widget _choice(String label, bool selected, VoidCallback onTap) {
    final theme = Theme.of(context);
    return ChoiceChip(
      label: Text(label),
      labelStyle: theme.textTheme.bodyMedium?.copyWith(
        color: selected
            ? theme.colorScheme.onPrimary
            : theme.colorScheme.onSurface,
      ),
      selected: selected,
      selectedColor: theme.colorScheme.primary,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      shape: const StadiumBorder(),
      showCheckmark: false,
      onSelected: (_) => onTap(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final start = widget.start;
    final yesterday = DateTime(_today.year, _today.month, _today.day - 1);
    final theme = Theme.of(context).textTheme;
    return PopScope(
      canPop: !_saving,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: AbsorbPointer(
            absorbing: _saving,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(children: [
                  Expanded(
                      child: Text(
                          start == null
                              ? 'First day of bleeding'
                              : 'Last day of bleeding',
                          style: theme.titleLarge)),
                  IconButton(
                      tooltip: 'Cancel',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(context)),
                ]),
                Text(
                    start == null
                        ? _date.formatted
                        : '${start.formatted} – ${_date.formatted} · $_days ${_days == 1 ? 'day' : 'days'}',
                    style: theme.bodyMedium),
                const SizedBox(height: 12),
                Wrap(spacing: 8, children: [
                  _choice('Today', _date == _today,
                      () => setState(() => _date = _today)),
                  if (start == null || !start.isAfter(yesterday))
                    _choice('Yesterday', _date == yesterday,
                        () => setState(() => _date = yesterday)),
                  if (start != _today)
                    _choice('Pick date', _date.isBefore(yesterday), _pickDate),
                ]),
                if (start == null || _days > 1) ...[
                  const SizedBox(height: 16),
                  Text(
                      start == null
                          ? 'Flow on this day'
                          : 'Flow for missing days',
                      style: theme.titleMedium),
                  Wrap(spacing: 8, children: [
                    for (final flow in FlowIntensity.values)
                      _choice(flow.displayName, _flow == flow,
                          () => setState(() => _flow = flow)),
                  ]),
                  const SizedBox(height: 8),
                  Text(
                      start == null
                          ? 'Only this day will be logged. Existing flow entries stay as saved.'
                          : 'Every missing day in this range will be logged. You can adjust each day in Log.',
                      style: theme.bodyMedium),
                ],
                if (_error != null)
                  Text(_error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                const SizedBox(height: 20),
                FilledButton(
                  style: _actionStyle,
                  onPressed: _saving ? null : _confirm,
                  child: Text(_saving
                      ? 'Saving…'
                      : start == null
                          ? 'Confirm start'
                          : 'Confirm end'),
                ),
                if (start != null)
                  Center(
                      child: TextButton.icon(
                    onPressed: () => _confirm(undo: true),
                    icon: const Icon(Icons.undo_rounded),
                    label: const Text('Undo start'),
                  )),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
