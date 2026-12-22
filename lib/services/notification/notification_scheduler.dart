import 'package:flutter/material.dart';

import '../../data/models/cycle_prediction_model.dart';
import '../../data/models/notification_preference_model.dart';
import 'notification_service.dart';

/// Notification type identifiers -- must match the values seeded into the
/// notification_preferences table by schema_v1.dart.
const String kNotificationTypePeriodApproaching = 'period_approaching';
const String kNotificationTypeFertileWindow = 'fertile_window';
const String kNotificationTypeDailyReminder = 'daily_reminder';

/// Unique notification IDs for each notification type.
///
/// Passed to [NotificationService] and stable so rescheduled notifications
/// correctly replace previously scheduled ones of the same type.
const int kNotificationIdPeriodApproaching = 1000;
const int kNotificationIdFertileWindow = 2000;
const int kNotificationIdDailyReminder = 3000;

/// Rebuild local reminders whenever the forecast or user preferences change.
class NotificationScheduler {
  NotificationScheduler({required NotificationService notificationService})
      : _service = notificationService;

  final NotificationService _service;

  // Preference and forecast changes can arrive together. Finish cancellation
  // and replacement in order so an older operation cannot restore a disabled
  // reminder. Propagate failures to that caller, keeping later edits usable.
  Future<void> _pending = Future.value();

  Future<void> _enqueue(Future<void> Function() change) {
    final result = _pending.then((_) => change());
    _pending = result.catchError((Object _) {});
    return result;
  }

  Future<void> schedulePeriodApproaching(CyclePredictionModel prediction,
          {int daysBefore = 5}) =>
      _scheduleForecast(kNotificationIdPeriodApproaching, 'Your period',
          prediction.predictedStart, daysBefore);

  Future<void> scheduleFertileWindow(CyclePredictionModel prediction,
          {int daysBefore = 3}) =>
      _scheduleForecast(kNotificationIdFertileWindow, 'Your fertile window',
          prediction.fertileWindowStart, daysBefore);

  Future<void> _scheduleForecast(
    int id,
    String subject,
    DateTime date,
    int daysBefore,
  ) async {
    final lead = daysBefore.clamp(0, 7);
    // Subtract calendar dates rather than elapsed hours across DST.
    final trigger = DateTime(date.year, date.month, date.day - lead, 9);
    if (!trigger.isAfter(DateTime.now())) return;
    final when = switch (lead) {
      0 => 'today',
      1 => 'tomorrow',
      _ => 'in about $lead days',
    };
    await _service.scheduleNotification(
      id,
      'Calendar reminder',
      '$subject may start $when.',
      trigger,
    );
  }

  Future<void> scheduleDailyReminder(TimeOfDay time) =>
      _service.scheduleDailyNotification(
        kNotificationIdDailyReminder,
        'Daily check-in',
        'How was your day? Tap to log.',
        time,
      );

  Future<void> rescheduleAll(
    CyclePredictionModel? prediction,
    List<NotificationPreferenceModel> prefs,
  ) {
    final byType = {for (final pref in prefs) pref.type: pref};
    return _enqueue(() async {
      await _cancelManaged();
      final period = byType[kNotificationTypePeriodApproaching];
      final fertile = byType[kNotificationTypeFertileWindow];
      final daily = byType[kNotificationTypeDailyReminder];
      if (prediction != null && period != null && period.enabled) {
        await schedulePeriodApproaching(prediction,
            daysBefore: period.daysBefore ?? 5);
      }
      if (prediction != null && fertile != null && fertile.enabled) {
        await scheduleFertileWindow(prediction,
            daysBefore: fertile.daysBefore ?? 3);
      }
      if (daily != null && daily.enabled) {
        final time = _parseTimeOfDay(daily.timeOfDay);
        if (time != null) await scheduleDailyReminder(time);
      }
    });
  }

  Future<void> cancelAll() => _enqueue(_cancelManaged);

  Future<void> _cancelManaged() async {
    await Future.wait([
      _service.cancelNotification(kNotificationIdPeriodApproaching),
      _service.cancelNotification(kNotificationIdFertileWindow),
      _service.cancelNotification(kNotificationIdDailyReminder),
    ]);
  }

  /// Parses a HH:MM time string into a [TimeOfDay].
  /// Returns null for null or malformed input.
  TimeOfDay? _parseTimeOfDay(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final parts = raw.split(':');
    if (parts.length != 2) return null;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return null;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
    return TimeOfDay(hour: hour, minute: minute);
  }
}
