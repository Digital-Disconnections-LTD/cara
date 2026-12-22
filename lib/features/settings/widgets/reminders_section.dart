import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../data/database/app_database.dart';
import '../../../data/models/notification_preference_model.dart';
import '../../../providers/database_provider.dart';
import '../../../providers/notification_providers.dart';
import '../../../services/notification/notification_scheduler.dart';
import 'settings_section.dart';

class RemindersSection extends ConsumerStatefulWidget {
  const RemindersSection({super.key});

  @override
  ConsumerState<RemindersSection> createState() => _RemindersSectionState();
}

class _RemindersSectionState extends ConsumerState<RemindersSection>
    with AutomaticKeepAliveClientMixin {
  bool _saving = false;

  // Finishing a write must still refresh the scheduling provider if the user
  // scrolls away while the OS permission dialog is open.
  @override
  bool get wantKeepAlive => _saving;

  void _busy(bool value) {
    setState(() => _saving = value);
    updateKeepAlive();
  }

  void _notice(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _save(
      String type, NotificationPreferencesTableCompanion change) async {
    if (_saving) return;
    _busy(true);
    try {
      if (change.enabled.present && change.enabled.value == 1) {
        final service = ref.read(notificationServiceProvider);
        await service.initialize();
        if (!mounted) return;
        final allowed = await service.requestPermission();
        if (!mounted) return;
        if (!allowed) {
          _notice(
              'Allow notifications for Cara in your device settings to turn on reminders.');
          return;
        }
      }
      await ref.read(notificationDaoProvider).updatePreference(type, change);
      if (!mounted) return;
      ref.invalidate(notificationPrefsProvider);
      await ref.read(notificationPrefsProvider.future);
    } catch (_) {
      if (mounted) _notice('Couldn’t update this reminder. Please try again.');
    } finally {
      if (mounted) _busy(false);
    }
  }

  String _leadLabel(int lead) => switch (lead) {
        0 => 'On the estimated start date',
        1 => '1 day before',
        _ => '$lead days before',
      };

  Future<void> _pickLead(String type, String title, int lead) async {
    final selected = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        top: false,
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
            for (var i = 0; i <= 7; i++)
              Semantics(
                selected: lead == i,
                child: ListTile(
                  title: Text(_leadLabel(i)),
                  trailing: lead == i ? const Icon(Icons.check_rounded) : null,
                  onTap: () => Navigator.pop(context, i),
                ),
              ),
          ],
        ),
      ),
    );
    if (!mounted || selected == null || selected == lead) return;
    await _save(type,
        NotificationPreferencesTableCompanion(daysBefore: Value(selected)));
  }

  Future<void> _pickTime(String type, TimeOfDay time) async {
    final chosen = await showTimePicker(context: context, initialTime: time);
    if (!mounted || chosen == null || chosen == time) return;
    final hh = chosen.hour.toString().padLeft(2, '0');
    final mm = chosen.minute.toString().padLeft(2, '0');
    await _save(type,
        NotificationPreferencesTableCompanion(timeOfDay: Value('$hh:$mm')));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state = ref.watch(notificationPrefsProvider);
    final sync = ref.watch(notificationSyncProvider);
    final prefs = {
      for (final p in state.value ?? <NotificationPreferenceModel>[]) p.type: p
    };
    final period = prefs[kNotificationTypePeriodApproaching];
    final fertile = prefs[kNotificationTypeFertileWindow];
    final daily = prefs[kNotificationTypeDailyReminder];
    final theme = Theme.of(context);
    final clock = const TimeOfDay(hour: 9, minute: 0).format(context);
    final time = TimeOfDay.fromDateTime(
        DateTime.tryParse('2000-01-01 ${daily?.timeOfDay}') ??
            DateTime(2000, 1, 1, 21));

    return SettingsSection(
      title: 'Reminders',
      children: [
        if (state.isLoading && !state.hasValue)
          const Padding(
              padding: EdgeInsets.all(20), child: LinearProgressIndicator())
        else if (state.hasError ||
            period == null ||
            fertile == null ||
            daily == null)
          ListTile(
            title: const Text('Couldn’t load reminders'),
            trailing: IconButton(
              tooltip: 'Retry',
              onPressed: () => ref.invalidate(notificationPrefsProvider),
              icon: const Icon(Icons.refresh),
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Text(
                'Cycle reminders use estimated dates and arrive around $clock. Your lock screen may show period or fertility details.',
                style: theme.textTheme.bodyMedium!
                    .copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ),
          if (sync.hasError)
            ListTile(
              title: const Text('Couldn’t update reminders.'),
              trailing: TextButton(
                onPressed: () => ref.invalidate(notificationSyncProvider),
                child: const Text('Retry'),
              ),
            ),
          _row(
              period,
              'Period reminder',
              Icons.water_drop_outlined,
              AppColors.menstrual,
              _leadLabel(period.daysBefore ?? 5),
              () => _pickLead(
                  period.type, 'Period reminder', period.daysBefore ?? 5)),
          _row(
              fertile,
              'Fertile window',
              Icons.spa_outlined,
              AppColors.ovulatory,
              _leadLabel(fertile.daysBefore ?? 3),
              () => _pickLead(
                  fertile.type, 'Fertile window', fertile.daysBefore ?? 3)),
          _row(
              daily,
              'Daily log reminder',
              Icons.notifications_none_rounded,
              AppColors.follicular,
              time.format(context),
              () => _pickTime(daily.type, time)),
        ],
      ],
    );
  }

  Widget _row(NotificationPreferenceModel pref, String title, IconData icon,
      Color color, String detail, VoidCallback edit) {
    final theme = Theme.of(context);
    final accent = settingsAccent(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 12, 4),
      child: Row(children: [
        Expanded(
          child: Semantics(
            button: true,
            hint: 'Change timing',
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _saving ? null : edit,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  if (MediaQuery.textScalerOf(context).scale(14) <= 20) ...[
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: color.withAlpha(37),
                      child: Icon(icon,
                          size: 21,
                          color: Color.lerp(
                              color, theme.colorScheme.onSurface, .35)),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(title, style: theme.textTheme.titleMedium),
                        Row(children: [
                          Flexible(
                              child: Text(detail,
                                  style: theme.textTheme.bodyMedium!
                                      .copyWith(color: accent))),
                          Icon(Icons.expand_more_rounded,
                              color: accent, size: 20),
                        ]),
                      ])),
                ]),
              ),
            ),
          ),
        ),
        Semantics(
          label: title,
          child: Switch.adaptive(
            value: pref.enabled,
            onChanged: _saving
                ? null
                : (enabled) => _save(
                    pref.type,
                    NotificationPreferencesTableCompanion(
                        enabled: Value(enabled ? 1 : 0))),
          ),
        ),
      ]),
    );
  }
}
