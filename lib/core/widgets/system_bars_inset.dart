import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Keeps the app above the phone's own navigation bar (the three buttons or
/// the gesture line at the bottom). Without this, newer Android versions draw
/// the app under that bar and it hides the last buttons and rows.
///
/// The space is added once, here, for every screen, and then removed from
/// [MediaQuery] so that nothing below adds it a second time.
class SystemBarsInset extends StatelessWidget {
  const SystemBarsInset({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final bottom = mq.viewPadding.bottom;
    if (bottom <= 0) return child;

    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: MediaQuery(
          data: mq.copyWith(
            padding: mq.padding.copyWith(bottom: 0),
            viewPadding: mq.viewPadding.copyWith(bottom: 0),
            // The keyboard height includes the navigation bar; count it once.
            viewInsets: mq.viewInsets.copyWith(
              bottom: math.max(0, mq.viewInsets.bottom - bottom),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}
