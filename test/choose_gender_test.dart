import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/core/user_scope.dart';
import 'package:mindpal/features/auth/screens/choose_gender_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    UserScope.resetForTest();
  });

  Future<void> show(WidgetTester t, VoidCallback onDone) => t.pumpWidget(
        MaterialApp(home: ChooseGenderScreen(onDone: onDone)),
      );

  testWidgets('Continue stays off until a gender is chosen', (t) async {
    await show(t, () {});
    final button = find.widgetWithText(FilledButton, 'Continue');
    expect(button, findsOneWidget);
    expect(t.widget<FilledButton>(button).onPressed, isNull);
    await t.tap(find.text('Female'));
    await t.pump();
    expect(t.widget<FilledButton>(button).onPressed, isNotNull);
  });

  testWidgets('Skip for now carries on', (t) async {
    var done = false;
    await show(t, () => done = true);
    await t.tap(find.text('Skip for now'));
    await t.pumpAndSettle();
    expect(done, isTrue);
  });

  testWidgets('Prefer not to say carries on without asking the server', (t) async {
    var done = false;
    await show(t, () => done = true);
    await t.tap(find.text('Prefer not to say'));
    await t.pump();
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(done, isTrue);
  });
}
