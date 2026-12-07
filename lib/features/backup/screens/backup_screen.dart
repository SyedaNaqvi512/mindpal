import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/busy_button.dart';
import '../../../core/widgets/inline_message.dart';
import '../models/backup_errors.dart';
import '../models/backup_format.dart';
import '../services/backup_service.dart';
import '../widgets/backup_widgets.dart';
import 'backup_restore_screen.dart';
import 'backup_setup_screen.dart';

/// Settings > Privacy and security > Backup and restore.
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key, this.service, this.now});

  /// For tests. The app uses the signed-in account's service.
  final BackupService? service;
  final DateTime Function()? now;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  late final BackupService _service = widget.service ?? BackupService.forCurrentAccount();
  BackupStatus? _status;
  String? _error;
  bool _loading = true;
  bool _busy = false;

  DateTime get _now => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final s = await _service.status();
      if (mounted) setState(() => _status = s);
    } catch (e) {
      if (mounted) setState(() => _error = backupErrorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _setUp({int replaceRevision = 0}) async {
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => BackupSetupScreen(service: _service, replaceRevision: replaceRevision),
    ));
    if (done == true) _toast('Backup is on.');
    await _load();
  }

  Future<void> _restore() async {
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => BackupRestoreScreen(service: _service)),
    );
    if (done != true) return;
    await _load();
  }

  Future<void> _backupNow({bool replaceNewer = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _service.backupNow(replaceNewer: replaceNewer);
      if (mounted) _toast('Backup saved.');
    } on BackupConflictException {
      if (mounted) await _askAboutNewer();
    } catch (e) {
      if (mounted) setState(() => _error = backupErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _load();
  }

  Future<void> _askAboutNewer() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('A newer backup exists'),
        content: const Text(
          'Another phone saved a backup after the last one this phone knew about. '
          'You can restore it, or replace it with what is on this phone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, 'cancel'), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, 'replace'), child: const Text('Replace it')),
          FilledButton(onPressed: () => Navigator.pop(context, 'restore'), child: const Text('Restore it')),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'restore') {
      await _restore();
    } else if (choice == 'replace') {
      await _confirmReplace(() => _backupNow(replaceNewer: true));
    }
  }

  Future<void> _confirmReplace(Future<void> Function() then) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Replace the saved backup?'),
        content: const Text(
          'The backup on the server will be replaced by what is on this phone now. '
          'The old one can not be brought back.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Replace')),
        ],
      ),
    );
    if (ok == true && mounted) await then();
  }

  Future<void> _startNewInstead() async {
    final revision = _status?.remote.revision ?? 0;
    await _confirmReplace(() => _setUp(replaceRevision: revision));
  }

  Future<void> _changePassphrase() async {
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ChangePassphraseScreen(service: _service)),
    );
    if (done == true) _toast('Passphrase changed.');
    await _load();
  }

  Future<void> _toggleAuto(bool on) async {
    try {
      await _service.setAutomatic(on);
      if (mounted) _toast(on ? 'Automatic backup is on.' : 'Automatic backup is off.');
    } catch (e) {
      if (mounted) setState(() => _error = backupErrorText(e));
    }
    await _load();
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete your cloud backup?'),
        content: const Text(
          'Your backup is removed from the server and this phone stops backing up. '
          'Your journal on this phone stays. You can set up a new backup later.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _service.deleteBackup();
      if (mounted) _toast('Cloud backup deleted.');
    } catch (e) {
      if (mounted) setState(() => _error = backupErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    return Scaffold(
      appBar: AppBar(title: const Text('Backup and restore')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, AppTokens.space24),
          children: [
            if (_loading && status == null)
              const Padding(
                padding: EdgeInsets.only(top: 80),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              if (_error != null) ...[
                InlineMessage(_error!),
                const SizedBox(height: AppTokens.space12),
              ],
              if (status == null)
                OutlinedButton(onPressed: _load, child: const Text('Try again'))
              else if (!status.hasKeys && !status.remoteExists)
                _intro()
              else if (!status.hasKeys)
                _found(status)
              else
                ..._on(status),
              const SizedBox(height: AppTokens.space20),
              _footnote(),
            ],
          ],
        ),
      ),
    );
  }

  // Backup was never turned on.
  Widget _intro() => Card(
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.space20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const BackupBadge(Symbols.cloud_upload_rounded),
              const SizedBox(height: AppTokens.space16),
              Text('Your journal is only on this phone',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: AppTokens.space8),
              const Text(
                'If you change or reinstall your phone, it can not be recovered. An '
                'encrypted backup fixes that.',
              ),
              const SizedBox(height: AppTokens.space12),
              const BackupPoint(Symbols.lock_rounded, 'It is encrypted on your phone before it is uploaded.'),
              const BackupPoint(Symbols.key_rounded, 'Only your passphrase or recovery key can open it.'),
              const BackupPoint(Symbols.visibility_off_rounded, 'MindPal can not read it, and can not reset it for you.'),
              const SizedBox(height: AppTokens.space16),
              BusyButton(label: 'Set up backup', onPressed: _setUp),
            ],
          ),
        ),
      );

  // A backup exists for the account but this phone has no key (new or reinstalled phone).
  Widget _found(BackupStatus s) {
    final info = s.remote;
    final when = info.updatedAt == null ? '' : formatBackupTime(info.updatedAt!, _now).toLowerCase();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.space20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const BackupBadge(Symbols.cloud_done_rounded),
            const SizedBox(height: AppTokens.space16),
            Text('We found a backup of your account',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: AppTokens.space8),
            Text('Saved $when, ${formatBackupSize(info.sizeBytes)}. Restore it to bring your '
                'journal and progress back to this phone.'),
            const SizedBox(height: AppTokens.space16),
            BusyButton(label: 'Restore backup', onPressed: _restore),
            const SizedBox(height: AppTokens.space8),
            Align(
              child: TextButton(
                onPressed: _startNewInstead,
                child: const Text('Start a new backup instead'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Backup is on for this phone.
  List<Widget> _on(BackupStatus s) {
    final last = s.lastBackupAt;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.space20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const BackupBadge(Symbols.cloud_done_rounded),
              const SizedBox(height: AppTokens.space16),
              Text('Backup is on', style: text.titleLarge),
              const SizedBox(height: AppTokens.space4),
              Text(
                last == null
                    ? 'Nothing has been uploaded yet.'
                    : 'Last backup: ${formatBackupTime(last, _now).toLowerCase()}',
                style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (s.unsavedChanges && !s.newerOnServer) ...[
                const SizedBox(height: AppTokens.space12),
                const InlineMessage(
                  'You have changes that are not backed up yet.',
                  isError: false,
                ),
              ],
              if (s.autoOn && s.autoError != null) ...[
                const SizedBox(height: AppTokens.space12),
                InlineMessage('The last automatic backup did not finish. ${s.autoError}'),
              ],
              if (s.newerOnServer) ...[
                const SizedBox(height: AppTokens.space12),
                const InlineMessage(
                  'A newer backup from another phone exists. Restore it, or back up to '
                  'replace it.',
                  isError: false,
                ),
              ],
              const SizedBox(height: AppTokens.space16),
              BusyButton(
                label: _busy ? 'Backing up...' : 'Back up now',
                busy: _busy,
                onPressed: _busy ? null : () => _backupNow(),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: AppTokens.space12),
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            SwitchListTile(
              secondary: Icon(Symbols.autorenew_rounded, color: scheme.primary),
              title: const Text('Automatic weekly backup'),
              subtitle: const Text('Saves a new backup about once a week while you use the app, if something changed'),
              value: s.autoOn,
              onChanged: _busy ? null : _toggleAuto,
            ),
            const Divider(height: 1),
            BackupRow(
              icon: Symbols.cloud_download_rounded,
              title: 'Restore from backup',
              subtitle: 'Replace what is on this phone',
              onTap: _busy ? null : _restore,
            ),
            const Divider(height: 1),
            BackupRow(
              icon: Symbols.password_rounded,
              title: 'Change passphrase',
              subtitle: 'Your recovery key keeps working',
              onTap: _busy ? null : _changePassphrase,
            ),
            const Divider(height: 1),
            BackupRow(
              icon: Symbols.delete_rounded,
              title: 'Delete cloud backup',
              danger: true,
              onTap: _busy ? null : _delete,
            ),
          ],
        ),
      ),
    ];
  }

  Widget _footnote() => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Symbols.info_rounded, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'The server keeps only an encrypted file. If you lose both your passphrase '
              'and your recovery key, nobody can open it, including MindPal.',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      );
}
