import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/core/key_value_store.dart';
import 'package:mindpal/core/motion/motion.dart';
import 'package:mindpal/core/scope_handlers.dart';
import 'package:mindpal/core/theme/theme_controller.dart';
import 'package:mindpal/core/user_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';

const a = '11111111-aaaa-4aaa-8aaa-111111111111';
const b = '22222222-bbbb-4bbb-8bbb-222222222222';

class _HasLegacy implements ScopeHandler {
  // Like the real data: it is there for the first account only, because
  // adopting moves it.
  bool _taken = false;
  @override
  Future<bool> hasLegacy() async => !_taken;
  @override
  Future<void> onEnter(String userId, {required bool adoptLegacy}) async {
    if (adoptLegacy) _taken = true;
  }
  @override
  Future<void> onLeave() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  Future<void> start(Map<String, Object> initial, {bool legacy = false}) async {
    SharedPreferences.setMockInitialValues(initial);
    final prefs = await SharedPreferences.getInstance();
    UserScope.resetForTest(store: MemoryKeyValueStore());
    if (legacy) UserScope.register(_HasLegacy());
    UserScope.register(SettingsScopeHandler());
    container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    container.read(themeControllerProvider);
  }

  tearDown(() {
    container.dispose();
    UserScope.resetForTest();
    reduceMotionSetting.value = false;
  });

  test('each account keeps its own theme', () async {
    await start({});
    final c = container.read(themeControllerProvider.notifier);
    await UserScope.enter(a);
    await c.select(ThemeChoice.roseCream);
    await UserScope.leave();
    await UserScope.enter(b);
    expect(container.read(themeControllerProvider), ThemeChoice.lavenderDream);
    await c.select(ThemeChoice.skyMist);
    await UserScope.leave();
    await UserScope.enter(a);
    expect(container.read(themeControllerProvider), ThemeChoice.roseCream);
    await UserScope.leave();
    await UserScope.enter(b);
    expect(container.read(themeControllerProvider), ThemeChoice.skyMist);
  });

  test('signed out, the login screen shows the last theme used', () async {
    await start({});
    await UserScope.enter(a);
    await container.read(themeControllerProvider.notifier).select(ThemeChoice.roseCream);
    await UserScope.leave();
    expect(container.read(themeControllerProvider), ThemeChoice.roseCream);
  });

  test('the first account after the update keeps the phone theme, the next does not', () async {
    await start({'theme': 'midnightLavender'}, legacy: true);
    await UserScope.enter(a);
    expect(container.read(themeControllerProvider), ThemeChoice.midnightLavender);
    await UserScope.leave();
    await UserScope.enter(b);
    expect(container.read(themeControllerProvider), ThemeChoice.lavenderDream);
  });

  test('reduce motion is per account', () async {
    await start({});
    await UserScope.enter(a);
    await Motion.setReduced(true);
    await UserScope.leave();
    await UserScope.enter(b);
    expect(reduceMotionSetting.value, isFalse);
    await UserScope.leave();
    await UserScope.enter(a);
    expect(reduceMotionSetting.value, isTrue);
  });
}
