import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/busy_button.dart';
import '../../../core/widgets/inline_message.dart';
import '../models/backup_errors.dart';
import '../services/backup_crypto.dart';
import '../services/backup_service.dart';
import '../widgets/backup_widgets.dart';

/// Step 1 of turning backup on: choose a passphrase. Pops with true once backup
/// is on.
class BackupSetupScreen extends StatelessWidget {
  const BackupSetupScreen({super.key, required this.service, this.replaceRevision = 0});

  final BackupService service;

  /// Revision of an old backup this one replaces (0 when there is none).
  final int replaceRevision;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Set up backup')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, AppTokens.space24),
        children: [
          Text('Choose a passphrase', style: text.headlineSmall),
          const SizedBox(height: AppTokens.space8),
          const Text(
            'You will type it when you restore on a new phone. Pick something that is '
            'easy for you to remember and hard for others to guess, such as a few '
            'words in a row.',
          ),
          const SizedBox(height: AppTokens.space20),
          PassphraseForm(
            buttonLabel: 'Continue',
            busyLabel: 'Securing your backup...',
            onSubmit: (pass) async {
              final keys = await service.prepare(pass);
              if (!context.mounted) return;
              final done = await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) => RecoveryKeyScreen(
                    service: service,
                    keys: keys,
                    replaceRevision: replaceRevision,
                  ),
                ),
              );
              if (done == true && context.mounted) Navigator.of(context).pop(true);
            },
          ),
        ],
      ),
    );
  }
}

/// Step 2: show the recovery key once, and turn backup on when it is saved.
class RecoveryKeyScreen extends StatefulWidget {
  const RecoveryKeyScreen({
    super.key,
    required this.service,
    required this.keys,
    this.replaceRevision = 0,
  });

  final BackupService service;
  final NewBackupKeys keys;
  final int replaceRevision;

  @override
  State<RecoveryKeyScreen> createState() => _RecoveryKeyScreenState();
}

class _RecoveryKeyScreenState extends State<RecoveryKeyScreen> {
  bool _saved = false;
  bool _busy = false;
  String? _error;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.keys.recoveryKey));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Copied. Paste it somewhere safe, then clear your clipboard.'),
        ),
      );
  }

  Future<void> _turnOn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.activate(widget.keys, replaceRevision: widget.replaceRevision);
      if (mounted) Navigator.of(context).pop(true);
    } on BackupConflictException {
      if (mounted) {
        setState(() => _error =
            'This account already has a backup, so nothing was changed. Go back and '
            'restore it, or replace it from the Backup screen.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = backupErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave without saving the key?'),
        content: const Text(
          'Backup is not on yet. The recovery key is shown only once, so you would '
          'need to start again.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Stay')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Leave')),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final groups = widget.keys.recoveryKey.split('-');
    final lines = [groups.sublist(0, 4).join('  '), groups.sublist(4).join('  ')];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Your recovery key')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, AppTokens.space24),
          children: [
            Text('Save this key now', style: text.headlineSmall),
            const SizedBox(height: AppTokens.space8),
            const Text(
              'If you forget your passphrase, this key opens your backup. It is shown '
              'only once and MindPal can not show it again.',
            ),
            const SizedBox(height: AppTokens.space20),
            Container(
              padding: const EdgeInsets.all(AppTokens.space20),
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(AppTokens.radiusCard),
              ),
              child: Column(
                children: [
                  for (final line in lines)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: SelectableText(
                        line,
                        textAlign: TextAlign.center,
                        style: text.titleLarge?.copyWith(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.5,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.space12),
            Align(
              child: OutlinedButton.icon(
                onPressed: _copy,
                icon: const Icon(Symbols.content_copy_rounded),
                label: const Text('Copy the key'),
              ),
            ),
            const SizedBox(height: AppTokens.space16),
            const InlineMessage(
              'Keep it where only you can reach it, such as a password manager or a '
              'note in a safe place. Do not keep it only on this phone. If you lose '
              'both the passphrase and this key, the backup can not be opened by anyone.',
              isError: false,
            ),
            const SizedBox(height: AppTokens.space8),
            CheckboxListTile(
              value: _saved,
              onChanged: _busy ? null : (v) => setState(() => _saved = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              title: const Text('I saved my recovery key'),
            ),
            if (_error != null) ...[
              const SizedBox(height: AppTokens.space8),
              InlineMessage(_error!),
            ],
            const SizedBox(height: AppTokens.space12),
            BusyButton(
              label: _busy ? 'Saving your backup...' : 'Turn on backup',
              busy: _busy,
              onPressed: _saved ? _turnOn : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// Change the passphrase of an existing backup. The recovery key stays the same.
class ChangePassphraseScreen extends StatelessWidget {
  const ChangePassphraseScreen({super.key, required this.service});
  final BackupService service;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Change passphrase')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, AppTokens.space24),
        children: [
          Text('Choose a new passphrase', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: AppTokens.space8),
          const Text(
            'Your recovery key keeps working. Your backup is saved again with the new '
            'passphrase.',
          ),
          const SizedBox(height: AppTokens.space20),
          PassphraseForm(
            buttonLabel: 'Save new passphrase',
            busyLabel: 'Saving...',
            onSubmit: (pass) async {
              await service.changePassphrase(pass);
              if (context.mounted) Navigator.of(context).pop(true);
            },
          ),
        ],
      ),
    );
  }
}
