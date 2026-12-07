import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/features/backup/services/backup_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;
  late int applied;

  BackupPrefs make({bool account = true}) => BackupPrefs(
        prefs: () async => prefs,
        keyOf: (b) => '${b}__acc',
        hasAccount: () => account,
        onApplied: () => applied++,
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    applied = 0;
  });

  test('reads the account settings', () async {
    await prefs.setString('theme__acc', 'midnightLavender');
    await prefs.setBool('reduce_motion__acc', true);
    await prefs.setString('learn_language__acc', 'ur');
    expect(await make().read(), {
      'theme': 'midnightLavender',
      'reduce_motion': 'true',
      'learn_language': 'ur',
    });
  });

  test('reads nothing when nothing was chosen', () async {
    expect(await make().read(), isEmpty);
  });

  test('does not read other accounts or the phone-wide copy', () async {
    await prefs.setString('theme', 'skyMist');
    await prefs.setString('theme__other', 'roseCream');
    expect(await make().read(), isEmpty);
  });

  test('a theme this version does not know is not backed up', () async {
    await prefs.setString('theme__acc', 'neonPink');
    expect(await make().read(), isEmpty);
  });

  test('apply writes the account keys and the phone-wide last used', () async {
    await make().apply({'theme': 'skyMist', 'reduce_motion': 'false', 'learn_language': 'en'});
    expect(prefs.getString('theme__acc'), 'skyMist');
    expect(prefs.getString('theme'), 'skyMist');
    expect(prefs.getBool('reduce_motion__acc'), false);
    expect(prefs.getBool('reduce_motion'), false);
    expect(prefs.getString('learn_language__acc'), 'en');
    expect(applied, 1);
  });

  test('apply ignores values it does not understand', () async {
    await make().apply({
      'theme': 'neonPink',
      'reduce_motion': 'maybe',
      'learn_language': 'fr',
      'unknown_key': 'x',
    });
    expect(prefs.getKeys(), isEmpty);
    expect(applied, 0);
  });

  test('apply with nothing does nothing', () async {
    await make().apply({});
    expect(applied, 0);
  });

  test('without an account the phone-wide copy is not written', () async {
    await make(account: false).apply({'theme': 'roseCream'});
    expect(prefs.getString('theme__acc'), 'roseCream');
    expect(prefs.containsKey('theme'), isFalse);
  });

  test('a backup and restore of settings is lossless', () async {
    await prefs.setString('theme__acc', 'roseCream');
    await prefs.setBool('reduce_motion__acc', true);
    final saved = await make().read();

    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    await make().apply(saved);
    expect(await make().read(), saved);
  });
}
