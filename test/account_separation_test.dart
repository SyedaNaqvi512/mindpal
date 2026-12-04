import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/core/database/legacy_files.dart';
import 'package:mindpal/core/key_value_store.dart';
import 'package:mindpal/core/scope_handlers.dart';
import 'package:mindpal/core/user_scope.dart';
import 'package:mindpal/core/widgets/app_backdrop.dart';
import 'package:mindpal/features/applock/screens/lock_screen.dart';
import 'package:mindpal/features/applock/models/app_lock_logic.dart';
import 'package:mindpal/features/applock/services/app_lock_service.dart';
import 'package:mindpal/features/auth/services/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const a = '11111111-aaaa-4aaa-8aaa-111111111111';
const b = '22222222-bbbb-4bbb-8bbb-222222222222';

class Recorder implements ScopeHandler {
  Recorder(this.name, this.log, {this.legacy = false});
  final String name;
  final List<String> log;
  final bool legacy;
  @override
  Future<bool> hasLegacy() async => legacy;
  @override
  Future<void> onEnter(String userId, {required bool adoptLegacy}) async =>
      log.add('$name enter $userId adopt=$adoptLegacy');
  @override
  Future<void> onLeave() async => log.add('$name leave');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('UserScope', () {
    late MemoryKeyValueStore store;
    late List<String> log;

    setUp(() {
      store = MemoryKeyValueStore();
      UserScope.resetForTest(store: store);
      log = [];
    });
    tearDown(() => UserScope.resetForTest());

    test('nobody is signed in at first, and keys are plain', () {
      expect(UserScope.currentId, isNull);
      expect(UserScope.key('reminder_on'), 'reminder_on');
    });

    test('entering an account opens its space and scopes the keys', () async {
      UserScope.register(Recorder('db', log));
      await UserScope.enter(a);
      expect(UserScope.currentId, a);
      expect(UserScope.key('reminder_on'), 'reminder_on__$a');
      expect(log, ['db enter $a adopt=false']);
      expect(store.data['mindpal_current_user'], a);
    });

    test('entering the same account again does nothing', () async {
      UserScope.register(Recorder('db', log));
      await UserScope.enter(a);
      await UserScope.enter(a);
      expect(log.length, 1);
    });

    test('switching accounts closes the first before opening the second', () async {
      UserScope.register(Recorder('db', log));
      await UserScope.enter(a);
      await UserScope.enter(b);
      expect(log, ['db enter $a adopt=false', 'db leave', 'db enter $b adopt=false']);
      expect(UserScope.currentId, b);
    });

    test('leaving clears the account and what was saved', () async {
      UserScope.register(Recorder('db', log));
      await UserScope.enter(a);
      await UserScope.leave();
      expect(UserScope.currentId, isNull);
      expect(store.data.containsKey('mindpal_current_user'), isFalse);
      expect(UserScope.key('x'), 'x');
      expect(log.last, 'db leave');
    });

    test('data saved before accounts existed is offered for adoption', () async {
      UserScope.register(Recorder('db', log, legacy: true));
      UserScope.register(Recorder('lock', log));
      await UserScope.enter(a);
      expect(log, ['db enter $a adopt=true', 'lock enter $a adopt=true']);
    });

    test('a failing handler on leave does not stop the others', () async {
      UserScope.register(_Boom());
      UserScope.register(Recorder('db', log));
      await UserScope.enter(a);
      log.clear();
      await UserScope.leave();
      expect(log, ['db leave']);
    });

    test('ids that are not safe in a file name are refused', () async {
      for (final bad in ['', '../x', 'a/b', 'abc', 'a b c d e f g h', 'x' * 65, r'..\evil1234']) {
        expect(UserScope.isValidId(bad), isFalse, reason: bad);
        await expectLater(UserScope.enter(bad), throwsArgumentError, reason: bad);
      }
      expect(UserScope.isValidId(a), isTrue);
    });

    test('restore opens the account that was signed in last time', () async {
      store.data['mindpal_current_user'] = b;
      UserScope.register(Recorder('db', log));
      await UserScope.restore(fallbackId: a);
      expect(UserScope.currentId, b);
    });

    test('restore falls back to the account named by the saved login', () async {
      UserScope.register(Recorder('db', log));
      await UserScope.restore(fallbackId: a);
      expect(UserScope.currentId, a);
    });

    test('restore with nobody signed in opens nothing', () async {
      UserScope.register(Recorder('db', log));
      await UserScope.restore();
      expect(UserScope.currentId, isNull);
      expect(log, isEmpty);
    });

    test('a preference key belongs to exactly one account', () {
      expect(UserScope.belongsTo('reminder_on__$a', a), isTrue);
      expect(UserScope.belongsTo('reminder_on__$a', b), isFalse);
      expect(UserScope.belongsTo('reminder_on', a), isFalse);
    });
  });

  group('the app lock is per account', () {
    late MemoryKeyValueStore store;
    late AppLockService lock;

    setUp(() {
      store = MemoryKeyValueStore();
      lock = AppLockService.forTest(store);
    });

    Future<void> setUpLock(String id, String pin) async {
      await lock.switchUser(id);
      await lock.setPin(pin);
      await lock.saveRecovery(['q1', 'q2', 'q3'], ['one', 'two', 'three']);
      await lock.setBiometric(true);
      await lock.enable();
    }

    test('nobody signed in: no lock', () async {
      await lock.load();
      expect(lock.enabled, isFalse);
    });

    test('account A has a PIN, account B has none', () async {
      await setUpLock(a, '1234');
      expect(lock.enabled, isTrue);
      expect(lock.biometricEnabled, isTrue);

      await lock.switchUser(b);
      expect(lock.enabled, isFalse);
      expect(lock.biometricEnabled, isFalse);
      expect(await lock.recoveryQuestionIds(), isEmpty);
      expect((await lock.verifyPin('1234')).ok, isFalse);
    });

    test('each account keeps its own PIN', () async {
      await setUpLock(a, '1111');
      await setUpLock(b, '2222');
      await lock.switchUser(a);
      expect((await lock.verifyPin('1111')).ok, isTrue);
      expect((await lock.verifyPin('2222')).ok, isFalse);
      await lock.switchUser(b);
      expect((await lock.verifyPin('2222')).ok, isTrue);
      expect((await lock.verifyPin('1111')).ok, isFalse);
    });

    test('signing out and in again brings the same lock back', () async {
      await setUpLock(a, '1234');
      lock.unload();
      expect(lock.enabled, isFalse);
      await lock.switchUser(a);
      expect(lock.enabled, isTrue);
      expect((await lock.verifyPin('1234')).ok, isTrue);
    });

    test('wrong tries on one account do not lock the other', () async {
      await setUpLock(a, '1111');
      await setUpLock(b, '2222');
      await lock.switchUser(a);
      for (var i = 0; i < 6; i++) {
        await lock.verifyPin('0000');
      }
      await lock.switchUser(b);
      final r = await lock.verifyPin('2222');
      expect(r.ok, isTrue);
    });

    test('recovery answers are per account', () async {
      await setUpLock(a, '1111');
      await lock.switchUser(b);
      expect((await lock.verifyRecovery(['one', 'two', 'three'])).ok, isFalse);
      await lock.switchUser(a);
      expect((await lock.verifyRecovery(['one', 'two', 'three'])).ok, isTrue);
    });

    test('reset removes only this account\'s lock', () async {
      await setUpLock(a, '1111');
      await setUpLock(b, '2222');
      await lock.switchUser(a);
      await lock.reset();
      expect(lock.enabled, isFalse);
      await lock.switchUser(b);
      expect(lock.enabled, isTrue);
      expect((await lock.verifyPin('2222')).ok, isTrue);
    });

    test('a lock saved before accounts existed goes to the first account', () async {
      // The old way: plain key names.
      store.data['applock_enabled'] = '1';
      store.data['applock_pin'] = hashSecret('4321');
      store.data['applock_bio'] = '1';
      expect(await lock.hasLegacy(), isTrue);

      await lock.switchUser(a, adoptLegacy: true);
      expect(lock.enabled, isTrue);
      expect(lock.biometricEnabled, isTrue);
      expect((await lock.verifyPin('4321')).ok, isTrue);
      expect(await lock.hasLegacy(), isFalse); // moved, not copied

      await lock.switchUser(b);
      expect(lock.enabled, isFalse);
    });

    test('adopting never overwrites an account that already has a lock', () async {
      await setUpLock(a, '1111');
      store.data['applock_enabled'] = '1';
      store.data['applock_pin'] = hashSecret('9999');
      await lock.switchUser(a, adoptLegacy: true);
      expect((await lock.verifyPin('1111')).ok, isTrue);
      expect((await lock.verifyPin('9999')).ok, isFalse);
    });
  });

  group('legacy database file', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('mindpal_db_test'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('moves the file and its journal files', () async {
      File('${dir.path}/mindpal.db').writeAsStringSync('journal');
      File('${dir.path}/mindpal.db-journal').writeAsStringSync('j');
      final moved = await moveLegacyDatabase(dir, 'mindpal.db', 'mindpal_$a.db');
      expect(moved, isTrue);
      expect(File('${dir.path}/mindpal.db').existsSync(), isFalse);
      expect(File('${dir.path}/mindpal_$a.db').readAsStringSync(), 'journal');
      expect(File('${dir.path}/mindpal_$a.db-journal').existsSync(), isTrue);
    });

    test('never overwrites an existing account database', () async {
      File('${dir.path}/mindpal.db').writeAsStringSync('old');
      File('${dir.path}/mindpal_$a.db').writeAsStringSync('mine');
      expect(await moveLegacyDatabase(dir, 'mindpal.db', 'mindpal_$a.db'), isFalse);
      expect(File('${dir.path}/mindpal_$a.db').readAsStringSync(), 'mine');
      expect(File('${dir.path}/mindpal.db').existsSync(), isTrue);
    });

    test('nothing to move is not an error', () async {
      expect(await moveLegacyDatabase(dir, 'mindpal.db', 'mindpal_$a.db'), isFalse);
    });

    test('two accounts end up with two separate files', () async {
      File('${dir.path}/mindpal.db').writeAsStringSync('A journal');
      await moveLegacyDatabase(dir, 'mindpal.db', 'mindpal_$a.db');
      File('${dir.path}/mindpal_$b.db').writeAsStringSync('B journal');
      expect(File('${dir.path}/mindpal_$a.db').readAsStringSync(), 'A journal');
      expect(File('${dir.path}/mindpal_$b.db').readAsStringSync(), 'B journal');
    });
  });

  group('preferences per account', () {
    test('old reminder settings are given to the first account, once', () async {
      SharedPreferences.setMockInitialValues({
        'reminder_on': true,
        'reminder_minutes': 1230,
        'quote_on': true,
        'suggestion_dismissed_7': true,
        'theme': 'roseCream',
        'learn_language': 'ur',
      });
      final prefs = await SharedPreferences.getInstance();
      await PrefsScopeHandler().onEnter(a, adoptLegacy: true);
      expect(prefs.getBool('reminder_on__$a'), isTrue);
      expect(prefs.getInt('reminder_minutes__$a'), 1230);
      expect(prefs.getBool('suggestion_dismissed_7__$a'), isTrue);
      expect(prefs.containsKey('reminder_on'), isFalse);
      // Phone settings are not touched.
      expect(prefs.getString('theme'), 'roseCream');
      expect(prefs.getString('learn_language'), 'ur');

      await PrefsScopeHandler().onEnter(b, adoptLegacy: true);
      expect(prefs.containsKey('reminder_on__$b'), isFalse);
    });

    test('without adoption nothing moves', () async {
      SharedPreferences.setMockInitialValues({'reminder_on': true});
      final prefs = await SharedPreferences.getInstance();
      await PrefsScopeHandler().onEnter(a, adoptLegacy: false);
      expect(prefs.getBool('reminder_on'), isTrue);
    });
  });

  group('the account id inside a login token', () {
    String token(String payloadJson) {
      String b64(String s) => base64Url.encode(utf8.encode(s)).replaceAll('=', '');
      return '${b64('{"alg":"HS256"}')}.${b64(payloadJson)}.sig';
    }

    test('is read from the sub claim', () {
      expect(jwtSubject(token('{"sub":"$a","exp":1}')), a);
    });

    test('bad tokens give null', () {
      expect(jwtSubject('nonsense'), isNull);
      expect(jwtSubject('a.b.c'), isNull);
      expect(jwtSubject(token('{"exp":1}')), isNull);
      expect(jwtSubject(token('{"sub":"../../etc"}')), isNull);
      expect(jwtSubject(token('{"sub":5}')), isNull);
    });
  });

  group('the PIN screen', () {
    testWidgets('draws the look background instead of plain black', (t) async {
      UserScope.resetForTest();
      await t.pumpWidget(MaterialApp(
        theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.purple)),
        home: LockScreen(onUnlocked: () {}),
      ));
      expect(find.byType(AppBackdrop), findsOneWidget);
      expect(find.text('Enter your PIN'), findsOneWidget);
    });
  });
}

class _Boom implements ScopeHandler {
  @override
  Future<bool> hasLegacy() async => false;
  @override
  Future<void> onEnter(String userId, {required bool adoptLegacy}) async {}
  @override
  Future<void> onLeave() async => throw StateError('boom');
}
