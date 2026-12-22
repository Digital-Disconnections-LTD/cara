import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../../../providers/coffee_providers.dart';
import '../../../providers/database_provider.dart';
import 'settings_section.dart';

// Keep the display preference separate from cycle settings and notifications.
const _reminderKey = 'show_coffee_reminder';
final _showReminder = StreamProvider.autoDispose<bool>((ref) => ref
    .watch(settingsDaoProvider)
    .watchSetting(_reminderKey)
    .map((value) => value != '0'));

class CoffeeSupport extends ConsumerWidget {
  const CoffeeSupport({super.key}) : _reminder = false;
  const CoffeeSupport.reminder({super.key}) : _reminder = true;

  final bool _reminder;

  Future<void> _setReminder(
      BuildContext context, WidgetRef ref, bool show) async {
    try {
      await ref
          .read(settingsDaoProvider)
          .setSetting(_reminderKey, show ? '1' : '0');
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Couldn’t save your reminder preference.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(coffeeProductProvider);
    final product = catalog.value;
    if (_reminder && product == null) return const SizedBox.shrink();
    final show = product == null ? null : ref.watch(_showReminder).value;
    if (_reminder && show != true) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final style = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    return SettingsSection(
      title: 'Support Cara',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: product == null
              ? Text(
                  catalog.isLoading
                      ? 'Checking the store…'
                      : 'Coffee tips for Digital Disconnections are unavailable in this store.',
                  style: style,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                        'A one-time tip supports Digital Disconnections. Every feature is available without tipping.',
                        style: style),
                    const SizedBox(height: 12),
                    _TipButton(product: product),
                    if (_reminder)
                      TextButton(
                        style: TextButton.styleFrom(
                            foregroundColor: settingsAccent(context)),
                        onPressed: () => _setReminder(context, ref, false),
                        child: const Text('Hide this reminder'),
                      ),
                  ],
                ),
        ),
        if (!_reminder && show != null)
          SwitchListTile(
            title: Text('Show coffee reminder in Insights',
                style: theme.textTheme.bodyMedium),
            value: show,
            onChanged: (value) => _setReminder(context, ref, value),
          ),
      ],
    );
  }
}

class _TipButton extends ConsumerWidget {
  const _TipButton({required this.product});

  final ProductDetails product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(coffeePurchasesProvider);
    final purchases = ref.read(coffeePurchasesProvider.notifier);
    final message = switch (status) {
      CoffeeStatus.ready => null,
      CoffeeStatus.pending => 'Waiting for store confirmation…',
      CoffeeStatus.thanked => 'Thank you for supporting Cara!',
      CoffeeStatus.canceled => 'Tip canceled.',
      CoffeeStatus.failed =>
        'The store couldn’t confirm your tip. Check your purchases before trying again.',
      CoffeeStatus.unfinished =>
        'The store couldn’t finish this tip. Retry to finish the same transaction.',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (status != CoffeeStatus.pending && status != CoffeeStatus.thanked)
          FilledButton.icon(
            icon: const Icon(Icons.local_cafe_outlined, size: 20),
            label: Text(
                status == CoffeeStatus.unfinished
                    ? 'Retry confirmation'
                    : 'Buy us a coffee · ${product.price}',
                textAlign: TextAlign.center),
            onPressed: status == CoffeeStatus.unfinished
                ? purchases.retryCompletion
                : () => purchases.buy(product),
          ),
        if (message != null)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(message, textAlign: TextAlign.center),
            ),
          ),
      ],
    );
  }
}
