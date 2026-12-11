import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/core/scope_handlers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('PrefsScopeHandler', () {
    test('copies old settings to the first account and removes the old keys',
        () async {
      SharedPreferences.setMockInitialValues({
        'reminder_on': true,
        'reminder_minutes': 540,
        'suggestion_dismissed_x': 'yes',
        'unrelated': 'keep',
      });
      await PrefsScopeHandler().onEnter('u1', adoptLegacy: true);
      final p = await SharedPreferences.getInstance();
      expect(p.getBool('reminder_on__u1'), isTrue);
      expect(p.getInt('reminder_minutes__u1'), 540);
      expect(p.getString('suggestion_dismissed_x__u1'), 'yes');
      expect(p.containsKey('reminder_on'), isFalse);
      expect(p.containsKey('suggestion_dismissed_x'), isFalse);
      expect(p.getString('unrelated'), 'keep');
    });

    test('does nothing when there is nothing to adopt', () async {
      SharedPreferences.setMockInitialValues({'reminder_on': true});
      await PrefsScopeHandler().onEnter('u2', adoptLegacy: false);
      final p = await SharedPreferences.getInstance();
      expect(p.getBool('reminder_on'), isTrue);
      expect(p.containsKey('reminder_on__u2'), isFalse);
    });

    test('never overwrites a value the account already has', () async {
      SharedPreferences.setMockInitialValues({
        'reminder_minutes': 540,
        'reminder_minutes__u1': 600,
      });
      await PrefsScopeHandler().onEnter('u1', adoptLegacy: true);
      final p = await SharedPreferences.getInstance();
      expect(p.getInt('reminder_minutes__u1'), 600);
    });

    test('has no legacy of its own and leaving is harmless', () async {
      final h = PrefsScopeHandler();
      expect(await h.hasLegacy(), isFalse);
      await h.onLeave();
    });
  });

  group('SettingsScopeHandler', () {
    test('copies theme, reduce motion and language to the first account',
        () async {
      SharedPreferences.setMockInitialValues({
        'theme': 'night',
        'reduce_motion': true,
        'learn_language': 'ur',
      });
      await SettingsScopeHandler().onEnter('u1', adoptLegacy: true);
      final p = await SharedPreferences.getInstance();
      expect(p.getString('theme__u1'), 'night');
      expect(p.getBool('reduce_motion__u1'), isTrue);
      expect(p.getString('learn_language__u1'), 'ur');
    });

    test('a second account starts fresh', () async {
      SharedPreferences.setMockInitialValues({'theme': 'night'});
      await SettingsScopeHandler().onEnter('u2', adoptLegacy: false);
      final p = await SharedPreferences.getInstance();
      expect(p.containsKey('theme__u2'), isFalse);
    });

    test('leaving an account reloads without throwing', () async {
      SharedPreferences.setMockInitialValues({});
      final h = SettingsScopeHandler();
      expect(await h.hasLegacy(), isFalse);
      await h.onLeave();
    });
  });
}
