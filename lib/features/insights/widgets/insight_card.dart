import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/date_utils.dart';

Color chartPlum(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppColors.lutealPredicted
        : AppColors.primary;

String days(int count) => count == 1 ? '1 day' : '$count days';

String dateSpan(DateTime start, DateTime end) {
  final first = SolaDateUtils.formatShort(start);
  if (DateUtils.isSameDay(start, end)) return first;
  return '$first–${start.month == end.month && start.year == end.year ? end.day : SolaDateUtils.formatShort(end)}';
}

class InsightCard extends StatelessWidget {
  const InsightCard(this.title,
      {super.key, this.subtitle, this.trailing, this.child});

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withAlpha(248),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
              color: AppColors.darkBackground.withAlpha(32),
              blurRadius: 16,
              offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                  header: true,
                  child: Text(title, style: theme.textTheme.titleLarge)),
              if (trailing != null) trailing!,
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(subtitle!,
                style: theme.textTheme.bodyMedium!.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                )),
          ],
          if (child != null) ...[const SizedBox(height: 16), child!],
        ],
      ),
    );
  }
}
