import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sola/data/models/cycle_prediction_model.dart';
import 'package:sola/data/models/notification_preference_model.dart';
import 'package:sola/services/notification/notification_scheduler.dart';
import 'package:sola/services/notification/notification_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const notifications =
      MethodChannel('dexterous.com/flutter/local_notifications');
  const timezone = MethodChannel('flutter_timezone');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  late NotificationService service;
  late NotificationScheduler scheduler;
  late String zone;

  final year = DateTime.now().year + 2;
  // The second Sunday in March begins DST in New York.
  final dst = DateTime(year, 3, 8 + (7 - DateTime(year, 3, 8).weekday) % 7);
  final prediction = CyclePredictionModel(
    predictedStart: DateTime(year, 3, dst.day + 3),
    predictedEnd: DateTime(year, 3, dst.day + 7),
    fertileWindowStart: DateTime(year, 2, 21),
    fertileWindowEnd: DateTime(year, 2, 26),
    confidence: .8,
  );
  NotificationPreferenceModel pref(String type,
          {int? lead, bool enabled = true, String? time}) =>
      NotificationPreferenceModel(
          id: 1,
          type: type,
          enabled: enabled,
          daysBefore: lead,
          timeOfDay: time,
          updatedAt: DateTime.now());
  Iterable<Map<dynamic, dynamic>> scheduled() => calls
      .where((c) => c.method == 'zonedSchedule')
      .map((c) => c.arguments as Map);

  setUp(() {
    calls.clear();
    zone = 'America/New_York';
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    messenger.setMockMethodCallHandler(timezone, (call) async => zone);
    messenger.setMockMethodCallHandler(notifications, (call) async {
      calls.add(call);
      if (call.method == 'initialize') {
        return defaultTargetPlatform == TargetPlatform.android;
      }
      if (call.method.startsWith('request')) return true;
      return null;
    });
    service = NotificationService();
    scheduler = NotificationScheduler(notificationService: service);
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(timezone, null);
    messenger.setMockMethodCallHandler(notifications, null);
  });

  test(
      'Android sends local 9 AM with independent leads across DST, without an exact alarm',
      () async {
    await scheduler.rescheduleAll(prediction, [
      pref(kNotificationTypePeriodApproaching, lead: 5),
      pref(kNotificationTypeFertileWindow, lead: 3),
    ]);
    expect(calls.where((c) => c.method == 'initialize'), hasLength(1));
    expect(calls.where((c) => c.method.startsWith('request')), isEmpty);
    final period = scheduled().first;
    final fertile = scheduled().last;
    expect(period['id'], kNotificationIdPeriodApproaching);
    final date = DateTime(year, 3, dst.day - 2, 9);
    expect(
        period['scheduledDateTime'], date.toIso8601String().split('.').first);
    expect(period['timeZoneName'], zone);
    expect(period['body'], contains('5 days'));
    expect(
        period['platformSpecifics']['scheduleMode'], 'inexactAllowWhileIdle');
    expect(fertile['id'], kNotificationIdFertileWindow);
    expect(fertile['scheduledDateTime'], '$year-02-18T09:00:00');
    expect(fertile['body'], contains('3 days'));
  });

  test('iOS initializes once without permission, requests only on opt-in',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    IOSFlutterLocalNotificationsPlugin.registerWith();
    await Future.wait([service.initialize(), service.initialize()]);
    final init = calls.single;
    expect(init.method, 'initialize');
    for (final key in [
      'requestAlertPermission',
      'requestBadgePermission',
      'requestSoundPermission'
    ]) {
      expect(init.arguments[key], isFalse);
    }
    expect(
        await Future.wait(
            [service.requestPermission(), service.requestPermission()]),
        [true, true]);
    expect(calls.last.method, 'requestPermissions');
    expect(calls, hasLength(2));
    await scheduler.rescheduleAll(prediction, [
      pref(kNotificationTypePeriodApproaching, lead: 1),
      pref(kNotificationTypeFertileWindow, lead: 0),
    ]);
    expect(scheduled().first['body'], contains('tomorrow'));
    expect(scheduled().last['body'], contains('today'));
  });

  test('overlapping refresh and opt-out leave no stale reminders', () async {
    await Future.wait([
      scheduler.rescheduleAll(
          prediction, [pref(kNotificationTypePeriodApproaching)]),
      scheduler.rescheduleAll(prediction,
          [pref(kNotificationTypePeriodApproaching, enabled: false)]),
    ]);
    expect(scheduled(), hasLength(1));
    expect(calls.reversed.take(3).map((c) => c.method), everyElement('cancel'));
    expect(calls.reversed.take(3).map((c) => c.arguments['id']),
        unorderedEquals([1000, 2000, 3000]));
  });

  test(
      'past triggers and invalid times are skipped, daily repeats even without a prediction',
      () async {
    await scheduler
        .rescheduleAll(prediction.copyWith(predictedStart: DateTime(2000)), [
      pref(kNotificationTypePeriodApproaching),
      pref(kNotificationTypeDailyReminder, time: '99:22'),
    ]);
    expect(scheduled(), isEmpty);
    await scheduler.rescheduleAll(null, [
      pref(kNotificationTypeFertileWindow),
      pref(kNotificationTypeDailyReminder, time: '21:30'),
    ]);
    expect(scheduled().single['matchDateTimeComponents'],
        DateTimeComponents.time.index);
    expect(scheduled().single['scheduledDateTime'], endsWith('T21:30:00'));
    zone = 'Asia/Tokyo';
    await scheduler.rescheduleAll(
        null, [pref(kNotificationTypeDailyReminder, time: '21:30')]);
    expect(scheduled().last['timeZoneName'], zone);
  });

  test('Android permission denial does not prompt again on sync', () async {
    messenger.setMockMethodCallHandler(notifications, (call) async {
      calls.add(call);
      if (call.method == 'initialize') return true;
      if (call.method == 'requestNotificationsPermission') return false;
      return null;
    });
    expect(await service.requestPermission(), isFalse);
    await scheduler.rescheduleAll(prediction, []);
    expect(calls.where((c) => c.method.startsWith('request')), hasLength(1));
    expect(scheduled(), isEmpty);
  });
}
