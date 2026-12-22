import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/enums/flow_intensity.dart';
import '../../../core/extensions/date_extensions.dart';
import '../../../data/models/day_data_model.dart';
import '../../../providers/calendar_providers.dart';
import '../../../providers/cycle_providers.dart';
import '../../../providers/period_action_providers.dart';
import 'day_cell.dart';

/// Group only contiguous days, even when a range crosses a DST boundary.
String periodDateSummary(Set<DateTime> dates) {
  final ordered = dates.toList()..sort();
  final ranges = <String>[];
  final format = DateFormat.yMMMd();
  for (var i = 0; i < ordered.length; i++) {
    final first = ordered[i];
    while (i + 1 < ordered.length &&
        DateUtils.isSameDay(
            DateUtils.addDaysToDate(ordered[i], 1), ordered[i + 1])) {
      i++;
    }
    final last = ordered[i];
    if (first == last) {
      ranges.add(format.format(first));
    } else if (first.year == last.year && first.month == last.month) {
      ranges
          .add('${DateFormat.MMMd().format(first)}–${last.day}, ${last.year}');
    } else {
      ranges.add('${format.format(first)} – ${format.format(last)}');
    }
  }
  return ranges.join('\n');
}

Future<void> showPeriodDatesEditor(BuildContext context, DateTime focused) =>
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _PeriodDatesEditor(focused),
      ),
    );

class _PeriodDatesEditor extends ConsumerStatefulWidget {
  const _PeriodDatesEditor(this.focused);
  final DateTime focused;

  @override
  ConsumerState<_PeriodDatesEditor> createState() => _PeriodDatesEditorState();
}

class _PeriodDatesEditorState extends ConsumerState<_PeriodDatesEditor> {
  final _center = GlobalKey();
  final _scroll = ScrollController();
  final _today = DateTime.now().startOfDay;
  // Only store explicit changes. Scrolling, cancellation and predicting dates
  // never create entries or replace existing flow details.
  final _added = <DateTime>{};
  final _removed = <DateTime>{};
  bool _saving = false;
  late final _anchor = widget.focused.isAfter(_today) ? _today : widget.focused;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _toggle(DateTime date, bool logged) {
    setState(() {
      final changes = logged ? _removed : _added;
      if (!changes.add(date)) changes.remove(date);
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    var flow = FlowIntensity.medium;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, update) {
        return AlertDialog(
          scrollable: true,
          title: const Text('Review period dates'),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_added.isNotEmpty) ...[
                Text('Add ${periodDateSummary(_added)}'),
                const SizedBox(height: 12),
                const Text('Flow for new days'),
                Wrap(spacing: 6, children: [
                  for (final choice in FlowIntensity.values)
                    ChoiceChip(
                      selected: flow == choice,
                      label: Text(choice.displayName),
                      onSelected: (_) => update(() => flow = choice),
                    ),
                ]),
                const SizedBox(height: 12),
              ],
              if (_removed.isNotEmpty) ...[
                Text('Remove ${periodDateSummary(_removed)}'),
                const SizedBox(height: 12),
              ],
              const Text(
                  'Symptoms and notes will stay. Cycle dates and estimates will update.'),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Go back')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Save changes')),
          ],
        );
      }),
    );
    if (!mounted || approved != true) return;
    setState(() => _saving = true);
    try {
      await ref.read(cycleDetectionServiceProvider).editPeriodDates(
            added: _added,
            removed: _removed,
            flow: flow,
          );
      if (!mounted) return;
      refreshAfterLog(ref);
      Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                'Couldn’t save. Reopen the calendar to check your dates.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final anchor = _anchor.year * 12 + _anchor.month - 1;
    final latest = _today.year * 12 + _today.month - 1;
    final count = _added.length + _removed.length;
    final previous = DateTime(_anchor.year, _anchor.month - 1);

    Widget months({required bool before}) => SliverList.builder(
          key: before ? null : _center,
          itemCount: before ? anchor - 2000 * 12 : latest - anchor + 1,
          itemBuilder: (_, index) {
            final number = anchor + (before ? -index - 1 : index);
            final month = DateTime(number ~/ 12, number % 12 + 1);
            return Consumer(builder: (context, ref, _) {
              final records = ref.watch(monthDataCacheProvider(month));
              final estimate = ref.watch(predictionProvider).value;
              return Column(children: [
                const Divider(),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child:
                      Text(month.monthYear, style: theme.textTheme.titleMedium),
                ),
                records.when(
                  loading: () => const SizedBox(
                      height: 264,
                      child: Center(child: CircularProgressIndicator())),
                  error: (_, __) => TextButton(
                    onPressed: () =>
                        ref.invalidate(monthDataCacheProvider(month)),
                    child: const Text('Retry loading month'),
                  ),
                  data: (days) =>
                      LayoutBuilder(builder: (context, constraints) {
                    return Wrap(children: [
                      for (int i = 1 - month.weekday;
                          i < DateUtils.getDaysInMonth(month.year, month.month);
                          i++)
                        SizedBox(
                          width: constraints.maxWidth / 7,
                          height: 54,
                          child: i < 0
                              ? null
                              : _day(
                                  days[
                                      DateTime(month.year, month.month, i + 1)],
                                  estimate?.predictedStart,
                                  estimate?.predictedEnd,
                                ),
                        ),
                    ]);
                  }),
                ),
              ]);
            });
          },
        );

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: colors.surface,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          centerTitle: true,
          title: const Text('Edit period dates'),
        ),
        body: SafeArea(
          child: Center(
              child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                    'Check each day you had your period. Uncheck a day to remove it.',
                    textAlign: TextAlign.center),
              ),
              Row(children: [
                for (final name in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                  Expanded(
                      child: Text(name,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.labelMedium)),
              ]),
              Expanded(
                child: IgnorePointer(
                  ignoring: _saving,
                  child: CustomScrollView(
                    controller: _scroll,
                    center: _center,
                    slivers: [
                      months(before: true),
                      months(before: false),
                      if (anchor == latest && previous.year >= 2000)
                        SliverToBoxAdapter(
                          child: Center(
                            child: TextButton.icon(
                              icon: const Icon(Icons.arrow_upward_rounded),
                              label: Text('Go to ${previous.monthYear}'),
                              onPressed: () {
                                final weeks = ((previous.weekday -
                                            1 +
                                            DateUtils.getDaysInMonth(
                                                previous.year,
                                                previous.month)) /
                                        7)
                                    .ceil();
                                _scroll.animateTo(-(weeks * 54.0 + 70),
                                    duration: const Duration(milliseconds: 350),
                                    curve: Curves.easeInOut);
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                          onPressed:
                              _saving ? null : () => Navigator.pop(context),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed: count == 0 || _saving ? null : _save,
                          child: Text(_saving ? 'Saving…' : 'Save')),
                    ]),
              ),
            ]),
          )),
        ),
      ),
    );
  }

  Widget? _day(DayDataModel? day, DateTime? start, DateTime? end) {
    if (day == null) return null;
    final date = day.date;
    final colors = Theme.of(context).colorScheme;
    final future = date.isAfter(_today);
    final logged = day.periodLog != null || day.isPeriodStart;
    final selected =
        _added.contains(date) || logged && !_removed.contains(date);
    final predicted = start != null &&
        end != null &&
        !date.isBefore(start) &&
        !date.isAfter(end);
    return Semantics(
      checked: selected,
      enabled: !future,
      label:
          '${date.formatted}${predicted && !selected ? ", estimated period" : ""}',
      child: InkWell(
        onTap: future ? null : () => _toggle(date, logged),
        child: ExcludeSemantics(
            child:
                Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('${date.day}',
              textScaler:
                  MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.35),
              style: TextStyle(
                fontWeight:
                    date == _today ? FontWeight.bold : FontWeight.normal,
                color: selected
                    ? colors.period
                    : future
                        ? Theme.of(context).disabledColor
                        : colors.onSurface,
              )),
          const SizedBox(height: 2),
          if (selected)
            Icon(Icons.check_circle_rounded, color: colors.period, size: 20)
          else if (predicted)
            CustomPaint(
                size: const Size.square(17),
                painter: DottedRing(color: colors.period))
          else if (!future)
            Icon(Icons.circle_outlined,
                color: colors.onSurfaceVariant, size: 19)
          else
            const SizedBox(height: 19),
        ])),
      ),
    );
  }
}
