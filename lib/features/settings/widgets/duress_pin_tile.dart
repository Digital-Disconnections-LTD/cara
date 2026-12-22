import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/auth_providers.dart';
import 'pin_change_dialog.dart';
import 'settings_tile.dart';

final _duressEnabled = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(pinManagerProvider).hasDuressPin(),
);

/// Always open a verified setup flow. A tap on a settings row cannot arm it.
class DuressPinTile extends ConsumerWidget {
  const DuressPinTile({super.key});

  Future<void> _manage(
      BuildContext context, WidgetRef ref, bool enabled) async {
    final mode = enabled
        ? await showDialog<PinChangeMode>(
            context: context,
            builder: (dialog) => AlertDialog(
              scrollable: true,
              title: const Text('Manage duress PIN'),
              content: const Text(
                  'Your current duress PIN stays active until you save a change.'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () =>
                      Navigator.pop(dialog, PinChangeMode.disableDuress),
                  child: const Text('Turn off'),
                ),
                FilledButton(
                  onPressed: () =>
                      Navigator.pop(dialog, PinChangeMode.changeDuress),
                  child: const Text('Change duress PIN'),
                ),
              ],
            ),
          )
        : PinChangeMode.enableDuress;
    if (mode == null || !context.mounted) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => PinChangeDialog(mode: mode),
    );
    if (!context.mounted) return;
    ref.invalidate(_duressEnabled);
    if (saved == true) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(mode == PinChangeMode.disableDuress
            ? 'Duress PIN turned off.'
            : 'Duress PIN saved and active.'),
      ));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(_duressEnabled);
    final enabled = configured.value;
    return SettingsTile(
      icon: Icons.shield_outlined,
      title: 'Duress PIN',
      subtitle: configured.hasError
          ? 'Couldn’t check status. Tap to retry.'
          : enabled == null
              ? 'Checking status…'
              : enabled
                  ? 'On · Change or turn off'
                  : 'Off · Optional PIN to erase Cara data on this device',
      onTap: configured.hasError
          ? () => ref.invalidate(_duressEnabled)
          : enabled == null
              ? null
              : () => _manage(context, ref, enabled),
    );
  }
}
