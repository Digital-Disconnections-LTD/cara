import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sola/core/theme/sola_dark_theme.dart';
import 'package:sola/core/theme/sola_theme.dart';
import 'package:sola/data/database/app_database.dart';
import 'package:sola/data/database/daos/notification_dao.dart';
import 'package:sola/data/models/notification_preference_model.dart';
import 'package:sola/features/settings/widgets/reminders_section.dart';
import 'package:sola/providers/database_provider.dart';
import 'package:sola/providers/notification_providers.dart';
import 'package:sola/services/notification/notification_service.dart';

class _Service extends Mock implements NotificationService {}

class _Dao extends Mock implements NotificationDao {}

void main() {
  test('fresh reminders are off, lead days persist independently across edits',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final dao = NotificationDao(db);
    final prefs = await dao.getPreferences();
    expect(prefs.every((p) => !p.enabled), isTrue);
    expect({for (final p in prefs) p.type: p.daysBefore},
        {'period_approaching': 5, 'fertile_window': 3, 'daily_reminder': null});
    await dao.updatePreference('period_approaching',
        const NotificationPreferencesTableCompanion(daysBefore: Value(0)));
    await dao.updatePreference('period_approaching',
        const NotificationPreferencesTableCompanion(enabled: Value(1)));
    await dao.updatePreference('fertile_window',
        const NotificationPreferencesTableCompanion(daysBefore: Value(7)));
    final saved = {
      for (final p in await NotificationDao(db).getPreferences()) p.type: p
    };
    expect(saved['period_approaching']!.enabled, isTrue);
    expect(saved['period_approaching']!.daysBefore, 0);
    expect(saved['fertile_window']!.enabled, isFalse);
    expect(saved['fertile_window']!.daysBefore, 7);
    expect(saved['daily_reminder']!.timeOfDay, '21:00');
    await expectLater(
        dao.updatePreference('missing',
            const NotificationPreferencesTableCompanion(enabled: Value(1))),
        throwsStateError);
  });

  setUpAll(() =>
      registerFallbackValue(const NotificationPreferencesTableCompanion()));

  late _Service service;
  late _Dao dao;
  late Map<String, NotificationPreferenceModel> prefs;
  setUp(() {
    service = _Service();
    dao = _Dao();
    NotificationPreferenceModel pref(int id, String type,
            {int? days, String? time}) =>
        NotificationPreferenceModel(
            id: id,
            type: type,
            enabled: false,
            daysBefore: days,
            timeOfDay: time,
            updatedAt: DateTime(2026));
    prefs = {
      'period_approaching': pref(1, 'period_approaching', days: 5),
      'fertile_window': pref(2, 'fertile_window', days: 3),
      'daily_reminder': pref(3, 'daily_reminder', time: '21:00'),
    };
    when(() => service.initialize()).thenAnswer((_) async {});
    when(() => service.requestPermission()).thenAnswer((_) async => true);
    when(() => dao.updatePreference(any(), any())).thenAnswer((call) async {
      final type = call.positionalArguments.first as String;
      final change = call.positionalArguments.last
          as NotificationPreferencesTableCompanion;
      final old = prefs[type]!;
      prefs[type] = old.copyWith(
        enabled:
            change.enabled.present ? change.enabled.value == 1 : old.enabled,
        daysBefore: change.daysBefore.present
            ? change.daysBefore.value
            : old.daysBefore,
        timeOfDay:
            change.timeOfDay.present ? change.timeOfDay.value : old.timeOfDay,
      );
    });
  });

  Future<void> pump(WidgetTester tester,
      {bool compact = false, bool failSync = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize =
        compact ? const Size(320, 568) : const Size(390, 844);
    addTearDown(tester.view.reset);
    var attempts = 0;
    await tester.pumpWidget(ProviderScope(
        overrides: [
          notificationServiceProvider.overrideWithValue(service),
          notificationDaoProvider.overrideWithValue(dao),
          notificationPrefsProvider
              .overrideWith((_) async => prefs.values.toList()),
          notificationSyncProvider.overrideWith((_) async {
            if (failSync && attempts++ == 0) {
              throw StateError('Scheduling failed');
            }
          }),
        ],
        retry: (_, __) => null,
        child: MaterialApp(
          theme: compact ? solaDarkTheme() : solaLightTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(compact ? 2 : 1)),
            child: child!,
          ),
          home: Scaffold(
              body: ListView(
                  padding: const EdgeInsets.all(16),
                  children: const [RemindersSection()])),
        )));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'timing edits never grant consent and enabling keeps the selected lead',
      (tester) async {
    await pump(tester);
    expect(find.text('5 days before'), findsOneWidget);
    expect(find.text('3 days before'), findsOneWidget);
    expect(find.textContaining('lock screen'), findsOneWidget);
    await tap(tester, find.text('5 days before'));
    await tap(tester, find.text('1 day before'));
    expect(find.text('1 day before'), findsOneWidget);
    expect(prefs['period_approaching']!.enabled, isFalse);
    verifyNever(() => service.requestPermission());
    await tap(tester, find.byType(Switch).first);
    expect(prefs['period_approaching']!.enabled, isTrue);
    expect(prefs['period_approaching']!.daysBefore, 1);
    await tap(tester, find.byType(Switch).first);
    expect(prefs['period_approaching']!.enabled, isFalse);
    verify(() => service.initialize()).called(1);
    verify(() => service.requestPermission()).called(1);
  });

  testWidgets('denial leaves the fertile reminder disabled', (tester) async {
    when(() => service.requestPermission()).thenAnswer((_) async => false);
    await pump(tester);
    await tap(tester, find.byType(Switch).at(1));
    expect(find.textContaining('Allow notifications'), findsOneWidget);
    verifyNever(() => dao.updatePreference(any(), any()));
    expect(tester.widget<Switch>(find.byType(Switch).at(1)).value, isFalse);
  });

  testWidgets('failed schedule can be retried without requesting permission',
      (tester) async {
    await pump(tester, failSync: true);
    await tap(tester, find.text('Retry'));
    expect(find.textContaining('Couldn’t update reminders'), findsNothing);
    verifyNever(() => service.requestPermission());
  });

  testWidgets(
      'compact dark layout keeps same-day and daily time options accessible',
      (tester) async {
    await pump(tester, compact: true);
    await tap(tester, find.text('Fertile window'));
    await tap(tester, find.text('On the estimated start date'));
    expect(prefs['fertile_window']!.daysBefore, 0);
    await tap(tester, find.text('Daily log reminder'));
    expect(find.byType(TimePickerDialog), findsOneWidget);
    verifyNever(() => service.requestPermission());
    expect(tester.takeException(), isNull);
  });
}
