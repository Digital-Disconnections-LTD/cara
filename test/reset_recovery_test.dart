import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sola/providers/auth_providers.dart';
import 'package:sola/providers/database_provider.dart';
import 'package:sola/providers/local_reset_provider.dart';
import 'package:sola/providers/notification_providers.dart';
import 'package:sola/services/notification/notification_scheduler.dart';

class _Scheduler extends Mock implements NotificationScheduler {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
      'cold reset stays locked across failures, cleans owned data and reports, then allows fresh setup',
      () async {
    final temp = await Directory.systemTemp.createTemp('cara-local-reset-');
    addTearDown(() => temp.delete(recursive: true));
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(paths, (call) async => temp.path);
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
    final storage = <String, String>{};
    FlutterSecureStorage.setMockInitialValues(storage);
    final scheduler = _Scheduler();
    var failing = true;
    when(() => scheduler.cancelAll()).thenAnswer((_) async {
      if (failing) throw StateError('notifications unavailable');
    });
    ProviderContainer session() => ProviderContainer(overrides: [
          notificationSchedulerProvider.overrideWithValue(scheduler),
        ]);
    final first = session();
    final auth = first.read(authServiceProvider);
    await auth.setupPin('1234');
    await first.read(pinManagerProvider).configureDuressPin('1234', '987654');
    auth.lockApp();
    await Directory('${temp.path}/share_plus').create();
    final files = [
      'sola.db',
      'sola.db-shm',
      'sola.db-wal',
      'sola.db-journal',
      'sola-export-2026-06-06.csv',
      'sola-report-2026-06-06.pdf',
      'share_plus/sola-report-2026-06-06.pdf'
    ];
    for (final path in [...files, 'other.csv', 'sola-report-not-a-date.pdf']) {
      await File('${temp.path}/$path').writeAsString('test');
    }
    final reset = first.read(localResetProvider);
    await reset.resumeIfNeeded();
    expect(File('${temp.path}/sola.db').existsSync(), isTrue);
    expect(first.exists(databaseProvider), isFalse);
    await expectLater(reset.afterVerification(), throwsStateError);
    expect(await auth.isResetPending(), isTrue);
    expect(await first.read(encryptionKeyManagerProvider).hasKey(), isFalse);
    expect(await first.read(pinManagerProvider).hasPin(), isFalse);
    expect(first.exists(databaseProvider), isFalse);
    first.dispose();
    failing = false;
    final second = session();
    addTearDown(second.dispose);
    await second.read(localResetProvider).resumeIfNeeded();
    expect(storage, isEmpty);
    expect(second.exists(databaseProvider), isFalse);
    for (final path in files) {
      expect(File('${temp.path}/$path').existsSync(), isFalse, reason: path);
    }
    for (final path in ['other.csv', 'sola-report-not-a-date.pdf']) {
      expect(File('${temp.path}/$path').existsSync(), isTrue);
    }
    final fresh = second.read(authServiceProvider);
    expect(await fresh.isOnboardingComplete(), isFalse);
    await fresh.setupPin('4321');
    await second.read(localResetProvider).resumeIfNeeded();
    expect(await fresh.authenticateWithPin('4321'), isTrue);
    verify(() => scheduler.cancelAll()).called(2);
  });
}
