import 'package:flutter/widgets.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'exercise_catalog.dart';

/// A group of exercises that go together, so the library shows four tidy
/// choices instead of one long list.
class ExerciseGroup {
  const ExerciseGroup({
    required this.id,
    required this.title,
    required this.blurb,
    required this.icon,
    required this.exerciseIds,
  });

  final String id;
  final String title;

  /// When to reach for this group.
  final String blurb;
  final IconData icon;
  final List<String> exerciseIds;

  List<ExerciseInfo> get exercises => [
        for (final id in exerciseIds)
          if (exerciseById(id) != null) exerciseById(id)!,
      ];
}

const List<ExerciseGroup> kExerciseGroups = [
  ExerciseGroup(
    id: 'calm',
    title: 'Calm down',
    blurb: 'For when your body feels tense or your mind is racing.',
    icon: Symbols.air_rounded,
    exerciseIds: [
      ExerciseIds.breathing,
      ExerciseIds.grounding,
      ExerciseIds.bodyScan,
      ExerciseIds.stop,
    ],
  ),
  ExerciseGroup(
    id: 'untangle',
    title: 'Untangle a thought',
    blurb: 'For when one thought feels bigger or truer than it should.',
    icon: Symbols.balance_rounded,
    exerciseIds: [
      ExerciseIds.sort,
      ExerciseIds.scale,
      ExerciseIds.belief,
      ExerciseIds.thoughtRecord,
    ],
  ),
  ExerciseGroup(
    id: 'kind',
    title: 'Be kind to yourself',
    blurb: 'For when you are being hard on yourself.',
    icon: Symbols.favorite_rounded,
    exerciseIds: [
      ExerciseIds.gratitude,
      ExerciseIds.selfCompassion,
      ExerciseIds.anchor,
    ],
  ),
  ExerciseGroup(
    id: 'action',
    title: 'Take a small step',
    blurb: 'For when you want to move forward or check in with yourself.',
    icon: Symbols.flag_rounded,
    exerciseIds: [
      ExerciseIds.problemSolving,
      ExerciseIds.checkIn,
    ],
  ),
];

/// The group an exercise belongs to, or null.
ExerciseGroup? groupOfExercise(String exerciseId) {
  for (final g in kExerciseGroups) {
    if (g.exerciseIds.contains(exerciseId)) return g;
  }
  return null;
}
