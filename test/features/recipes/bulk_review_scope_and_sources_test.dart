import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/adapters/nutrition_source.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart' show pumpFrames;
import '../../support/fixtures.dart';
import 'match_resolution_harness.dart';

/// What bulk review knew and did not say (review F04).
///
/// Two separate losses at one call site. `findMatches` searched on an
/// ingredient's name and nothing else — no recipe kind, so a chilli's
/// "chicken" could be answered by a restaurant's chicken, the one case
/// `IngredientMatcher.matchable` exists to prevent one screen over. And it
/// took `.matches` off the `SearchOutcome` and dropped the rest, so a
/// nutrition source being down was indistinguishable from the household
/// simply not owning the food — while the single-pick sheet beside it has
/// told those two apart all along.
void main() {
  NutritionMatch asMatch(Food food) =>
      NutritionMatch(food: food, source: food.source, confidence: 1);

  Food menuChicken() => aFood(
    'Chicken',
    id: 'food-menu',
    brand: 'Chipotle',
    source: FoodSource.restaurant,
    servingOptions: <ServingOption>[
      aServing(amount: 100, unit: Units.gram, macros: const Macros(kcal: 180)),
    ],
  );

  Food lettuceWrap() => aFood(
    'Chicken',
    id: 'food-modifier',
    brand: 'Freddy\'s',
    source: FoodSource.restaurant,
    servingOptions: <ServingOption>[
      aServing(amount: 1, unit: Units.piece, macros: const Macros(kcal: -180)),
    ],
  ).asModifier();

  group('candidates are scoped to the recipe\'s own kitchen', () {
    testWidgets('a menu item does not answer a recipe you cook', (
      WidgetTester tester,
    ) async {
      final ResolutionHarness harness = await pumpResolution(
        tester,
        lines: '1 lb chicken',
        source: ResolutionSource(
          answers: <String, List<NutritionMatch>>{
            'chicken': <NutritionMatch>[asMatch(menuChicken())],
          },
        ),
      );
      expect(find.text('0 of 1 resolved'), findsOneWidget);
      expect(find.text('Chicken · Chipotle'), findsNothing);
      expect(harness.source.queries, contains('chicken'));
    });

    testWidgets('and it does answer a meal you ordered', (
      WidgetTester tester,
    ) async {
      final ResolutionHarness harness = await pumpResolution(
        tester,
        lines: '1 lb chicken',
        kind: RecipeKind.eatenOut,
        source: ResolutionSource(
          answers: <String, List<NutritionMatch>>{
            'chicken': <NutritionMatch>[asMatch(menuChicken())],
          },
        ),
      );
      expect(harness.source.queries, contains('chicken'));
      expect(find.text('1 of 1 resolved'), findsOneWidget);
      expect(find.text('Chicken · Chipotle'), findsOneWidget);
    });

    testWidgets('a modifier is never a candidate, in either kitchen', (
      WidgetTester tester,
    ) async {
      // It used to reach the row and be refused at apply time, as a generic
      // "that food is no longer available" — a deduction offered as an
      // ordinary match, then rejected with a message about availability.
      final ResolutionHarness harness = await pumpResolution(
        tester,
        lines: '1 lb chicken',
        kind: RecipeKind.eatenOut,
        source: ResolutionSource(
          answers: <String, List<NutritionMatch>>{
            'chicken': <NutritionMatch>[asMatch(lettuceWrap())],
          },
        ),
      );

      // Asked for and offered back, and refused where the candidates are
      // chosen rather than at apply time. Without this line the test would
      // pass just as happily if the stub were never asked at all — which is
      // how two of these passed for the wrong reason while I wrote them.
      expect(harness.source.queries, contains('chicken'));
      expect(find.text('0 of 1 resolved'), findsOneWidget);
    });
  });

  group('a source that could not be reached', () {
    testWidgets('is named, with a way to look again', (
      WidgetTester tester,
    ) async {
      await pumpResolution(
        tester,
        lines: '100 g olive oil',
        source: ResolutionSource(unreachableFor: <String>{'olive oil'}),
      );
      expect(find.byKey(const Key('match-review-unreachable')), findsOneWidget);
      expect(
        find.textContaining('Synthetic resolution fixture'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('match-review-retry')), findsOneWidget);
    });

    testWidgets('says nothing when the whole chain answered', (
      WidgetTester tester,
    ) async {
      await pumpResolution(
        tester,
        lines: '100 g olive oil',
        source: ResolutionSource(),
      );
      // Nothing was found, which is a different thing and already visible as
      // an unresolved row.
      expect(find.text('0 of 1 resolved'), findsOneWidget);
      expect(find.byKey(const Key('match-review-unreachable')), findsNothing);
    });

    testWidgets('looking again asks the chain a second time', (
      WidgetTester tester,
    ) async {
      final ResolutionHarness harness = await pumpResolution(
        tester,
        lines: '100 g olive oil',
        source: ResolutionSource(unreachableFor: <String>{'olive oil'}),
      );
      expect(harness.source.queries, hasLength(1));

      await tester.tap(find.byKey(const Key('match-review-retry')));
      await pumpFrames(tester, frames: 20);

      expect(harness.source.queries, hasLength(2));
    });

    testWidgets('and the warning survives touching a row', (
      WidgetTester tester,
    ) async {
      // The state is rebuilt on every tick. Rebuilding it without the
      // unreachable list would make the warning disappear on the first
      // interaction — present, true, and gone the moment anybody did
      // anything.
      await pumpResolution(
        tester,
        lines: '100 g olive oil\n200 g cottage cheese',
        source: ResolutionSource(
          answers: <String, List<NutritionMatch>>{
            'olive oil': <NutritionMatch>[
              asMatch(aFoodPer100g('Olive oil', id: 'food-oil', kcal: 884)),
            ],
          },
          unreachableFor: <String>{'cottage cheese'},
        ),
      );
      expect(find.byKey(const Key('match-review-unreachable')), findsOneWidget);

      await tester.tap(find.byKey(const Key('match-0-accept')));
      await pumpFrames(tester, frames: 12);

      expect(find.byKey(const Key('match-review-unreachable')), findsOneWidget);
    });
  });
}
