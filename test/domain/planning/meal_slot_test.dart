import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/planning/meal_plan.dart';

/// The meal slots, and the order they are in (spec §5.6).
///
/// `MealSlot` is one of the three places the slot set is written down — the
/// other two being the spec and the `meal_slot` CHECK constraint, which
/// `supabase/tests/schema_guards.sql` executes. This pins the half the Dart
/// side owns: that every slot can be named on screen, and that the order is
/// the order a day is eaten in.
///
/// The order is load-bearing rather than cosmetic. Declaration order is what
/// the day screen, every destination picker and a saved week's sort all read,
/// so an accidental reorder moves meals on screen with nothing failing.
void main() {
  test('the day runs preworkout, breakfast, lunch, dinner, snacks', () {
    expect(MealSlot.values, <MealSlot>[
      MealSlot.preworkout,
      MealSlot.breakfast,
      MealSlot.lunch,
      MealSlot.dinner,
      MealSlot.snack,
    ]);
  });

  test('preworkout comes before breakfast', () {
    // Stated on its own because it is the whole of the request that added
    // this slot, and `values` above would still read plausibly if the two
    // were the other way round.
    expect(
      MealSlot.preworkout.index,
      lessThan(MealSlot.breakfast.index),
      reason: 'the day screen and every picker iterate values in this order',
    );
  });

  test('every slot has a label, and no two share one', () {
    final List<String> labels = MealSlot.values
        .map((MealSlot slot) => slot.label)
        .toList();

    expect(labels, <String>[
      'Preworkout',
      'Breakfast',
      'Lunch',
      'Dinner',
      'Snacks',
    ]);
    expect(
      labels.toSet(),
      hasLength(MealSlot.values.length),
      reason: 'two slots reading the same on screen cannot be told apart',
    );
    for (final String label in labels) {
      expect(label.trim(), isNotEmpty);
    }
  });

  test('a slot name is stable, because it is what gets stored', () {
    // The column and a saved week's JSON both hold `name`. Renaming a value
    // is therefore a data migration, not a rename — and this is the test that
    // says so to whoever tries it.
    //
    // If you are here because you added a slot, two things outside Dart need
    // it too: a new migration widening the `meal_slot` CHECK constraint, and
    // the hand-kept array in `supabase/tests/schema_guards.sql`, which
    // cannot read this enum and will otherwise keep testing the old set.
    expect(MealSlot.values.map((MealSlot slot) => slot.name), <String>[
      'preworkout',
      'breakfast',
      'lunch',
      'dinner',
      'snack',
    ]);
  });
}
