import 'package:flutter/material.dart';

import '../../../core/widgets/inline_message.dart';
import '../services/auth_service.dart';

/// "or" and a "Continue with Google" button, for the sign-in and register
/// screens. It shows nothing when this build has no Google client id.
class GoogleSignInButton extends StatefulWidget {
  const GoogleSignInButton({
    super.key,
    required this.onSignedIn,
    this.enabled = true,
    this.signIn,
    this.available,
  });

  /// Called after a successful sign-in.
  final VoidCallback onSignedIn;

  /// False while the screen is busy with something else.
  final bool enabled;

  /// Replaces the real sign-in in tests. Returns false when the person closed
  /// Google's sheet.
  final Future<bool> Function()? signIn;

  /// Overrides whether the button is shown (tests).
  final bool? available;

  @override
  State<GoogleSignInButton> createState() => _GoogleSignInButtonState();
}

class _GoogleSignInButtonState extends State<GoogleSignInButton> {
  bool _busy = false;
  String? _error;

  bool get _available => widget.available ?? AuthService.instance.googleAvailable;

  Future<void> _tap() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ok = await (widget.signIn ?? AuthService.instance.loginWithGoogle)();
      if (ok && mounted) widget.onSignedIn();
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Google sign-in did not work. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_available) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Row(
          children: [
            const Expanded(child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('or', style: TextStyle(color: scheme.onSurfaceVariant)),
            ),
            const Expanded(child: Divider()),
          ],
        ),
        const SizedBox(height: 12),
        if (_error != null) ...[
          InlineMessage(_error!),
          const SizedBox(height: 12),
        ],
        SizedBox(
          height: 52,
          child: OutlinedButton(
            onPressed: (_busy || !widget.enabled) ? null : _tap,
            child: _busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: const Text(
                          'G',
                          style: TextStyle(
                            color: Color(0xFF4285F4),
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            height: 1.1,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Text('Continue with Google'),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}
