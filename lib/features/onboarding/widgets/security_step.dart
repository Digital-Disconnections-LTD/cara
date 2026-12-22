import 'package:flutter/material.dart';

import '../../shared/widgets/ocean_background/ocean_background.dart';

/// Shared progress and readable card for the three security choices.
class SecurityStep extends StatelessWidget {
  const SecurityStep({
    super.key,
    required this.step,
    required this.icon,
    required this.title,
    required this.children,
    this.onBack,
  });

  final int step;
  final IconData icon;
  final String title;
  final List<Widget> children;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return OceanBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: Material(
                  color: colors.surface.withAlpha(247),
                  borderRadius: BorderRadius.circular(28),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: [
                          if (onBack != null)
                            IconButton(
                              onPressed: onBack,
                              tooltip: 'Back',
                              icon: const Icon(Icons.arrow_back_rounded),
                            ),
                          Expanded(
                              child: Text('Security · $step of 3',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                      color: colors.primary,
                                      fontWeight: FontWeight.w700))),
                          for (var i = 1; i <= 3; i++)
                            Container(
                              width: 22,
                              height: 5,
                              margin: const EdgeInsets.only(left: 4),
                              decoration: BoxDecoration(
                                color: i <= step
                                    ? colors.primary
                                    : colors.outlineVariant,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                        ]),
                        const SizedBox(height: 18),
                        Center(
                            child: CircleAvatar(
                          radius: step == 1 ? 23 : 32,
                          backgroundColor: colors.primary.withAlpha(24),
                          child: Icon(icon,
                              size: step == 1 ? 26 : 34, color: colors.primary),
                        )),
                        const SizedBox(height: 14),
                        Semantics(
                            header: true,
                            child: Text(
                              title,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            )),
                        const SizedBox(height: 12),
                        DefaultTextStyle.merge(
                          style: theme.textTheme.bodyLarge?.copyWith(
                              color: colors.onSurfaceVariant, height: 1.4),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: children),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
