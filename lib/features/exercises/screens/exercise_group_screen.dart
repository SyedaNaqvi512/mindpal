import 'package:flutter/material.dart';

import '../../../core/widgets/fade_slide_in.dart';
import '../../../core/widgets/motion_kit.dart';
import '../models/exercise_groups.dart';
import '../models/exercise_catalog.dart';
import '../widgets/exercise_card.dart';
import 'exercise_runner_screen.dart';

/// The exercises of one group, opened from the library.
class ExerciseGroupScreen extends StatelessWidget {
  const ExerciseGroupScreen({super.key, required this.group});

  final ExerciseGroup group;

  Future<void> _open(BuildContext context, ExerciseInfo info) =>
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ExerciseRunnerScreen(info: info)),
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = group.exercises;
    return Scaffold(
      appBar: AppBar(title: Text(group.title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Text(group.blurb, style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4)),
          const SizedBox(height: 12),
          for (var i = 0; i < items.length; i++)
            FadeSlideIn(
              press: true,
              delay: staggerDelay(i),
              child: ExerciseCard(info: items[i], onStart: () => _open(context, items[i])),
            ),
        ],
      ),
    );
  }
}
