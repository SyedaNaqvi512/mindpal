import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/core/theme/app_palette.dart';
import 'package:mindpal/core/theme/app_theme.dart';
import 'package:mindpal/features/backup/models/backup_errors.dart';
import 'package:mindpal/features/backup/screens/backup_screen.dart';
import 'package:mindpal/features/backup/screens/backup_setup_screen.dart';
import 'package:mindpal/features/backup/services/backup_crypto.dart';

import 'backup_fakes.dart';

final _now = DateTime(2026, 12, 6, 18, 0);

Widget _app(Widget home) => MaterialApp(
      theme: AppTheme.build(AppPalette.lavenderDream),
      home: home,
    );


/// A tall test screen, so a long page builds all its children (a ListView only
/// builds what is near the visible part).
void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Future<void> _open(WidgetTester tester, FakePhone phone) async {
  _tall(tester);
  await tester.pumpWidget(_app(BackupScreen(service: phone.service, now: () => _now)));
  await tester.pumpAndSettle();
}

void main() {
  group('Backup screen', () {
    testWidgets('before setup it explains and offers to set up', (tester) async {
      await _open(tester, FakePhone(FakeBackupApi()));
      expect(find.text('Your journal is only on this phone'), findsOneWidget);
      expect(find.text('Set up backup'), findsOneWidget);
      expect(find.text('Back up now'), findsNothing);
      expect(find.textContaining('MindPal can not read it'), findsOneWidget);
    });

    testWidgets('on a new phone with an existing backup it offers to restore', (tester) async {
      final api = FakeBackupApi()
        ..bytes = Uint8List(2048)
        ..revision = 3
        ..updatedAt = DateTime(2026, 12, 5, 21, 0);
      await _open(tester, FakePhone(api));
      expect(find.text('We found a backup of your account'), findsOneWidget);
      expect(find.textContaining('Saved yesterday at 9:00 pm, 2 KB'), findsOneWidget);
      expect(find.text('Restore backup'), findsOneWidget);
      expect(find.text('Start a new backup instead'), findsOneWidget);
      expect(find.text('Set up backup'), findsNothing);
    });

    testWidgets('when backup is on it shows the last backup and the actions', (tester) async {
      final api = FakeBackupApi()
        ..bytes = Uint8List(2048)
        ..revision = 2;
      final phone = FakePhone(api);
      await phone.keyStore.save(
        accA,
        BackupKeys(dek: Uint8List(32), slots: const {}),
      );
      await phone.keyStore.saveBackupState(accA, revision: 2, at: DateTime(2026, 12, 6, 17, 0));

      await _open(tester, phone);

      expect(find.text('Backup is on'), findsOneWidget);
      expect(find.text('Last backup: today at 5:00 pm'), findsOneWidget);
      expect(find.text('Back up now'), findsOneWidget);
      expect(find.text('Restore from backup'), findsOneWidget);
      expect(find.text('Change passphrase'), findsOneWidget);
      expect(find.text('Delete cloud backup'), findsOneWidget);
      expect(find.textContaining('A newer backup from another phone'), findsNothing);
    });

    testWidgets('it warns when another phone saved a newer backup', (tester) async {
      final api = FakeBackupApi()
        ..bytes = Uint8List(2048)
        ..revision = 5;
      final phone = FakePhone(api);
      await phone.keyStore.save(accA, BackupKeys(dek: Uint8List(32), slots: const {}));
      await phone.keyStore.saveBackupState(accA, revision: 2, at: DateTime(2026, 12, 1));

      await _open(tester, phone);
      expect(find.textContaining('A newer backup from another phone'), findsOneWidget);
    });

    testWidgets('a server problem shows a message and a retry button', (tester) async {
      final api = FakeBackupApi()..failNext = const BackupServerException('The server is busy.');
      await _open(tester, FakePhone(api));
      expect(find.text('The server is busy.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Your journal is only on this phone'), findsOneWidget);
    });

    testWidgets('Set up backup opens the passphrase page', (tester) async {
      await _open(tester, FakePhone(FakeBackupApi()));
      await tester.tap(find.text('Set up backup'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a passphrase'), findsOneWidget);
    });
  });

  group('Passphrase page', () {
    Future<FilledButton> button(WidgetTester tester) async =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue'));

    testWidgets('Continue stays off until the passphrase is long enough and repeated', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(BackupSetupScreen(service: FakePhone(FakeBackupApi()).service)));
      expect((await button(tester)).onPressed, isNull);

      final boxes = find.byType(TextFormField);
      await tester.enterText(boxes.at(0), 'short');
      await tester.enterText(boxes.at(1), 'short');
      await tester.pump();
      expect((await button(tester)).onPressed, isNull); // too short

      await tester.enterText(boxes.at(0), 'blue-door-cloud-17');
      await tester.pump();
      expect((await button(tester)).onPressed, isNull); // does not match

      await tester.enterText(boxes.at(1), 'blue-door-cloud-17');
      await tester.pump();
      expect((await button(tester)).onPressed, isNotNull);
    });

    testWidgets('the checklist shows what is missing', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(BackupSetupScreen(service: FakePhone(FakeBackupApi()).service)));
      expect(find.text('At least 10 characters'), findsOneWidget);
      expect(find.text('Both boxes match'), findsOneWidget);
      expect(find.textContaining('can not reset this passphrase'), findsOneWidget);
    });

    testWidgets('a weak passphrase that is long is still refused', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(BackupSetupScreen(service: FakePhone(FakeBackupApi()).service)));
      final boxes = find.byType(TextFormField);
      await tester.enterText(boxes.at(0), 'aaaaaaaaaaaa');
      await tester.enterText(boxes.at(1), 'aaaaaaaaaaaa');
      await tester.pump();
      expect((await button(tester)).onPressed, isNull);
    });
  });

  group('Recovery key page', () {
    final keys = NewBackupKeys(
      keys: BackupKeys(dek: Uint8List(32), slots: const {}),
      recoveryKey: 'ABCD-EFGH-IJKL-MNOP-QRST-UVWX-YZ23-4567',
    );

    testWidgets('shows the key in two lines and keeps the button off until it is saved', (tester) async {
      final phone = FakePhone(FakeBackupApi());
      _tall(tester);
      await tester.pumpWidget(_app(RecoveryKeyScreen(service: phone.service, keys: keys)));

      expect(find.text('ABCD  EFGH  IJKL  MNOP'), findsOneWidget);
      expect(find.text('QRST  UVWX  YZ23  4567'), findsOneWidget);
      expect(find.text('Copy the key'), findsOneWidget);
      expect(find.textContaining('shown only once'), findsOneWidget);

      FilledButton on() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Turn on backup'));
      expect(on().onPressed, isNull);

      await tester.tap(find.byType(CheckboxListTile));
      await tester.pump();
      expect(on().onPressed, isNotNull);
    });

    testWidgets('going back asks first, because the key is shown only once', (tester) async {
      final phone = FakePhone(FakeBackupApi());
      _tall(tester);
      await tester.pumpWidget(_app(Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<bool>(builder: (_) => RecoveryKeyScreen(service: phone.service, keys: keys)),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Leave without saving the key?'), findsOneWidget);

      await tester.tap(find.text('Stay'));
      await tester.pumpAndSettle();
      expect(find.text('Save this key now'), findsOneWidget);
    });
  });

  group('Time of the last backup', () {
    test('is read back as the same local time that was saved', () async {
      final phone = FakePhone(FakeBackupApi());
      final at = DateTime(2026, 12, 6, 17, 0);
      await phone.keyStore.saveBackupState(accA, revision: 1, at: at);
      final back = await phone.keyStore.loadLastBackupAt(accA);
      expect(back, at);
      expect(back!.hour, 17);
    });
  });
}
