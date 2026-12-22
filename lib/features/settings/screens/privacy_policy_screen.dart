import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_sizes.dart';
import '../../../core/constants/app_typography.dart';
import '../../shared/widgets/sola_scaffold.dart';

/// Scrollable in-app privacy policy screen.
///
/// Displays the full Sola privacy policy as hardcoded text. No WebView,
/// no network calls. All content lives locally in this widget.
///
/// Reached from Settings > About > Privacy Policy.
class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SolaScaffold(
      title: 'Privacy Policy',
      padding: EdgeInsets.zero,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSizes.pagePadding,
          vertical: AppSizes.space24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _PrivacyHero(),
            const SizedBox(height: AppSizes.space32),
            _Section(
              title: 'The short version',
              body:
                  'You can track your cycle offline without an account. Cara keeps period logs, '
                  'notes and predictions on your device. You choose whether to export them.',
            ),
            const SizedBox(height: AppSizes.sectionGap),
            _Section(
              title: 'What Cara stores',
              body: 'Cara stores the following information on this device.',
              bullets: const [
                'Period start and end dates',
                'Flow intensity and color notes',
                'Symptom logs (mood, pain, energy, sleep, and others)',
                'Free-text daily notes (up to 500 characters)',
                'Cycle length and period length preferences',
                'Reminder preferences, including whether to show the coffee reminder',
                'Your PIN (stored as a salted SHA-256 hash, never in plain text)',
              ],
            ),
            const SizedBox(height: AppSizes.sectionGap),
            _Section(
              title: 'Where your data lives',
              body:
                  'Cara stores cycle records in an encrypted SQLCipher database on this device. '
                  'It keeps the database key and PIN verification information in secure storage '
                  'provided by Android or iOS. Device backup settings may affect what your operating system saves.',
            ),
            const SizedBox(height: AppSizes.sectionGap),
            _Section(
              title: 'What Cara never does',
              body: 'Tracking works offline.',
              bullets: const [
                'No internet connection is required for tracking, predictions or reminders.',
                'No analytics. No Firebase, no Mixpanel, no Amplitude, no crash reporters.',
                'No advertising SDKs of any kind.',
                'No location data. Cara never asks for or uses your location.',
                'No device identifiers. No advertising ID, no IMEI, no MAC address.',
                'Cara does not sync cycle records to a cloud service.',
                'Cara does not collect usage telemetry.',
                'No cycle data is shared with the store when you choose to leave a tip.',
              ],
            ),
            const SizedBox(height: AppSizes.sectionGap),
            _Section(
              title: 'Optional support',
              body:
                  'Your device’s app store handles coffee tips, including prices, payments and purchase history. '
                  'The store may use the internet to check available products or finish a transaction. '
                  'Tips are optional and never change access to tracking.',
            ),
            const SizedBox(height: AppSizes.sectionGap),
            _Section(
              title: 'Notifications',
              body:
                  'If you enable reminders, Cara schedules local notifications entirely on-device. '
                  'No notification server is involved. Notifications are generated and delivered '
                  'by your operating system using data already stored locally. '
                  'You can disable all notifications at any time in Settings.',
            ),
            const SizedBox(height: AppSizes.sectionGap),
            _Section(
              title: 'Exporting your data',
              body: 'You are in complete control of your data. From Settings, '
                  'you can generate a CSV or PDF report of your cycle history. '
                  'That file is created locally and shared through your operating system\'s '
                  'standard share sheet, so you choose where it goes. '
                  'Cara does not keep a copy and does not know where you sent it.',
            ),
            const SizedBox(height: AppSizes.sectionGap),
            _Section(
              title: 'Deleting your data',
              body:
                  'You can permanently delete all your data at any time from Settings. '
                  'This wipes the encrypted database, deletes the encryption key from secure storage, '
                  'and resets the app to its initial state. The deletion is immediate and irreversible. '
                  'This does not remove exported files or your store purchase history.',
            ),
            const SizedBox(height: AppSizes.sectionGap),
            _Section(
              title: 'Children and privacy',
              body:
                  'Cara is not directed at children under 13. We do not knowingly collect '
                  'information from children.',
            ),
            const SizedBox(height: AppSizes.sectionGap),
            _Section(
              title: 'Changes to this policy',
              body:
                  'If this policy ever changes, the updated version will be included in '
                  'the app update.',
            ),
            const SizedBox(height: AppSizes.sectionGap),
            _Section(
              title: 'Contact',
              body: 'Questions, concerns, or feedback about privacy? '
                  'Contact Digital Disconnections at info@digitaldisconnections.com.',
            ),
            const SizedBox(height: AppSizes.space32),
            _EffectiveDate(),
            const SizedBox(height: AppSizes.space40),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Private sub-widgets
// ---------------------------------------------------------------------------

/// Hero banner that summarises the core privacy promise before the user
/// reads the detailed policy sections.
class _PrivacyHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSizes.space24),
      decoration: BoxDecoration(
        color: AppColors.primary.withAlpha(13),
        borderRadius: BorderRadius.circular(AppSizes.radiusCard),
        border: Border.all(
          color: AppColors.primary.withAlpha(38),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.lock_outline_rounded,
                color: AppColors.primary,
                size: AppSizes.iconLarge,
              ),
              const SizedBox(width: AppSizes.space12),
              Expanded(
                child: Text(
                  'Your data never leaves this device',
                  style: AppTypography.heading3.copyWith(
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSizes.space12),
          Text(
            'Track your cycle on this device. No cloud sync, analytics or Cara account.',
            style: AppTypography.body2.copyWith(
              color: AppColors.textSecondary,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}

/// A single policy section with a heading, optional intro paragraph,
/// and an optional bullet list.
class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.body,
    this.bullets,
  });

  final String title;
  final String body;
  final List<String>? bullets;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: AppTypography.heading3,
        ),
        const SizedBox(height: AppSizes.space8),
        Text(
          body,
          style: AppTypography.body2.copyWith(
            color: AppColors.textSecondary,
            height: 1.6,
          ),
        ),
        if (bullets != null) ...[
          const SizedBox(height: AppSizes.space12),
          ...bullets!.map((bullet) => _BulletItem(text: bullet)),
        ],
      ],
    );
  }
}

/// A single bullet-point row with a small colored dot and body text.
class _BulletItem extends StatelessWidget {
  const _BulletItem({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSizes.space8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(
              top: 7.0,
              right: AppSizes.space8,
            ),
            child: Container(
              width: 5,
              height: 5,
              decoration: const BoxDecoration(
                color: AppColors.primary,
                shape: BoxShape.circle,
              ),
            ),
          ),
          Expanded(
            child: Text(
              text,
              style: AppTypography.body2.copyWith(
                color: AppColors.textSecondary,
                height: 1.6,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Footer showing the effective date of this policy version.
class _EffectiveDate extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Text(
      'Effective date: February 2026',
      style: AppTypography.caption.copyWith(
        color: AppColors.textSecondary,
      ),
    );
  }
}
