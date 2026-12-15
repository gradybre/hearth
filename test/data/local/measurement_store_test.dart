import 'package:drift/drift.dart' show QueryRow;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/local/food_store.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/data/local/measurement_store.dart';
import 'package:hearth/domain/measurement/measurement_choice.dart';
import 'package:hearth/domain/units/portion_measure.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/fixtures.dart';

void main() {
  late HearthDatabase db;
  late MeasurementStore store;
  final DateTime now = DateTime.utc(2026, 12, 15, 12);
  const String household = 'household-1';

  PortionMeasure chopped({double grams = 57}) => PortionMeasure(
    portion: Quantity.of(1, Units.cup),
    grams: grams,
    preparation: 'chopped',
    basis: EdibleBasis.loose,
    source: const MeasureSource(
      kind: MeasureSourceKind.curated,
      locator: 'usda-sr28:11252',
      version: 'SR28',
      displayName: 'USDA SR28',
    ),
  );

  MeasurementChoice choiceOf(
    PortionMeasure measure, {
    String ingredientId = 'line-1',
    String foodId = 'food-lettuce',
    String? against = 'chopped or torn',
  }) => MeasurementChoice(
    ingredientId: ingredientId,
    foodId: foodId,
    measure: measure,
    reviewedAt: now,
    againstPreparation: against,
  );

  setUp(() async {
    db = HearthDatabase.forTesting(NativeDatabase.memory());
    store = MeasurementStore(db);
    await FoodStore(db).upsert(
      aFood(
        'Lettuce, iceberg, raw',
        id: 'food-lettuce',
      ).withHousehold(household),
      updatedAt: now,
    );
    await FoodStore(db).upsert(
      aFood('Raisins', id: 'food-raisins').withHousehold(household),
      updatedAt: now,
    );
  });

  tearDown(() => db.close());

  group('a decision made for one line', () {
    test('comes back for that line, with its source intact', () async {
      await store.saveForLine(
        householdId: household,
        recipeId: 'recipe-1',
        choice: choiceOf(chopped()),
        updatedAt: now,
      );

      final Map<String, MeasurementChoice> back = await store.forRecipe(
        householdId: household,
        recipeId: 'recipe-1',
      );

      expect(back.keys, <String>['line-1']);
      final MeasurementChoice choice = back['line-1']!;
      expect(choice.measure.grams, 57);
      expect(choice.measure.preparation, 'chopped');
      expect(choice.measure.basis, EdibleBasis.loose);
      expect(choice.measure.source.locator, 'usda-sr28:11252');
      expect(choice.measure.source.version, 'SR28');
      expect(choice.againstPreparation, 'chopped or torn');
      expect(choice.scope, MeasurementScope.thisRecipe);
    });

    test('and still answers 114 g for two cups after the round trip', () async {
      await store.saveForLine(
        householdId: household,
        recipeId: 'recipe-1',
        choice: choiceOf(chopped()),
        updatedAt: now,
      );

      final MeasurementChoice choice = (await store.forRecipe(
        householdId: household,
        recipeId: 'recipe-1',
      ))['line-1']!;

      expect(choice.measure.gramsFor(Quantity.of(2, Units.cup)), 114);
    });

    test('does not leak into another recipe', () async {
      await store.saveForLine(
        householdId: household,
        recipeId: 'recipe-1',
        choice: choiceOf(chopped()),
        updatedAt: now,
      );

      expect(
        await store.forRecipe(householdId: household, recipeId: 'recipe-2'),
        isEmpty,
      );
    });

    test('does not leak into another household', () async {
      await store.saveForLine(
        householdId: household,
        recipeId: 'recipe-1',
        choice: choiceOf(chopped()),
        updatedAt: now,
      );

      expect(
        await store.forRecipe(householdId: 'other', recipeId: 'recipe-1'),
        isEmpty,
      );
    });

    test('two lines of one recipe keep separate answers', () async {
      // The case that breaks anything keyed on position: two lettuce lines,
      // different cuts, in one recipe.
      await store.saveForLine(
        householdId: household,
        recipeId: 'recipe-1',
        choice: choiceOf(chopped()),
        updatedAt: now,
      );
      await store.saveForLine(
        householdId: household,
        recipeId: 'recipe-1',
        choice: choiceOf(
          chopped(grams: 72).copyShredded(),
          ingredientId: 'line-2',
        ),
        updatedAt: now,
      );

      final Map<String, MeasurementChoice> back = await store.forRecipe(
        householdId: household,
        recipeId: 'recipe-1',
      );

      expect(back['line-1']!.measure.grams, 57);
      expect(back['line-2']!.measure.grams, 72);
    });

    test(
      'reviewing again replaces the answer rather than duplicating',
      () async {
        final String first = await store.saveForLine(
          householdId: household,
          recipeId: 'recipe-1',
          choice: choiceOf(chopped()),
          updatedAt: now,
        );
        final String second = await store.saveForLine(
          householdId: household,
          recipeId: 'recipe-1',
          choice: choiceOf(chopped(grams: 72)),
          updatedAt: now.add(const Duration(minutes: 1)),
        );

        // Derived, so both phones and both reviews land on one row.
        expect(first, second);
        final Map<String, MeasurementChoice> back = await store.forRecipe(
          householdId: household,
          recipeId: 'recipe-1',
        );
        expect(back, hasLength(1));
        expect(back['line-1']!.measure.grams, 72);
      },
    );
  });

  group('a decision remembered for the household', () {
    test('answers for the food without naming a recipe', () async {
      await store.rememberForHousehold(
        householdId: household,
        choice: choiceOf(chopped()),
        updatedAt: now,
      );

      final List<PortionMeasure> rules = await store.householdRulesFor(
        householdId: household,
        foodId: 'food-lettuce',
      );

      expect(rules, hasLength(1));
      expect(rules.single.grams, 57);
    });

    test('is not returned as a recipe answer', () async {
      await store.rememberForHousehold(
        householdId: household,
        choice: choiceOf(chopped()),
        updatedAt: now,
      );

      expect(
        await store.forRecipe(householdId: household, recipeId: 'recipe-1'),
        isEmpty,
        reason: 'a household rule is evidence, not a decision about this line',
      );
    });

    test('two forms of one food coexist rather than overwrite', () async {
      await store.rememberForHousehold(
        householdId: household,
        choice: choiceOf(chopped()),
        updatedAt: now,
      );
      await store.rememberForHousehold(
        householdId: household,
        choice: choiceOf(chopped(grams: 72).copyShredded()),
        updatedAt: now,
      );

      final List<PortionMeasure> rules = await store.householdRulesFor(
        householdId: household,
        foodId: 'food-lettuce',
      );

      expect(rules, hasLength(2));
      expect(
        rules.map((PortionMeasure m) => m.grams),
        containsAll(<double>[57, 72]),
      );
    });

    test('never transfers to another food', () async {
      await store.rememberForHousehold(
        householdId: household,
        choice: choiceOf(chopped()),
        updatedAt: now,
      );

      expect(
        await store.householdRulesFor(
          householdId: household,
          foodId: 'food-raisins',
        ),
        isEmpty,
      );
    });

    test('never transfers to another household', () async {
      await store.rememberForHousehold(
        householdId: household,
        choice: choiceOf(chopped()),
        updatedAt: now,
      );

      expect(
        await store.householdRulesFor(
          householdId: 'other',
          foodId: 'food-lettuce',
        ),
        isEmpty,
      );
    });
  });

  group('forgetting', () {
    test('stops answering, and is a soft delete', () async {
      final String id = await store.rememberForHousehold(
        householdId: household,
        choice: choiceOf(chopped()),
        updatedAt: now,
      );

      await store.forget(id: id, updatedAt: now.add(const Duration(days: 1)));

      expect(
        await store.householdRulesFor(
          householdId: household,
          foodId: 'food-lettuce',
        ),
        isEmpty,
      );
      // The row is still there to travel to the other phone. An absence
      // cannot cross a sync; a tombstone can.
      final int rows = await db
          .customSelect('SELECT COUNT(*) AS c FROM ingredient_measurements')
          .map((QueryRow r) => r.read<int>('c'))
          .getSingle();
      expect(rows, 1);
    });

    test('and remembering it again revives the same row', () async {
      final String id = await store.rememberForHousehold(
        householdId: household,
        choice: choiceOf(chopped()),
        updatedAt: now,
      );
      await store.forget(id: id, updatedAt: now);

      final String again = await store.rememberForHousehold(
        householdId: household,
        choice: choiceOf(chopped()),
        updatedAt: now.add(const Duration(days: 2)),
      );

      expect(again, id);
      expect(
        await store.householdRulesFor(
          householdId: household,
          foodId: 'food-lettuce',
        ),
        hasLength(1),
      );
    });
  });

  group('what the database itself refuses', () {
    test('a weight of zero never lands', () async {
      await expectLater(
        store.saveForLine(
          householdId: household,
          recipeId: 'recipe-1',
          choice: choiceOf(chopped(grams: 0)),
          updatedAt: now,
        ),
        throwsA(anything),
        reason: 'a confident zero is the failure this area exists to stop',
      );
    });

    test('a negative weight never lands', () async {
      await expectLater(
        store.saveForLine(
          householdId: household,
          recipeId: 'recipe-1',
          choice: choiceOf(chopped(grams: -5)),
          updatedAt: now,
        ),
        throwsA(anything),
      );
    });
  });
}

extension on PortionMeasure {
  /// The same row, said to be shredded instead.
  PortionMeasure copyShredded() => PortionMeasure(
    portion: portion,
    grams: grams,
    preparation: 'shredded',
    basis: basis,
    isApproximate: isApproximate,
    source: source,
  );
}
