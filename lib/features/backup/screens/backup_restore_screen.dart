import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/entries_changes.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/busy_button.dart';
import '../../../core/widgets/inline_message.dart';
import '../../../core/widgets/password_field.dart';
import '../models/backup_errors.dart';
import '../models/backup_format.dart';
import '../services/backup_api.dart';
import '../services/backup_service.dart';
import '../widgets/backup_widgets.dart';

/// Unlock the backup with the passphrase or the recovery key and put its data on
/// this phone. Pops with true when the data was restored.
class BackupRestoreScreen extends StatefulWidget {
  const BackupRestoreScreen({super.key, required this.service, this.now});

  final BackupService service;

  /// For tests.
  final DateTime Function()? now;

  @override
  State<BackupRestoreScreen> createState() => _BackupRestoreScreenState();
}

class _BackupRestoreScreenState extends State<BackupRestoreScreen> {
  final _secret = TextEditingController();
  RemoteBackupFile? _file;
  bool _loading = true;
  bool _busy = false;
  bool _useRecoveryKey = false;
  String? _loadError;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _secret.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final file = await widget.service.fetchBackup();
      if (mounted) setState(() => _file = file);
    } catch (e) {
      if (mounted) setState(() => _loadError = backupErrorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _unlock() async {
    final file = _file;
    final secret = _secret.text;
    if (file == null || secret.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final opened = _useRecoveryKey
          ? await widget.service.openWithRecoveryKey(file, secret)
          : await widget.service.openWithPassphrase(file, secret);
      final local = await widget.service.localSummary();
      if (!mounted) return;

      final ok = await _confirm(opened, local);
      if (ok != true || !mounted) return;

      await widget.service.applyRestore(opened);
      entriesChanged.value++;
      if (!mounted) return;
      final n = opened.snapshot.entryCount;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('Restored ${countWord(n, 'journal entry', 'journal entries')}.'),
        ));
      Navigator.of(context).pop(true);
    } on BackupWrongKeyException catch (e) {
      if (mounted) {
        setState(() => _error = _useRecoveryKey
            ? e.message
            : 'That passphrase does not open this backup. Check it and try again, or '
                'use your recovery key.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = backupErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _confirm(OpenedRestore opened, LocalSummary local) {
    final snap = opened.snapshot;
    final now = (widget.now ?? DateTime.now)();
    final backupLine = '${countWord(snap.entryCount, 'journal entry', 'journal entries')} and '
        '${countWord(snap.exerciseCount, 'exercise', 'exercises')}, saved '
        '${formatBackupTime(opened.createdAt, now).toLowerCase()}.';

    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(local.isEmpty ? 'Restore this backup?' : 'Replace what is on this phone?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('The backup has $backupLine'),
            if (!local.isEmpty) ...[
              const SizedBox(height: AppTokens.space12),
              Text(
                'This phone has ${countWord(local.entries, 'journal entry', 'journal entries')} '
                'and ${countWord(local.exercises, 'exercise', 'exercises')} that are not in '
                'the backup. They will be replaced and can not be brought back.',
              ),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(local.isEmpty ? 'Restore' : 'Replace and restore'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final now = (widget.now ?? DateTime.now)();
    final file = _file;

    return Scaffold(
      appBar: AppBar(title: const Text('Restore backup')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, AppTokens.space24),
              children: [
                if (_loadError != null) ...[
                  InlineMessage(_loadError!),
                  const SizedBox(height: AppTokens.space12),
                  OutlinedButton(onPressed: _load, child: const Text('Try again')),
                ] else if (file != null) ...[
                  Text('Unlock your backup', style: text.headlineSmall),
                  const SizedBox(height: AppTokens.space8),
                  Text(
                    'Backup from ${formatBackupTime(widget.service.backupDate(file), now).toLowerCase()}, '
                    '${formatBackupSize(file.bytes.length)}.',
                    style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppTokens.space20),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Passphrase')),
                      ButtonSegment(value: true, label: Text('Recovery key')),
                    ],
                    selected: {_useRecoveryKey},
                    onSelectionChanged: _busy
                        ? null
                        : (s) => setState(() {
                              _useRecoveryKey = s.first;
                              _secret.clear();
                              _error = null;
                            }),
                  ),
                  const SizedBox(height: AppTokens.space16),
                  if (_useRecoveryKey)
                    TextField(
                      controller: _secret,
                      autocorrect: false,
                      enableSuggestions: false,
                      textCapitalization: TextCapitalization.characters,
                      textInputAction: TextInputAction.done,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z2-7\- ]')),
                      ],
                      onChanged: (_) => setState(() => _error = null),
                      onSubmitted: (_) => _unlock(),
                      decoration: const InputDecoration(
                        labelText: 'Recovery key',
                        hintText: 'XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX',
                      ),
                    )
                  else
                    PasswordField(
                      controller: _secret,
                      label: 'Backup passphrase',
                      textInputAction: TextInputAction.done,
                      onChanged: (_) => setState(() => _error = null),
                      onFieldSubmitted: (_) => _unlock(),
                    ),
                  if (_error != null) ...[
                    const SizedBox(height: AppTokens.space12),
                    InlineMessage(_error!),
                  ],
                  const SizedBox(height: AppTokens.space20),
                  BusyButton(
                    label: _busy ? 'Unlocking...' : 'Unlock backup',
                    busy: _busy,
                    onPressed: _secret.text.trim().isEmpty ? null : _unlock,
                  ),
                  const SizedBox(height: AppTokens.space16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Symbols.lock_rounded, size: 18, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Your backup is unlocked on this phone. The passphrase and '
                          'recovery key are never sent to MindPal.',
                          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}
