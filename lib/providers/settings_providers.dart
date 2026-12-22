import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'database_provider.dart';

// ---------------------------------------------------------------------------
// Settings key constants
// ---------------------------------------------------------------------------

const String kSettingDefaultCycleLength = 'default_cycle_length';
const String kSettingDefaultPeriodLength = 'default_period_length';
const String kSettingAutoLockTimeout = 'auto_lock_timeout';

// ---------------------------------------------------------------------------
// Stream of all relevant settings
// ---------------------------------------------------------------------------

/// Both cycle sliders affect the calendar. Watch the settings together
/// so a period-length-only edit also refreshes the estimated dates.
final settingsProvider = StreamProvider<Map<String, String>>((ref) {
  final db = ref.watch(databaseProvider).requireValue;
  return (db.select(db.settingsTable)
        ..where((t) => t.key.isIn([
              kSettingDefaultCycleLength,
              kSettingDefaultPeriodLength,
              kSettingAutoLockTimeout,
            ])))
      .watch()
      .map((rows) => {
            kSettingDefaultCycleLength: '28',
            kSettingDefaultPeriodLength: '5',
            kSettingAutoLockTimeout: '30',
            for (final row in rows) row.key: row.value,
          });
});

// ---------------------------------------------------------------------------
// Derived providers
// ---------------------------------------------------------------------------

/// Default cycle length in days. Falls back to 28 if not yet persisted.
final defaultCycleLengthProvider = Provider<int>((ref) {
  // AsyncValue.value returns T? (null when loading or error) in Riverpod 3.
  final settings = ref.watch(settingsProvider).value;
  return int.tryParse(settings?[kSettingDefaultCycleLength] ?? '') ?? 28;
});

/// Default period length in days. Falls back to 5 if not yet persisted.
final defaultPeriodLengthProvider = Provider<int>((ref) {
  final settings = ref.watch(settingsProvider).value;
  return int.tryParse(settings?[kSettingDefaultPeriodLength] ?? '') ?? 5;
});

/// Auto-lock timeout in seconds. Falls back to 30 if not yet persisted.
final autoLockTimeoutProvider = Provider<int>((ref) {
  final settings = ref.watch(settingsProvider).value;
  return int.tryParse(settings?[kSettingAutoLockTimeout] ?? '') ?? 30;
});
