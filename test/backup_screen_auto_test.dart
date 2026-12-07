import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/core/theme/app_palette.dart';
import 'package:mindpal/core/theme/app_theme.dart';
import 'package:mindpal/features/backup/screens/backup_screen.dart';
import 'package:mindpal/features/backup/services/backup_crypto.dart';

import 'backup_fakes.dart';

final _now = DateTime(2026, 12, 6, 18, 0);

Future<FakePhone> _phoneWithBackupOn({Map<String, List<Map<String, Object?>>>? tables}) async {
  final api = FakeBackupApi()
    ..bytes = Uint8List(2048)
    ..revision = 2
    ..updatedAt = DateTime(2026, 12, 6, 17, 0);
  final phone = FakePhone(api, db: FakeBackupDb(tables));
  await phone.keyStore.save(accA, BackupKeys(dek: Uint8List(32), slots: const {}));
  await phone.keyStore.saveBackupState(accA, revision: 2, at: DateTime(2026, 12, 6, 17, 0));
  return phone;
}


/// A tall test screen, so a long page builds all its children (a ListView only
/// builds what is near the visible part).
void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Future<void> _open(WidgetTester tester, FakePhone phone) async {
  _tall(tester);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.build(AppPalette.lavenderDream),
    home: BackupScreen(service: phone.service, now: () => _now),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the automatic backup switch, off by default', (tester) async {
    await _open(tester, await _phoneWithBackupOn());
    expect(find.text('Automatic weekly backup'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isFalse);
  });

  testWidgets('turning it on is saved and confirmed', (tester) async {
    final phone = await _phoneWithBackupOn();
    await _open(tester, phone);

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();

    expect(find.text('Automatic backup is on.'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isTrue);
    expect(await phone.keyStore.loadAuto(accA), isTrue);
  });

  testWidgets('says so when the journal has changes that are not backed up', (tester) async {
    await _open(tester, await _phoneWithBackupOn(tables: sampleBackupTables()));
    expect(find.text('You have changes that are not backed up yet.'), findsOneWidget);
  });

  testWidgets('says nothing about changes when the journal is empty', (tester) async {
    await _open(tester, await _phoneWithBackupOn());
    expect(find.text('You have changes that are not backed up yet.'), findsNothing);
  });

  testWidgets('shows why the last automatic backup did not finish', (tester) async {
    final phone = await _phoneWithBackupOn();
    await phone.keyStore.saveAuto(accA, true);
    await phone.keyStore.saveAutoError(accA, 'No internet connection.');
    await _open(tester, phone);
    expect(find.textContaining('The last automatic backup did not finish. No internet connection.'), findsOneWidget);
  });

  testWidgets('an old error is hidden once automatic backup is off', (tester) async {
    final phone = await _phoneWithBackupOn();
    await phone.keyStore.saveAutoError(accA, 'No internet connection.');
    await _open(tester, phone);
    expect(find.textContaining('did not finish'), findsNothing);
  });
}
