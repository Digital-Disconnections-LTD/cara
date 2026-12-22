import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_sizes.dart';

Color settingsAccent(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppColors.lutealPredicted
        : AppColors.primary;

/// A titled group container for settings rows.
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.title,
    required this.children,
  });

  /// Section heading displayed above the tile group (e.g., 'Cycle').
  final String title;

  /// List of widgets — typically [SettingsTile] instances — displayed inside
  /// the section card.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface.withAlpha(248),
      borderRadius: BorderRadius.circular(22),
      shadowColor: AppColors.darkBackground.withAlpha(85),
      elevation: 2,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Semantics(
                header: true,
                child: Text(title, style: theme.textTheme.titleLarge)),
          ),
          ..._buildDividedChildren(children),
        ],
      ),
    );
  }

  /// Inserts a 1 dp [Divider] between every consecutive pair of children.
  static List<Widget> _buildDividedChildren(List<Widget> items) {
    if (items.isEmpty) return [];
    final result = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      result.add(items[i]);
      if (i < items.length - 1) {
        result.add(const Divider(
          height: 1,
          thickness: 1,
          indent: AppSizes.pagePadding,
          endIndent: 0,
        ));
      }
    }
    return result;
  }
}
