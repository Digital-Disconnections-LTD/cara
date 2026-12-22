import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'insight_card.dart';

typedef DayGroup = ({String label, Color color, int? current, int? previous});

/// Values share a zero baseline. Each pair has a text equivalent to preserve
/// both the order and the missing-value distinction for screen readers.
class DayChart extends StatelessWidget {
  const DayChart({super.key, required this.groups, this.paired = false});
  final List<DayGroup> groups;
  final bool paired;

  @override
  Widget build(BuildContext context) {
    final maximum = groups
        .expand((g) => [g.current, g.previous])
        .whereType<int>()
        .fold(1, math.max);
    final text = Theme.of(context).textTheme;
    final ink = Theme.of(context).colorScheme.onSurfaceVariant;
    final number = text.titleSmall!.copyWith(fontSize: 12, height: 1.3);
    final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final label = text.bodySmall!.copyWith(color: ink);
    const height = 102.0;
    final colors = Theme.of(context).colorScheme;

    Widget bar(Color color, int? n, {bool muted = false}) => Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text(n?.toString() ?? '–',
                style: muted ? number.copyWith(color: ink) : number),
            const SizedBox(height: 4),
            Container(
              height: height * (n ?? 0) / maximum,
              width: paired ? 13 : 24,
              decoration: BoxDecoration(
                color: muted ? color.withAlpha(95) : color,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(7)),
              ),
            ),
          ],
        );
    String value(int? n) => n == null ? 'unknown' : days(n);

    return LayoutBuilder(builder: (context, constraints) {
      final minWidth = (paired ? 60.0 : 45.0) * scale * groups.length;
      final width = math.max(constraints.maxWidth, minWidth);
      final groupWidth = width / groups.length;
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: width,
          child: Column(children: [
            Stack(alignment: Alignment.bottomCenter, children: [
              SizedBox(
                  height: height,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: List.generate(
                        4,
                        (i) => Divider(
                              height: 1,
                              color:
                                  colors.onSurface.withAlpha(i == 3 ? 55 : 20),
                            )),
                  )),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (final group in groups)
                  Semantics(
                    excludeSemantics: true,
                    label: paired
                        ? '${group.label}, last cycle ${value(group.previous)}, current cycle ${value(group.current)}'
                        : '${group.label}, ${value(group.current)}',
                    child: SizedBox(
                        width: groupWidth,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            if (paired) ...[
                              bar(group.color, group.previous, muted: true),
                              SizedBox(width: 7 * scale),
                            ],
                            bar(group.color, group.current),
                          ],
                        )),
                  ),
              ]),
            ]),
            const SizedBox(height: 6),
            ExcludeSemantics(
                child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final group in groups)
                  SizedBox(
                      width: groupWidth,
                      child: Text(group.label,
                          textAlign: TextAlign.center, style: label)),
              ],
            )),
          ]),
        ),
      );
    });
  }
}
