import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/features/exercises/models/exercise_catalog.dart';
import 'package:mindpal/features/exercises/models/exercise_groups.dart';

void main() {
  test('every exercise is in exactly one group', () {
    final seen = <String>[];
    for (final g in kExerciseGroups) {
      seen.addAll(g.exerciseIds);
    }
    expect(seen.toSet().length, seen.length, reason: 'an exercise is in two groups');
    expect(seen.toSet(), kExercises.map((e) => e.id).toSet());
  });

  test('every group has at least two exercises and a title', () {
    for (final g in kExerciseGroups) {
      expect(g.exercises.length, greaterThanOrEqualTo(2), reason: g.id);
      expect(g.title, isNotEmpty);
      expect(g.exercises.length, g.exerciseIds.length);
    }
  });

  test('groupOfExercise finds the group', () {
    expect(groupOfExercise(ExerciseIds.breathing)?.id, 'calm');
    expect(groupOfExercise(ExerciseIds.sort)?.id, 'untangle');
    expect(groupOfExercise('nope'), isNull);
  });
}
