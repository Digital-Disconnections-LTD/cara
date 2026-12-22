import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_sizes.dart';
import '../../../providers/auth_providers.dart';
import '../../auth/widgets/pin_input.dart';
import '../../onboarding/widgets/pin_pad.dart';
import 'settings_section.dart';

enum PinChangeMode { regular, enableDuress, changeDuress, disableDuress }

enum _PinStep { current, choose, confirm, review }

class PinChangeDialog extends ConsumerStatefulWidget {
  const PinChangeDialog({super.key, this.mode = PinChangeMode.regular});

  final PinChangeMode mode;

  @override
  ConsumerState<PinChangeDialog> createState() => _PinChangeDialogState();
}

class _PinChangeDialogState extends ConsumerState<PinChangeDialog> {
  final _shake = GlobalKey<PinInputState>();
  final _scroll = ScrollController();
  _PinStep _step = _PinStep.current;
  String _regular = '';
  String _proposed = '';
  String _digits = '';
  String? _error;
  bool _busy = false;

  bool get _duress => widget.mode != PinChangeMode.regular;
  bool get _disabling => widget.mode == PinChangeMode.disableDuress;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _reset(_PinStep step, [String? error]) {
    setState(() {
      _step = step;
      if (step == _PinStep.current) _regular = '';
      if (step == _PinStep.current || step == _PinStep.choose) _proposed = '';
      _digits = '';
      _error = error;
      _busy = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (error != null) _shake.currentState?.shake();
  }

  void _onDigit(String digit) {
    if (_busy || _digits.length >= 6) return;
    setState(() {
      _error = null;
      _digits += digit;
    });
    // Preserve the usual PIN flow. Duress always requires an explicit action.
    if (!_duress && _digits.length == 6) _continue();
  }

  void _onBackspace() {
    if (_busy || _digits.isEmpty) return;
    setState(() {
      _error = null;
      _digits = _digits.substring(0, _digits.length - 1);
    });
  }

  Future<void> _continue() async {
    if (_busy) return;
    final sixRequired = _duress && _step != _PinStep.current;
    if (_step != _PinStep.review && _digits.length < (sixRequired ? 6 : 4)) {
      setState(() => _error =
          sixRequired ? 'Enter all 6 digits.' : 'Enter at least 4 digits.');
      _shake.currentState?.shake();
      if (_scroll.hasClients) _scroll.jumpTo(0);
      return;
    }
    switch (_step) {
      case _PinStep.current:
        setState(() => _busy = true);
        try {
          final valid = await ref.read(pinManagerProvider).verifyPin(_digits);
          if (!mounted) return;
          if (!valid) {
            _reset(_PinStep.current, 'Incorrect PIN. Try again.');
            return;
          }
          _regular = _digits;
          _reset(_disabling ? _PinStep.review : _PinStep.choose);
        } catch (_) {
          if (mounted) {
            _reset(_PinStep.current, 'Couldn’t verify your PIN. Try again.');
          }
        }
      case _PinStep.choose:
        if (_duress && _digits.startsWith(_regular.substring(0, 4))) {
          _reset(_PinStep.choose,
              'The first four digits match your regular PIN. Choose a different PIN.');
          return;
        }
        _proposed = _digits;
        _reset(_PinStep.confirm);
      case _PinStep.confirm:
        if (_digits != _proposed) {
          _reset(_PinStep.confirm, 'PINs do not match. Try again.');
          return;
        }
        if (_duress) {
          _reset(_PinStep.review);
        } else {
          await _save();
        }
      case _PinStep.review:
        await _save();
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      if (_duress) {
        await ref.read(pinManagerProvider).configureDuressPin(
              _regular,
              _disabling ? null : _proposed,
            );
      } else {
        await ref.read(authServiceProvider).changePIn(_regular, _proposed);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ArgumentError catch (e) {
      if (mounted) _reset(_PinStep.current, e.message.toString());
    } catch (_) {
      if (mounted) {
        _reset(_PinStep.current, 'Couldn’t update your PIN. Please try again.');
      }
    }
  }

  String get _title => switch (_step) {
        _PinStep.current => _duress ? 'Enter regular PIN' : 'Enter current PIN',
        _PinStep.choose => _duress ? 'Choose duress PIN' : 'Enter new PIN',
        _PinStep.confirm => _duress ? 'Confirm duress PIN' : 'Confirm new PIN',
        _PinStep.review =>
          _disabling ? 'Turn off duress PIN?' : 'Before you activate',
      };

  String get _description => switch (_step) {
        _PinStep.current when _disabling =>
          'Verify your identity to turn off the duress PIN.',
        _PinStep.current when _duress =>
          'Verify your regular PIN to set up a separate PIN that erases Cara data.',
        _PinStep.current => 'Verify your identity before changing your PIN.',
        _PinStep.choose when _duress =>
          'Choose 6 digits. The first four must differ from the first four of your regular PIN.',
        _PinStep.choose => 'Choose a new 4–6 digit PIN.',
        _PinStep.confirm => 'Enter the same PIN again to confirm.',
        _PinStep.review when _disabling =>
          'Your regular PIN and all Cara data will stay on this device.',
        _PinStep.review =>
          'Entering the duress PIN on Cara’s lock screen immediately deletes all Cara data on this device without a confirmation prompt. This cannot be undone.\n\nCara cannot erase external exports, backups or app store records.\n\nIf you use biometric unlock, you’ll need to select it manually on the lock screen.',
      };

  String get _action => switch (_step) {
        _PinStep.confirm when !_duress => 'Change PIN',
        _PinStep.review when _disabling => 'Turn off duress PIN',
        _PinStep.review when widget.mode == PinChangeMode.changeDuress =>
          'Activate new duress PIN',
        _PinStep.review => 'Activate duress PIN',
        _ => 'Continue',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = settingsAccent(context);
    final review = _step == _PinStep.review;
    final warning = review && !_disabling;
    return PopScope(
      canPop: !_busy,
      child: Dialog.fullscreen(
        backgroundColor: theme.scaffoldBackgroundColor,
        child: SafeArea(
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(children: [
                  Row(children: [
                    IconButton(
                      tooltip: 'Cancel',
                      onPressed:
                          _busy ? null : () => Navigator.pop(context, false),
                      icon: const Icon(Icons.close_rounded),
                    ),
                    Expanded(
                        child: Text(_duress ? 'Duress PIN' : 'Change PIN',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium)),
                    const SizedBox(width: 48),
                  ]),
                  const SizedBox(height: 24),
                  CircleAvatar(
                    radius: 30,
                    backgroundColor:
                        (warning ? theme.colorScheme.error : accent)
                            .withAlpha(24),
                    child: Icon(
                        warning
                            ? Icons.warning_amber_rounded
                            : Icons.lock_reset_rounded,
                        color: warning ? theme.colorScheme.error : accent,
                        size: 32),
                  ),
                  const SizedBox(height: 14),
                  Semantics(
                      header: true,
                      liveRegion: true,
                      child: Text(_title,
                          style: theme.textTheme.headlineMedium,
                          textAlign: TextAlign.center)),
                  const SizedBox(height: 8),
                  Text(_description,
                      textAlign: review ? TextAlign.start : TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant)),
                  if (!review) ...[
                    const SizedBox(height: 24),
                    Semantics(
                      label: '${_digits.length} digits entered',
                      child: PinInput(
                          key: _shake,
                          pinLength: _digits.length,
                          maxLength: 6,
                          dotColor: accent,
                          emptyDotColor: theme.colorScheme.outline),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Semantics(
                            liveRegion: true,
                            child: Text(_error!,
                                style:
                                    TextStyle(color: theme.colorScheme.error),
                                textAlign: TextAlign.center)),
                      ),
                    const SizedBox(height: 16),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 232),
                      child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.4,
                          child: PinPad(
                              onDigit: _onDigit, onBackspace: _onBackspace)),
                    ),
                  ],
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                          minimumSize: const Size(0, AppSizes.buttonHeight)),
                      onPressed: _busy ? null : _continue,
                      child: _busy
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(_action, textAlign: TextAlign.center),
                    ),
                  ),
                  if (_step != _PinStep.current)
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: accent),
                      onPressed: _busy
                          ? null
                          : () => _reset(_step == _PinStep.choose || _disabling
                              ? _PinStep.current
                              : _PinStep.choose),
                      child: const Text('Back'),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
