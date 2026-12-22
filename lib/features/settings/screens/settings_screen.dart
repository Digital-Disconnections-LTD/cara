import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_sizes.dart';
import '../../../core/constants/app_typography.dart';

import '../../../navigation/route_names.dart';
import '../../../providers/auth_providers.dart';
import '../../../services/auth/auth_service.dart';
import '../../../providers/database_provider.dart';
import '../../../providers/settings_providers.dart';
import '../../shared/widgets/sola_scaffold.dart';
import '../widgets/coffee_support.dart';
import '../widgets/delete_data_dialog.dart';
import '../widgets/duress_pin_tile.dart';
import '../widgets/reminders_section.dart';
import '../widgets/export_section.dart';
import '../widgets/pin_change_dialog.dart';
import '../widgets/settings_section.dart';
import '../widgets/settings_tile.dart';

/// Settings tab screen.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(settingsProvider);
    final authService = ref.read(authServiceProvider);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: DecoratedBox(
        decoration: BoxDecoration(
            gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.darkBackground.withAlpha(130), Colors.transparent],
          stops: const [0, .35],
        )),
        child: SolaScaffold(
          padding: EdgeInsets.zero,
          child: Center(
              child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 572),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                Center(
                    child: Semantics(
                        header: true,
                        child: Text('Settings',
                            style: Theme.of(context)
                                .textTheme
                                .headlineMedium!
                                .copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold)))),
                const SizedBox(height: 12),
                settingsAsync.when(
                  data: (settings) =>
                      _CycleSection(settings: settings, ref: ref),
                  loading: () =>
                      const _SectionSkeleton(title: 'Cycle', rows: 2),
                  error: (_, __) => const SizedBox.shrink(),
                ),
                const SizedBox(height: 12),
                const RemindersSection(),
                const SizedBox(height: 12),
                _SecuritySection(authService: authService),
                const SizedBox(height: 12),
                const _DataSection(),
                const SizedBox(height: 12),
                const CoffeeSupport(),
                const SizedBox(height: 12),
                const _AboutSection(),
              ],
            ),
          )),
        ),
      ),
    );
  }
}

// Cycle section
// ---------------------------------------------------------------------------

class _CycleSection extends StatefulWidget {
  const _CycleSection({required this.settings, required this.ref});
  final Map<String, String> settings;
  final WidgetRef ref;

  @override
  State<_CycleSection> createState() => _CycleSectionState();
}

class _CycleSectionState extends State<_CycleSection> {
  late double _cycleLength;
  late double _periodLength;

  @override
  void initState() {
    super.initState();
    _cycleLength =
        double.tryParse(widget.settings[kSettingDefaultCycleLength] ?? '') ??
            28;
    _periodLength =
        double.tryParse(widget.settings[kSettingDefaultPeriodLength] ?? '') ??
            5;
  }

  Future<void> _saveCycleLength(double v) async {
    setState(() => _cycleLength = v);
    final dao = widget.ref.read(settingsDaoProvider);
    await dao.setSetting(kSettingDefaultCycleLength, v.round().toString());
  }

  Future<void> _savePeriodLength(double v) async {
    setState(() => _periodLength = v);
    final dao = widget.ref.read(settingsDaoProvider);
    await dao.setSetting(kSettingDefaultPeriodLength, v.round().toString());
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSection(
      title: 'Cycle',
      children: [
        _SliderTile(
          icon: Icons.loop_rounded,
          title: 'Default cycle length',
          value: _cycleLength,
          min: 21,
          max: 45,
          unit: 'days',
          onChanged: _saveCycleLength,
        ),
        _SliderTile(
          icon: Icons.water_drop_outlined,
          title: 'Default period length',
          value: _periodLength,
          min: 2,
          max: 10,
          unit: 'days',
          onChanged: _savePeriodLength,
        ),
      ],
    );
  }
}
// ---------------------------------------------------------------------------
// Security section
// ---------------------------------------------------------------------------

class _SecuritySection extends ConsumerStatefulWidget {
  const _SecuritySection({required this.authService});
  final AuthService authService;

  @override
  ConsumerState<_SecuritySection> createState() => _SecuritySectionState();
}

class _SecuritySectionState extends ConsumerState<_SecuritySection> {
  bool _biometricAvailable = false;
  bool _biometricEnabled = false;

  @override
  void initState() {
    super.initState();
    _loadBiometricState();
  }

  Future<void> _loadBiometricState() async {
    final available = await widget.authService.isBiometricAvailable();
    final enabled = await widget.authService.isBiometricEnabled();
    if (!mounted) return;
    setState(() {
      _biometricAvailable = available;
      _biometricEnabled = enabled;
    });
  }

  Future<void> _changePinTapped(BuildContext context) async {
    await showDialog<bool>(
      context: context,
      builder: (_) => const PinChangeDialog(),
    );
  }

  Future<void> _toggleBiometric(bool value) async {
    if (value) {
      final success = await widget.authService.enableBiometric();
      if (!mounted) return;
      setState(() => _biometricEnabled = success);
    } else {
      await widget.authService.disableBiometric();
      if (!mounted) return;
      setState(() => _biometricEnabled = false);
    }
  }

  Future<void> _setAutoLock(BuildContext context) async {
    final current = ref.read(autoLockTimeoutProvider);
    final options = <int>[60, 300, 600, 1800, 0];
    final labels = <String>[
      "After 1 minute",
      "After 5 minutes",
      "After 10 minutes",
      "After 30 minutes",
      "Never",
    ];
    final picked = await showModalBottomSheet<int>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSizes.radiusCard),
        ),
      ),
      builder: (ctx) => _AutoLockSheet(
        options: options,
        labels: labels,
        current: current,
      ),
    );
    if (picked == null) return;
    final dao = ref.read(settingsDaoProvider);
    await dao.setSetting(kSettingAutoLockTimeout, picked.toString());
    ref.invalidate(settingsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final autoLockSeconds = ref.watch(autoLockTimeoutProvider);
    final autoLockLabel = _autoLockLabel(autoLockSeconds);

    return SettingsSection(
      title: 'Security',
      children: [
        SettingsTile(
          icon: Icons.lock_rounded,
          title: 'Lock now',
          onTap: () => ref.read(authStateProvider.notifier).lock(),
        ),
        SettingsTile(
          icon: Icons.lock_outline_rounded,
          title: 'Change PIN',
          subtitle: 'Update your 4-6 digit PIN',
          onTap: () => _changePinTapped(context),
        ),
        const DuressPinTile(),
        if (_biometricAvailable)
          SettingsTile(
            icon: Icons.fingerprint_rounded,
            title: 'Biometric unlock',
            subtitle: 'Use Face ID or fingerprint to unlock',
            trailing: Switch(
              value: _biometricEnabled,
              onChanged: _toggleBiometric,
            ),
          ),
        SettingsTile(
          icon: Icons.timer_outlined,
          title: 'Auto-lock',
          subtitle: autoLockLabel,
          onTap: () => _setAutoLock(context),
        ),
      ],
    );
  }

  static String _autoLockLabel(int seconds) {
    if (seconds == 0) return 'Never';
    if (seconds < 60) return 'After $seconds seconds';
    final mins = seconds ~/ 60;
    return 'After $mins minute${mins > 1 ? "s" : ""}';
  }
}

// ---------------------------------------------------------------------------
// Data section
// ---------------------------------------------------------------------------

class _DataSection extends StatelessWidget {
  const _DataSection();

  Future<void> _onDeleteTapped(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const DeleteDataDialog(),
    );
    if (confirmed == true && context.mounted) {
      context.go(RouteNames.onboarding);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSection(
      title: 'Data',
      children: [
        const ExportSection(),
        SettingsTile(
          icon: Icons.delete_outline_rounded,
          title: 'Delete all data',
          subtitle: 'Permanently erase all cycle history and settings',
          isDestructive: true,
          onTap: () => _onDeleteTapped(context),
        ),
      ],
    );
  }
}
// ---------------------------------------------------------------------------
// About section
// ---------------------------------------------------------------------------

class _AboutSection extends StatelessWidget {
  const _AboutSection();

  @override
  Widget build(BuildContext context) {
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 20;
    return SettingsSection(
      title: 'About',
      children: [
        SettingsTile(
          icon: Icons.privacy_tip_outlined,
          title: 'Privacy Policy',
          onTap: () => context.push(RouteNames.privacyPolicy),
        ),
        SettingsTile(
          icon: Icons.info_outline_rounded,
          title: 'Version',
          subtitle: largeText ? '1.0.0  ·  Device-local only' : '1.0.0',
          trailing: largeText
              ? null
              : Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSizes.space8,
                    vertical: AppSizes.space4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withAlpha(20),
                    borderRadius: BorderRadius.circular(AppSizes.radiusPill),
                  ),
                  child: Text(
                    'Device-local only',
                    style: AppTypography.caption.copyWith(
                      color: settingsAccent(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
// ---------------------------------------------------------------------------
// Auto-lock bottom sheet
// ---------------------------------------------------------------------------

class _AutoLockSheet extends StatelessWidget {
  const _AutoLockSheet({
    required this.options,
    required this.labels,
    required this.current,
  });
  final List<int> options;
  final List<String> labels;
  final int current;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSizes.pagePadding,
              AppSizes.space20,
              AppSizes.pagePadding,
              AppSizes.space8,
            ),
            child: Text('Auto-lock after',
                style: Theme.of(context).textTheme.titleLarge),
          ),
          ...List.generate(options.length, (i) {
            final selected = options[i] == current;
            return ListTile(
              title: Text(labels[i]),
              trailing: selected
                  ? const Icon(Icons.check_rounded, color: AppColors.primary)
                  : null,
              onTap: () => Navigator.of(context).pop(options[i]),
            );
          }),
          const SizedBox(height: AppSizes.space8),
        ],
      ),
    );
  }
}
// ---------------------------------------------------------------------------
// Slider tile helper
// ---------------------------------------------------------------------------

class _SliderTile extends StatelessWidget {
  const _SliderTile({
    required this.icon,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.unit,
    required this.onChanged,
  });
  final IconData icon;
  final String title;
  final double value;
  final double min;
  final double max;
  final String unit;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSizes.pagePadding,
        vertical: AppSizes.space12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 12,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(icon,
                        color: settingsAccent(context),
                        size: AppSizes.iconMedium),
                    const SizedBox(width: AppSizes.space12),
                    Flexible(
                        child: Text(title,
                            style: Theme.of(context).textTheme.bodyLarge)),
                  ]),
                  Text(
                    '${value.round()} $unit',
                    style: AppTypography.body1.copyWith(
                      color: settingsAccent(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              )),
          Slider(
            value: value,
            min: min,
            max: max,
            divisions: (max - min).round(),
            activeColor: settingsAccent(context),
            inactiveColor: settingsAccent(context).withAlpha(40),
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}
// ---------------------------------------------------------------------------
// Section skeleton (loading placeholder)
// ---------------------------------------------------------------------------

class _SectionSkeleton extends StatelessWidget {
  const _SectionSkeleton({required this.title, required this.rows});
  final String title;
  final int rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: AppSizes.pagePadding,
            bottom: AppSizes.space8,
          ),
          child: Text(
            title.toUpperCase(),
            style: AppTypography.overline.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppSizes.radiusCard),
          ),
          child: Column(
            children: List.generate(
              rows,
              (i) => Container(
                height: AppSizes.settingsTileHeight,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSizes.pagePadding,
                  vertical: AppSizes.space12,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: AppColors.divider,
                        borderRadius:
                            BorderRadius.circular(AppSizes.radiusSmall),
                      ),
                    ),
                    const SizedBox(width: AppSizes.space12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            height: 14,
                            width: 120,
                            decoration: BoxDecoration(
                              color: AppColors.divider,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
