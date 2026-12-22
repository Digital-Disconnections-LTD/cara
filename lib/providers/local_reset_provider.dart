import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/database/app_database.dart';
import 'auth_providers.dart';
import 'database_provider.dart';
import 'cycle_providers.dart';
import 'period_action_providers.dart';
import 'settings_providers.dart';
import 'export_providers.dart';
import 'notification_providers.dart';

/// Replacing the root scope disposes navigation history, forecasts, editors,
/// selection, and every other in-memory provider from the previous session.
final restartSessionProvider = Provider<void Function()>((ref) => () {});

final localResetProvider = Provider<LocalReset>(LocalReset.new);

class LocalReset {
  LocalReset(this._ref);
  final Ref _ref;
  Future<void>? _running;

  /// Only call after verifying a configured duress PIN on the lock screen
  /// or confirming Delete all data with a verified regular PIN.
  Future<void> afterVerification() async {
    final auth = _ref.read(authServiceProvider);
    final restart = _ref.read(restartSessionProvider);
    await auth.beginReset();
    try {
      await _erase();
    } catch (_) {
      // Keep the persisted marker. The fresh scope will retry before routing.
      restart();
      rethrow;
    }
    if (!_ref.mounted) return;
    _ref.read(authStateProvider.notifier).resetAfterDeletion();
    restart();
  }

  Future<void> resumeIfNeeded() async {
    if (await _ref.read(authServiceProvider).isResetPending()) await _erase();
  }

  Future<void> _erase() =>
      _running ??= _perform().whenComplete(() => _running = null);

  Future<void> _perform() async {
    final auth = _ref.read(authServiceProvider);
    final scheduler = _ref.read(notificationSchedulerProvider);
    final reports = _ref.read(exportServiceProvider);
    final hadConnection = _ref.exists(databaseProvider);
    Future<void> removeDatabase() async {
      AppDatabase? db;
      if (hadConnection) {
        try {
          db = await _ref.read(databaseProvider.future);
        } catch (_) {
          // Failed opens close their worker before publishing the error.
        }
      }
      if (db == null) {
        await AppDatabase.eraseClosedDatabaseFiles();
      } else {
        // A paused Riverpod stream can keep Drift waiting for its close
        // event indefinitely after navigation to the lock screen.
        _ref.invalidate(currentCycleProvider);
        _ref.invalidate(activePeriodStartProvider);
        _ref.invalidate(settingsProvider);
        _ref.invalidate(databaseProvider);
        await db.eraseForConfirmedReset();
      }
    }

    // Failure of an independent operation (e.g. notification service) cannot
    // prevent key revocation. Clear the marker only once all have succeeded.
    await Future.wait([
      removeDatabase(),
      auth.deleteAllData(),
      reports.eraseLocalReports(),
      scheduler.cancelAll(),
    ]);
    await auth.finishReset();
  }
}
