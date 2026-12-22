import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_sizes.dart';
import '../../../data/models/day_data_model.dart';

/// The same marks appear in the calendar, key, forecast and day summary.
extension CalendarColors on ColorScheme {
  bool get _dark => brightness == Brightness.dark;
  Color get period => _dark ? const Color(0xFFFF91AE) : const Color(0xFFC0365D);
  Color get fertile =>
      _dark ? const Color(0xFF86E4D7) : const Color(0xFF086B65);
  Color get accent => _dark ? AppColors.lutealPredicted : AppColors.primary;
}

enum DayMark {
  recorded('Period logged'),
  predicted('Predicted period'),
  fertile('Likely fertile');

  const DayMark(this.label);
  final String label;

  static DayMark? forDay(DayDataModel? data) {
    if (data?.periodLog != null || (data?.isPeriodStart ?? false)) {
      return recorded;
    }
    if (data?.isPredicted ?? false) return predicted;
    if (data?.isFertile ?? false) return fertile;
    return null;
  }

  Color foreground(ColorScheme colors) => switch (this) {
        recorded => colors.surface,
        predicted => colors.period,
        fertile => colors.fertile,
      };
}

/// A dotted ring still distinguishes estimates from recorded days when
/// the two share the same color or the device uses grayscale.
class DottedRing extends CustomPainter {
  const DottedRing({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 1;
    final dots = (radius * 1.45).round().clamp(8, 32);
    final paint = Paint()..color = color;
    for (var i = 0; i < dots; i++) {
      canvas.drawCircle(
          center + Offset.fromDirection(i * 2 * math.pi / dots, radius),
          1,
          paint);
    }
  }

  @override
  bool shouldRepaint(DottedRing oldDelegate) => oldDelegate.color != color;
}

class DayMarker extends StatelessWidget {
  const DayMarker({
    super.key,
    required this.mark,
    this.size = 32,
    this.child,
    this.joinLeft = false,
    this.joinRight = false,
    this.onOcean = false,
  });

  final DayMark mark;
  final double size;
  final Widget? child;
  final bool joinLeft;
  final bool joinRight;
  final bool onOcean;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const end = Radius.circular(30);
    final decoration = switch (mark) {
      DayMark.recorded =>
        BoxDecoration(shape: BoxShape.circle, color: colors.period),
      DayMark.predicted => null,
      DayMark.fertile => BoxDecoration(
          color:
              onOcean ? const Color(0xFFBAEDE5) : colors.fertile.withAlpha(44),
          borderRadius: BorderRadius.horizontal(
            left: joinLeft ? Radius.zero : end,
            right: joinRight ? Radius.zero : end,
          ),
        ),
    };
    return CustomPaint(
      foregroundPainter: mark == DayMark.predicted
          ? DottedRing(color: onOcean ? const Color(0xFFFFBACA) : colors.period)
          : null,
      child: Container(
        height: size,
        width: mark != DayMark.fertile
            ? size
            : size < 24
                ? size * 1.5
                : double.infinity,
        alignment: Alignment.center,
        decoration: decoration,
        child: child,
      ),
    );
  }
}

class DayCell extends StatelessWidget {
  const DayCell({
    super.key,
    required this.day,
    required this.mark,
    required this.hasSymptoms,
    required this.isToday,
    this.joinLeft = false,
    this.joinRight = false,
    this.onOcean = false,
  });

  final DateTime day;
  final DayMark? mark;
  final bool hasSymptoms;
  final bool isToday;
  final bool joinLeft;
  final bool joinRight;
  final bool onOcean;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textColor = switch (mark) {
      DayMark.fertile when onOcean => const Color(0xFF075850),
      DayMark.predicted when onOcean => Colors.white,
      final value? => value.foreground(colors),
      null when onOcean => isToday ? AppColors.textPrimary : Colors.white,
      null => isToday ? colors.accent : colors.onSurface,
    };
    final number = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text('${day.day}',
          style: TextStyle(
            fontSize: 16,
            height: 1.15,
            shadows: const [],
            fontWeight: isToday
                ? FontWeight.w900
                : mark != null
                    ? FontWeight.w700
                    : FontWeight.w500,
            color: textColor,
          )),
    );
    return Stack(
      alignment: Alignment.center,
      fit: StackFit.expand,
      children: [
        Center(
          child: mark != null
              ? DayMarker(
                  mark: mark!,
                  joinLeft: joinLeft,
                  joinRight: joinRight,
                  onOcean: onOcean,
                  child: number)
              : Container(
                  height: 32,
                  width: 32,
                  alignment: Alignment.center,
                  decoration: onOcean && isToday
                      ? const BoxDecoration(
                          shape: BoxShape.circle, color: Colors.white)
                      : null,
                  child: number,
                ),
        ),
        if (isToday && onOcean && mark != null)
          Center(
              child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                    color: mark == DayMark.fertile
                        ? const Color(0xFF075850)
                        : Colors.white,
                    width: 2)),
          )),
        if (isToday && !onOcean)
          Positioned(
              top: -8,
              child: Icon(Icons.arrow_drop_down_rounded,
                  size: 24, color: colors.accent)),
        if (hasSymptoms)
          Positioned(
              bottom: 0,
              child: SymptomDot(color: onOcean ? Colors.white : colors.accent)),
      ],
    );
  }
}

class SymptomDot extends StatelessWidget {
  const SymptomDot({super.key, required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: AppSizes.symptomDotSize,
      width: AppSizes.symptomDotSize,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
    );
  }
}

class CalendarLegend extends StatelessWidget {
  const CalendarLegend({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget item(Widget mark, String label) => Expanded(
          child: Row(
            children: [
              SizedBox(width: 20, height: 14, child: Center(child: mark)),
              const SizedBox(width: 6),
              Flexible(
                  child: Text(label,
                      style: TextStyle(
                          fontSize: 13, color: colors.onSurfaceVariant))),
            ],
          ),
        );
    return Column(
      children: [
        Row(children: [
          item(const DayMarker(mark: DayMark.recorded, size: 13),
              DayMark.recorded.label),
          item(const DayMarker(mark: DayMark.predicted, size: 13),
              DayMark.predicted.label),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          item(const DayMarker(mark: DayMark.fertile, size: 13),
              DayMark.fertile.label),
          item(SymptomDot(color: colors.accent), 'Symptoms'),
        ]),
      ],
    );
  }
}
