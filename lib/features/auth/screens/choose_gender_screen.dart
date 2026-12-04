import 'package:flutter/material.dart';

import '../../../core/widgets/app_backdrop.dart';
import '../../../core/widgets/busy_button.dart';
import '../../../core/widgets/inline_message.dart';
import '../../account/models/avatars.dart';
import '../../account/services/profile_store.dart';
import '../services/auth_service.dart';

/// Shown once after the first sign-in with Google (which does not share a
/// gender). It decides which pictures the person can choose from. It can be
/// skipped and changed later in Profile.
class ChooseGenderScreen extends StatefulWidget {
  const ChooseGenderScreen({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<ChooseGenderScreen> createState() => _ChooseGenderScreenState();
}

class _ChooseGenderScreenState extends State<ChooseGenderScreen> {
  String? _gender;
  bool _busy = false;
  String? _error;

  Future<void> _continue() async {
    final g = _gender;
    if (g == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (g != Gender.unspecified) {
        await AuthService.instance.updateProfile(gender: g);
        await ProfileStore.instance.refresh();
      }
      await AuthService.instance.markGenderAsked();
      if (mounted) widget.onDone();
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _skip() async {
    await AuthService.instance.markGenderAsked();
    if (mounted) widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return AppBackdrop(
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('One last thing', style: text.headlineSmall),
                    const SizedBox(height: 8),
                    Text(
                      'Choose your gender. It decides which profile pictures you can pick. You can change it later in Profile.',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final g in Gender.all)
                          ChoiceChip(
                            label: Text(Gender.label(g)),
                            selected: _gender == g,
                            onSelected: _busy ? null : (_) => setState(() => _gender = g),
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    if (_error != null) ...[
                      InlineMessage(_error!),
                      const SizedBox(height: 12),
                    ],
                    BusyButton(
                      label: 'Continue',
                      busy: _busy,
                      onPressed: _gender == null ? null : _continue,
                    ),
                    const SizedBox(height: 4),
                    Center(
                      child: TextButton(
                        onPressed: _busy ? null : _skip,
                        child: const Text('Skip for now'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
