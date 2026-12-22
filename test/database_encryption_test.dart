import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sola/data/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a confirmed reset releases the database and removes only Cara files',
      () async {
    final temporary = await Directory.systemTemp.createTemp('cara-reset-test-');
    addTearDown(() => temporary.delete(recursive: true));
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(paths, (call) async => temporary.path);
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
    final main = File('${temporary.path}/sola.db');
    final db = AppDatabase(NativeDatabase(main));
    await db.customSelect('SELECT 1').getSingle();
    final unrelated = File('${main.path}.export');
    await unrelated.writeAsString('unrelated');
    await db.eraseForConfirmedReset();
    await db.close();
    expect(temporary.listSync().map((file) => file.path), [unrelated.path]);
    final fresh = AppDatabase(NativeDatabase(main));
    addTearDown(fresh.close);
    expect(await fresh.select(fresh.cyclesTable).get(), isEmpty);
    expect(await fresh.select(fresh.notificationPreferencesTable).get(),
        hasLength(3));
  });

  test(
      'production connection refuses an unencrypted SQLite engine before migration',
      () async {
    final engine = sqlite3.openInMemory();
    final hasCipher = engine.select('PRAGMA cipher_version').isNotEmpty;
    engine.dispose();

    final temporary = await Directory.systemTemp.createTemp('cara-db-test-');
    addTearDown(() => temporary.delete(recursive: true));
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(paths, (call) async => temporary.path);
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));

    final key = Uint8List(32);
    final file = File('${temporary.path}/sola.db');
    if (hasCipher) {
      final db = await AppDatabase.connect(key);
      await db.close();
      expect(file.lengthSync(), greaterThan(0));
      final reopened = await AppDatabase.connect(key);
      expect(await reopened.select(reopened.settingsTable).get(), isNotEmpty);
      await reopened.close();
    } else {
      await expectLater(
        AppDatabase.connect(key),
        throwsA(predicate(
            (e) => e.toString().contains('SQLCipher is unavailable'))),
      );
      expect(!file.existsSync() || file.lengthSync() == 0, isTrue);
    }
  });
}
