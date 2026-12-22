import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_colors.dart';
import '../../shared/widgets/sola_scaffold.dart';
import '../widgets/cycle_calendar.dart';
import '../widgets/period_action.dart';
import '../widgets/phase_badge.dart';

/// The shell paints the ocean. Shade the sky behind the white type even when
/// the time-of-day palette and device brightness don't match.
class CalendarScreen extends StatelessWidget {
  const CalendarScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    final compact = MediaQuery.sizeOf(context).width < 360;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0, .27, .4],
            colors: [
              AppColors.darkBackground.withAlpha(104),
              AppColors.darkBackground.withAlpha(145),
              Colors.transparent,
            ],
          ),
        ),
        child: SolaScaffold(
          padding: EdgeInsets.zero,
          child: SingleChildScrollView(
            padding:
                EdgeInsets.fromLTRB(compact ? 8 : 16, 4, compact ? 8 : 16, 20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: Column(
                  children: [
                    const PhaseBadge(),
                    const SizedBox(height: 16),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 210),
                      child: const PeriodAction(),
                    ),
                    const SizedBox(height: 20),
                    Container(
                      padding:
                          EdgeInsets.symmetric(horizontal: compact ? 6 : 10),
                      decoration: BoxDecoration(
                        color: surface.withAlpha(246),
                        borderRadius: BorderRadius.circular(28),
                        boxShadow: const [
                          BoxShadow(
                              color: Color(0x240F0A27),
                              offset: Offset(0, 6),
                              blurRadius: 24),
                        ],
                      ),
                      child: const CycleCalendar(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
