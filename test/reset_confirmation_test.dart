import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sola/data/database/app_database.dart';
import 'package:sola/features/settings/widgets/delete_data_dialog.dart';
import 'package:sola/providers/auth_providers.dart';
import 'package:sola/providers/database_provider.dart';
import 'package:sola/providers/export_providers.dart';
import 'package:sola/services/export/export_service.dart';
import 'package:sola/providers/notification_providers.dart';
import 'package:sola/services/auth/auth_service.dart';
import 'package:sola/services/auth/pin_manager.dart';
import 'package:sola/services/notification/notification_service.dart';
import 'package:sola/services/notification/notification_scheduler.dart';

class _Reports extends Mock implements ExportService {}

class _Pin extends Mock implements PinManager {}

class _Auth extends Mock implements AuthService {}

class _Db extends Mock implements AppDatabase {}

class _Service extends Mock implements NotificationService {}

class _Scheduler extends Mock implements NotificationScheduler {}

void main() {
  testWidgets(
      'reset requires a separate press and a correct PIN before any removal',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final reports = _Reports();
    when(() => reports.eraseLocalReports()).thenAnswer((_) async {});
    final pin = _Pin();
    final auth = _Auth();
    final db = _Db();
    final service = _Service();
    final scheduler = _Scheduler();
    when(() => pin.verifyPin('555555')).thenAnswer((_) async => false);
    when(() => pin.verifyPin('1111')).thenAnswer((_) async => true);
    when(() => service.initialize()).thenAnswer((_) async {});
    when(() => scheduler.cancelAll()).thenAnswer((_) async {});
    when(() => db.eraseForConfirmedReset()).thenAnswer((_) async {});
    when(() => auth.beginReset()).thenAnswer((_) async {});
    when(() => auth.finishReset()).thenAnswer((_) async {});
    when(() => auth.deleteAllData()).thenAnswer((_) async {});
    when(() => auth.isOnboardingComplete()).thenAnswer((_) async => false);
    await tester.pumpWidget(ProviderScope(
        overrides: [
          exportServiceProvider.overrideWithValue(reports),
          pinManagerProvider.overrideWithValue(pin),
          authServiceProvider.overrideWithValue(auth),
          databaseProvider.overrideWithBuild((ref, notifier) => db),
          notificationSchedulerProvider.overrideWithValue(scheduler),
          notificationServiceProvider.overrideWithValue(service),
        ],
        child: MaterialApp(
            home: Scaffold(
                body: Builder(
                    builder: (context) => TextButton(
                          child: const Text('Open'),
                          onPressed: () => showDialog<bool>(
                              context: context,
                              builder: (_) => const DeleteDataDialog()),
                        ))))));
    Future<void> tap(String label) async {
      final button = find.text(label).last;
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    final container = ProviderScope.containerOf(
        tester.element(find.text('Open')),
        listen: false);
    await container.read(databaseProvider.future);
    await tap('Open');
    await tap('Delete All Data');
    for (var i = 0; i < 6; i++) {
      await tap('5');
    }
    verifyNever(() => pin.verifyPin(any()));
    await tap('Delete All Data');
    verify(() => pin.verifyPin('555555')).called(1);
    verifyZeroInteractions(db);
    verifyZeroInteractions(scheduler);
    for (var i = 0; i < 4; i++) {
      await tap('1');
    }
    await tap('Delete All Data');
    verifyInOrder([
      () => pin.verifyPin('1111'),
      () => auth.beginReset(),
      () => auth.deleteAllData(),
      () => auth.finishReset(),
    ]);
    verify(() => reports.eraseLocalReports()).called(1);
    verify(() => db.eraseForConfirmedReset()).called(1);
    verify(() => scheduler.cancelAll()).called(1);
    expect(find.byType(DeleteDataDialog), findsNothing);
  });
}
