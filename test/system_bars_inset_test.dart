import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/core/widgets/system_bars_inset.dart';

void main() {
  Widget app({required EdgeInsets bar, EdgeInsets keyboard = EdgeInsets.zero, required Widget child}) {
    return MaterialApp(
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: bar,
          viewPadding: bar,
          viewInsets: keyboard,
        ),
        child: SystemBarsInset(child: c!),
      ),
      home: child,
    );
  }

  testWidgets('the app stops above the phone navigation bar', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late MediaQueryData seen;
    await tester.pumpWidget(app(
      bar: const EdgeInsets.only(bottom: 48),
      child: Builder(builder: (context) {
        seen = MediaQuery.of(context);
        return const SizedBox.expand(key: Key('page'));
      }),
    ));

    expect(tester.getSize(find.byKey(const Key('page'))).height, 800 - 48);
    // Nothing below adds the space a second time.
    expect(seen.padding.bottom, 0);
    expect(seen.viewPadding.bottom, 0);
  });

  testWidgets('with no navigation bar nothing changes', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app(
      bar: EdgeInsets.zero,
      child: const SizedBox.expand(key: Key('page')),
    ));
    expect(tester.getSize(find.byKey(const Key('page'))).height, 800);
  });

  testWidgets('the keyboard height does not count the navigation bar twice', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late MediaQueryData seen;
    await tester.pumpWidget(app(
      bar: const EdgeInsets.only(bottom: 48),
      keyboard: const EdgeInsets.only(bottom: 348), // keyboard 300 + bar 48
      child: Builder(builder: (context) {
        seen = MediaQuery.of(context);
        return const SizedBox.expand();
      }),
    ));
    expect(seen.viewInsets.bottom, 300);
  });
}
