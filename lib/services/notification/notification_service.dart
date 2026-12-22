import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

const String kNotificationChannelId = 'sola_reminders';
const String kNotificationChannelName = 'Cara reminders';
const _channelDescription = 'Reminders you turn on in Cara.';

typedef NotificationTapCallback = void Function(String? payload);

/// Local OS notifications. Neither initialization nor scheduling prompts for
/// permission. Only call [requestPermission] in response to an explicit opt-in.
class NotificationService {
  NotificationService({NotificationTapCallback? onNotificationTap})
      : _onNotificationTap = onNotificationTap;

  final _plugin = FlutterLocalNotificationsPlugin();
  final NotificationTapCallback? _onNotificationTap;
  Future<void>? _initialization;
  Future<bool>? _permission;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      kNotificationChannelId,
      kNotificationChannelName,
      channelDescription: _channelDescription,
      visibility: NotificationVisibility.private,
    ),
    iOS: DarwinNotificationDetails(presentBadge: false),
  );

  Future<void> initialize() => _initialization ??= _initialize();

  Future<void> _initialize() async {
    try {
      tz.initializeTimeZones();
      // iOS returns false when no permission flags are requested. Permission
      // status is determined by the separate, user-initiated request below.
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: IOSInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: (response) =>
            _onNotificationTap?.call(response.payload),
      );
      // Reuse the existing channel ID so OS-level notification choices survive
      // the change in display name.
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(
            const AndroidNotificationChannel(
              kNotificationChannelId,
              kNotificationChannelName,
              description: _channelDescription,
            ),
          );
    } catch (_) {
      _initialization = null;
      rethrow;
    }
  }

  Future<bool> requestPermission() => _permission ??=
      _requestPermission().whenComplete(() => _permission = null);

  Future<bool> _requestPermission() async {
    await initialize();
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) {
      return await android.requestNotificationsPermission() ?? false;
    }
    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    return await ios?.requestPermissions(alert: true, sound: true) ?? false;
  }

  Future<void> scheduleNotification(
    int id,
    String title,
    String body,
    DateTime scheduledDate,
  ) =>
      _schedule(id, title, body, scheduledDate);

  Future<void> scheduleDailyNotification(
    int id,
    String title,
    String body,
    TimeOfDay time,
  ) {
    final now = DateTime.now();
    var next = DateTime(now.year, now.month, now.day, time.hour, time.minute);
    if (!next.isAfter(now)) {
      next = DateTime(now.year, now.month, now.day + 1, time.hour, time.minute);
    }
    return _schedule(id, title, body, next, daily: true);
  }

  Future<void> _schedule(
    int id,
    String title,
    String body,
    DateTime date, {
    bool daily = false,
  }) async {
    await initialize();
    // Read the current zone for every replacement, including after travel.
    // Supply the actual zone name for recurring reminders across DST.
    final zone = await FlutterTimezone.getLocalTimezone();
    late final tz.TZDateTime trigger;
    try {
      final location = tz.getLocation(zone.identifier);
      trigger = tz.TZDateTime(
          location, date.year, date.month, date.day, date.hour, date.minute);
    } on tz.LocationNotFoundException {
      // Some devices return a fixed GMT offset instead of an IANA identifier.
      trigger = tz.TZDateTime.from(date, tz.UTC);
    }
    if (!daily && !trigger.isAfter(DateTime.now())) return;
    await _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: trigger,
      notificationDetails: _details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: daily ? DateTimeComponents.time : null,
      payload: 'calendar',
    );
  }

  Future<void> cancelNotification(int id) async {
    await initialize();
    await _plugin.cancel(id: id);
  }

  Future<void> cancelAllNotifications() async {
    await initialize();
    await _plugin.cancelAll();
  }
}
