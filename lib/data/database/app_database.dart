import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlcipher_flutter_libs/sqlcipher_flutter_libs.dart';
import 'package:sqlite3/open.dart';

import 'migrations/schema_v1.dart';
import 'tables/cycles_table.dart';
import 'tables/daily_notes_table.dart';
import 'tables/notification_preferences_table.dart';
import 'tables/period_logs_table.dart';
import 'tables/settings_table.dart';
import 'tables/symptom_entries_table.dart';
import 'tables/symptoms_table.dart';

part 'app_database.g.dart';

/// SQLCipher-encrypted Drift database for Sola.
///
/// All user data — cycles, period logs, symptoms, notes, settings — is stored
/// inside a single encrypted SQLite file (`sola.db`) in the app's documents
/// directory. The 32-byte AES-256 key is supplied at open time via the static
/// [connect] factory and passed directly to SQLCipher using the raw-key PRAGMA
/// (no PBKDF2 derivation, per Karla Note 4 — saves ~200 ms on cold start).
///
/// Usage:
/// ```dart
/// final key = await encryptionKeyManager.retrieveKey();
/// final db  = await AppDatabase.connect(key!);
/// ```
@DriftDatabase(tables: [
  CyclesTable,
  PeriodLogsTable,
  SymptomsTable,
  SymptomEntriesTable,
  DailyNotesTable,
  SettingsTable,
  NotificationPreferencesTable,
])
class AppDatabase extends _$AppDatabase {
  /// Internal constructor — callers must use [connect].
  AppDatabase(super.executor);

  // ---------------------------------------------------------------------------
  // Schema version & migrations
  // ---------------------------------------------------------------------------

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => SchemaV1.migrate(m, this),
        onUpgrade: (m, from, to) async {
          // Future migration steps will be added here as the schema evolves.
          // Drift calls this when schemaVersion increases. For v1 there is
          // nothing to do on upgrade because onCreate handles the initial state.
        },
        beforeOpen: (details) async {
          // Enable foreign key enforcement on every connection. SQLite/SQLCipher
          // disables FK checks by default; enabling here ensures referential
          // integrity is enforced for the lifetime of this connection.
          await customStatement('PRAGMA foreign_keys = ON;');

          // Enable WAL journaling for better concurrent read performance.
          // WAL mode allows simultaneous reads while a write is in progress.
          await customStatement('PRAGMA journal_mode = WAL;');
        },
      );

  // ---------------------------------------------------------------------------
  // Factory — async because getApplicationDocumentsDirectory() is async
  // ---------------------------------------------------------------------------

  /// Opens (or creates) the encrypted Sola database.
  ///
  /// [encryptionKey] must be exactly 32 bytes — the raw AES-256 key as
  /// returned by [EncryptionKeyManager.retrieveKey]. The bytes are hex-encoded
  /// and passed to SQLCipher via `PRAGMA key = "x'<hex>'"` (raw key mode,
  /// no PBKDF2 key derivation).
  ///
  /// The database is opened on a background isolate via
  /// [NativeDatabase.createInBackground] so the main thread is never blocked
  /// by I/O or encryption overhead.
  ///
  /// Throws [ArgumentError] if [encryptionKey] is not exactly 32 bytes.
  static Future<AppDatabase> connect(Uint8List encryptionKey) async {
    if (encryptionKey.length != 32) {
      throw ArgumentError(
        'encryptionKey must be exactly 32 bytes, got ${encryptionKey.length}.',
      );
    }

    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/sola.db');

    // Convert the raw key bytes to a 64-char lowercase hex string.
    // This is the format SQLCipher expects for the raw-key PRAGMA.
    final hexKey = _bytesToHex(encryptionKey);

    // Older Android versions may need the platform channel on the main
    // isolate to load the native library before Drift starts its worker.
    await applyWorkaroundToOpenSqlCipherOnOldAndroidVersions();
    final database = AppDatabase(
      NativeDatabase.createInBackground(
        file,
        isolateSetup: () {
          // sqlite3 resolves native libraries per isolate. On iOS the
          // SQLCipher pod provides these symbols directly.
          open.overrideFor(OperatingSystem.android, openCipherOnAndroid);
        },
        setup: (db) {
          // Ordinary SQLite silently ignores PRAGMA key. Verify the loaded
          // engine before any user data or schema can be written.
          final version = db.select('PRAGMA cipher_version;');
          if (version.isEmpty ||
              (version.first.values.first as String? ?? '').isEmpty) {
            throw StateError(
                'SQLCipher is unavailable. Database access refused.');
          }
          db.execute("PRAGMA key = \"x'$hexKey'\";");
        },
      ),
    );

    // Force Drift's lazy connection and schema check before publishing a
    // ready database to providers. Never replace an unreadable database.
    try {
      await database.customSelect('SELECT 1').getSingle();
      return database;
    } catch (_) {
      await database.close();
      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  /// Closes the database and releases all resources.
  ///
  /// After this call the database must not be used again. Create a new
  /// instance via [connect] if access is required again (e.g. after the user
  /// rotates their encryption key during a data-delete flow).
  @override
  Future<void> close() => _closing ??= super.close();
  Future<void>? _closing;

  /// Never open a locked database just to remove it.
  Future<void> eraseForConfirmedReset() async {
    await close();
    await eraseClosedDatabaseFiles();
  }

  /// Only after a verified full reset, with no live SQLite worker.
  static Future<void> eraseClosedDatabaseFiles() async {
    final dir = await getApplicationDocumentsDirectory();
    for (final suffix in const ['-shm', '-wal', '-journal', '']) {
      final file = File('${dir.path}/sola.db$suffix');
      if (await file.exists()) await file.delete();
    }
  }

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  /// Converts [bytes] to a lowercase hexadecimal string.
  ///
  /// Each byte is rendered as exactly two hex characters, left-padded with
  /// a zero if necessary. The output length is always `bytes.length * 2`.
  static String _bytesToHex(Uint8List bytes) {
    final buffer = StringBuffer();
    for (final byte in bytes) {
      buffer.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }
}
