import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/database/database_service.dart';
import '../../../core/key_value_store.dart';
import '../../../core/user_scope.dart';
import '../../../core/theme/theme_controller.dart';
import '../../applock/services/app_lock_service.dart';
import '../../auth/services/auth_service.dart';
import '../../backup/services/backup_key_store.dart';
import '../../consent/services/consent_service.dart';
import '../../reminders/services/reminder_service.dart';
import '../services/profile_store.dart';
import '../../widget/widget_bridge.dart';

/// FR-34: permanently delete the account and clear the data on this phone.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key, required this.onSignedOut});

  final VoidCallback onSignedOut;

  @override
  ConsumerState<DeleteAccountScreen> createState() =>
      _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _password = TextEditingController();
  bool _hide = true;
  bool _understood = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  /// An account made with Google has no password: it confirms with Google.
  bool get _withGoogle => ProfileStore.instance.profile.value?.hasPassword == false;

  bool get _ready => _understood && (_withGoogle || _password.text.isNotEmpty) && !_busy;

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
    });

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    try {
      final Map<String, dynamic> body;
      if (_withGoogle) {
        final idToken = await AuthService.instance.googleIdTokenForConfirm();
        if (idToken == null) return; // closed Google's sheet: nothing happens
        body = {'googleIdToken': idToken};
      } else {
        body = {'password': _password.text};
      }
      final res = await AuthService.instance.authorizedPost('/me/delete', body);

      if (res.statusCode != 202 && res.statusCode != 200) {
        final d = decodeJson(res.body);
        final wrongPassword = d['code'] == 'invalid_credentials' ||
            d['code'] == 'invalid_current_password';
        throw AuthException(
          wrongPassword
              ? 'That password is not correct. Nothing was deleted.'
              : problemMessage(d, res.statusCode),
        );
      }

      // The server accepted the request. Now clear everything on this phone.
      final accountId = UserScope.currentId;
      if (accountId != null) {
        await BackupKeyStore(const SecureKeyValueStore()).delete(accountId);
      }
      await DatabaseService.deleteAllLocalData();

      // Disable the app lock and cancel any scheduled reminder.
      await AppLockService.instance.reset();
      await ReminderService.instance.clear();

      // Remove this account's settings only. Other accounts on the phone and
      // the phone's own settings (theme, language) stay.
      final prefs = ref.read(sharedPreferencesProvider);
      final id = UserScope.currentId;
      if (id != null) {
        for (final key in prefs.getKeys().toList()) {
          if (UserScope.belongsTo(key, id)) await prefs.remove(key);
        }
      }

      ConsentService.instance.clear();
      await WidgetBridge.instance.clear();
      await AuthService.instance.logout();

      navigator.popUntil((r) => r.isFirst);
      widget.onSignedOut();

      messenger.showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 8),
          content: Text(
            'Your account is scheduled for deletion and your data '
            'on this phone was cleared. Server data is removed within 7 days.',
          ),
        ),
      );
    } on SessionExpiredException {
      navigator.popUntil((r) => r.isFirst);
      widget.onSignedOut();
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error =
              'Something went wrong. Nothing was deleted. Please try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    Widget point(String s) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('•  '),
          Expanded(child: Text(s)),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Delete account')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Icon(Symbols.warning_rounded, size: 40, color: scheme.error),
            const SizedBox(height: 12),
            Text('This cannot be undone', style: text.titleLarge),
            const SizedBox(height: 12),
            point(
              'You will be signed out and cannot sign in again with this account.',
            ),
            point(
              'Your account and the data MindPal keeps on its server are '
              'removed within 7 days.',
            ),
            point(
              'Your journal entries, reflections and settings on this phone '
              'are erased now. They cannot be recovered.',
            ),
            const SizedBox(height: 16),
            if (_withGoogle)
              Text(
                'You sign in with Google. When you tap Delete, Google will ask '
                'you to confirm that it is you.',
                style: text.bodyMedium,
              )
            else
              TextField(
              controller: _password,
              obscureText: _hide,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Enter your password to confirm',
                suffixIcon: IconButton(
                  tooltip: _hide ? 'Show password' : 'Hide password',
                  icon: Icon(
                    _hide
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: () => setState(() => _hide = !_hide),
                ),
              ),
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _understood,
              onChanged: _busy
                  ? null
                  : (v) => setState(() => _understood = v ?? false),
              title: const Text(
                'I understand my account and entries will be '
                'deleted permanently.',
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_error!, style: TextStyle(color: scheme.error)),
              ),
            SizedBox(
              height: 52,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                ),
                onPressed: _ready ? _delete : null,
                child: _busy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Delete my account'),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy ? null : () => Navigator.of(context).pop(),
              child: const Text('Keep my account'),
            ),
          ],
        ),
      ),
    );
  }
}
