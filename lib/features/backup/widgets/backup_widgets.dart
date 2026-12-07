import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/busy_button.dart';
import '../../../core/widgets/inline_message.dart';
import '../../../core/widgets/password_field.dart';
import '../../auth/services/auth_service.dart';
import '../models/backup_errors.dart';
import '../services/backup_crypto.dart';

/// A message the person can read for anything that went wrong.
String backupErrorText(Object e) {
  if (e is BackupException) return e.message;
  // Network and sign-in problems already carry a readable message.
  if (e is AuthException) return e.message;
  return 'Something went wrong. Please try again.';
}

/// A round tinted icon, used at the top of the cards.
class BackupBadge extends StatelessWidget {
  const BackupBadge(this.icon, {super.key, this.size = 52});
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: scheme.primaryContainer, shape: BoxShape.circle),
      child: Icon(icon, color: scheme.primary, size: size * 0.5),
    );
  }
}

/// One line with an icon, used for the short reasons on the setup card.
class BackupPoint extends StatelessWidget {
  const BackupPoint(this.icon, this.text, {super.key});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: scheme.primary),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

/// A row in a menu card (same look as the Settings menu).
class BackupRow extends StatelessWidget {
  const BackupRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = danger ? scheme.error : scheme.primary;
    return ListTile(
      minTileHeight: AppTokens.minTouch + 8,
      leading: Icon(icon, color: color),
      title: Text(title, style: danger ? TextStyle(color: scheme.error) : null),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: danger ? null : const Icon(Symbols.chevron_right_rounded),
      onTap: onTap,
    );
  }
}

/// Two passphrase boxes with a live checklist and a button. Used to turn backup
/// on and to change the passphrase.
class PassphraseForm extends StatefulWidget {
  const PassphraseForm({
    super.key,
    required this.buttonLabel,
    required this.busyLabel,
    required this.onSubmit,
  });

  final String buttonLabel;
  final String busyLabel;

  /// Called with a passphrase that passed the checks. Throw to show a message.
  final Future<void> Function(String passphrase) onSubmit;

  @override
  State<PassphraseForm> createState() => _PassphraseFormState();
}

class _PassphraseFormState extends State<PassphraseForm> {
  final _first = TextEditingController();
  final _second = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  bool get _longEnough => _first.text.length >= BackupCrypto.minPassphraseLength;
  bool get _matches => _first.text.isNotEmpty && _first.text == _second.text;
  bool get _ready => BackupCrypto.passphraseProblem(_first.text) == null && _matches;

  Future<void> _submit() async {
    if (!_ready || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSubmit(_first.text);
    } catch (e) {
      if (mounted) setState(() => _error = backupErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PasswordField(
          controller: _first,
          label: 'Backup passphrase',
          textInputAction: TextInputAction.next,
          onChanged: (_) => setState(() => _error = null),
        ),
        const SizedBox(height: AppTokens.space12),
        PasswordField(
          controller: _second,
          label: 'Repeat the passphrase',
          textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() => _error = null),
          onFieldSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: AppTokens.space12),
        _Check(ok: _longEnough, text: 'At least ${BackupCrypto.minPassphraseLength} characters'),
        _Check(ok: _matches, text: 'Both boxes match'),
        const SizedBox(height: AppTokens.space16),
        const InlineMessage(
          'MindPal can not reset this passphrase for you. If you forget it, the '
          'recovery key on the next step is the only way back in.',
          isError: false,
        ),
        if (_error != null) ...[
          const SizedBox(height: AppTokens.space12),
          InlineMessage(_error!),
        ],
        const SizedBox(height: AppTokens.space20),
        BusyButton(
          label: _busy ? widget.busyLabel : widget.buttonLabel,
          busy: _busy,
          onPressed: _ready ? _submit : null,
        ),
      ],
    );
  }
}

class _Check extends StatelessWidget {
  const _Check({required this.ok, required this.text});
  final bool ok;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(
            ok ? Symbols.check_circle_rounded : Symbols.circle,
            size: 18,
            color: ok ? scheme.primary : scheme.outline,
            semanticLabel: ok ? 'Done' : 'Not yet',
          ),
          const SizedBox(width: 8),
          Text(text, style: TextStyle(color: ok ? scheme.onSurface : scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}
