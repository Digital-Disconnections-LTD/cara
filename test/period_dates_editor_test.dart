import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sola/core/enums/flow_intensity.dart';
import 'package:sola/core/extensions/date_extensions.dart';
import 'package:sola/data/models/day_data_model.dart';
import 'package:sola/features/calendar/widgets/period_dates_editor.dart';
import 'package:sola/providers/calendar_providers.dart';
import 'package:sola/providers/cycle_providers.dart';
import 'package:sola/services/cycle/cycle_detection_service.dart';

class _Service extends Mock implements CycleDetectionService {}

void main() {
  test('review groups consecutive selections without filling gaps', () {
    expect(
        periodDateSummary({
          DateTime(2024, 3, 11),
          DateTime(2024, 3, 10),
          DateTime(2024, 3, 9),
          DateTime(2024, 3, 13)
        }),
        'Mar 9–11, 2024\nMar 13, 2024');
  });

  testWidgets('date edits are staged until review and persist as one change',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final removed = DateTime(2024, 2, 1);
    final added = DateTime(2024, 2, 3);
    final service = _Service();
    when(() => service.editPeriodDates(
        added: {added},
        removed: {removed},
        flow: FlowIntensity.light)).thenAnswer((_) async {});
    await tester.pumpWidget(ProviderScope(
        overrides: [
          cycleDetectionServiceProvider.overrideWithValue(service),
          predictionProvider.overrideWith((ref) => null),
          monthDataCacheProvider.overrideWith((ref, month) async => {
                for (final date in [removed, added])
                  if (date.monthKey == month.monthKey)
                    date: DayDataModel(
                        date: date, isPeriodStart: date == removed),
              }),
        ],
        child: MaterialApp(
            home: Scaffold(
                body: Builder(
                    builder: (context) => TextButton(
                        onPressed: () =>
                            showPeriodDatesEditor(context, removed),
                        child: const Text('Edit')))))));
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('Edit');
    await tap('1');
    await tap('3');
    await tap('Save');
    expect(find.textContaining('Feb 1, 2024'), findsOneWidget);
    await tap('Go back');
    verifyZeroInteractions(service);
    await tap('Save');
    await tap('Light');
    await tap('Save changes');
    verify(() => service.editPeriodDates(
        added: {added},
        removed: {removed},
        flow: FlowIntensity.light)).called(1);
    expect(find.text('Edit'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
