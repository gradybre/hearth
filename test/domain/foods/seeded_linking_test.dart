import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/foods/us_pack_conventions.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/recipes/ingredient_matcher.dart';
import 'package:hearth/domain/recipes/macro_calculator.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../../tool/seeder/verify.dart';
import '../../support/seed_fixtures.dart';

/// Does a seeded food link where it should, and refuse to where it should not?
///
/// The seeder runs this shape of check after every batch, against the real
/// library. This file runs the same engine against a committed fixture
/// library so the rules hold in CI permanently — a batch verification that
/// only ever runs on Brendan's machine is a rule nobody is keeping.
///
/// The negative cases matter at least as much as the positive ones. A line
/// that silently takes the wrong food produces a plausible number, and a
/// plausible wrong number is never reported as a bug.
void main() {
  group('the positives: a seeded food answers what its label supports', () {
    test('two cans is the can’s own serving count, not a guess', () {
      final Food corn = SeedFixtures.lessSodiumCorn;

      final IngredientMacros result = MacroCalculator.forIngredient(
        _line('corn', 2, Units.can, corn.id),
        food: corn,
      );

      // 3.5 half-cup servings to the can, 60 kcal each: 2 x 3.5 x 60 = 420.
      // Computed from the label, not read back out of the code under test.
      expect(result.status, IngredientMacroStatus.resolved);
      expect(result.macros.kcal, closeTo(420, 0.001));
    });

    test('an ounce line off a pound package resolves', () {
      final Food chicken = SeedFixtures.chickenBreast;

      final IngredientMacros result = MacroCalculator.forIngredient(
        _line('chicken breast', 8, Units.ounce, chicken.id),
        food: chicken,
      );

      expect(result.macros.kcal, closeTo(240, 0.001));
    });

    test('and a named food is taken as a trusted match', () {
      final MatchSuggestion? suggestion = IngredientMatcher.suggest(
        ingredientName: 'chicken breast',
        library: SeedFixtures.library,
      );

      expect(suggestion?.foodId, SeedFixtures.chickenBreast.id);
      expect(suggestion?.isTrusted, isTrue);
    });
  });

  group('the negatives: a near name must not inherit the numbers', () {
    for (final ({String line, String food}) nearName
        in <({String line, String food})>[
          (line: 'corn tortillas', food: 'corn'),
          (line: 'cornstarch', food: 'corn'),
          (line: 'creamed corn', food: 'corn'),
          (line: 'corn on the cob', food: 'corn'),
        ]) {
      test('"${nearName.line}" does not take the canned corn', () {
        final MatchSuggestion? suggestion = IngredientMatcher.suggest(
          ingredientName: nearName.line,
          library: SeedFixtures.library,
        );

        expect(
          suggestion?.foodId == SeedFixtures.lessSodiumCorn.id &&
              suggestion!.isTrusted,
          isFalse,
          reason:
              '"${nearName.line}" took the canned corn as a trusted match, '
              'so a recipe calling for it would silently carry corn’s '
              'macros',
        );
      });
    }

    test('chicken thighs and chicken broth are not chicken breast', () {
      for (final String line in <String>['chicken thighs', 'chicken broth']) {
        final MatchSuggestion? suggestion = IngredientMatcher.suggest(
          ingredientName: line,
          library: SeedFixtures.library,
        );
        expect(
          suggestion?.foodId == SeedFixtures.chickenBreast.id &&
              suggestion!.isTrusted,
          isFalse,
          reason: '"$line" took chicken breast',
        );
      }
    });

    test('ground turkey is not ground beef', () {
      final MatchSuggestion? suggestion = IngredientMatcher.suggest(
        ingredientName: 'ground turkey',
        library: SeedFixtures.library,
      );

      expect(
        suggestion?.foodId == SeedFixtures.groundBeef.id &&
            suggestion!.isTrusted,
        isFalse,
      );
    });
  });

  group('the negatives: an impossible amount is a gap, never a number', () {
    test('a can of chicken breast, which comes in no can', () {
      final Food chicken = SeedFixtures.chickenBreast;

      final IngredientMacros result = MacroCalculator.forIngredient(
        _line('chicken breast', 1, Units.can, chicken.id),
        food: chicken,
      );

      expect(result.isDataGap, isTrue);
      expect(result.macros.kcal, 0);
    });

    test('a portion word is not read as a whole package', () {
      // "2 bars" must not become two packages. `bar` deliberately does not
      // carry `namesAPackage`, and this is what holds that line.
      final Food corn = SeedFixtures.lessSodiumCorn;

      final IngredientMacros result = MacroCalculator.forIngredient(
        _line('corn', 2, Units.bar, corn.id),
        food: corn,
      );

      expect(
        result.macros.kcal,
        0,
        reason: '"2 bars" borrowed the package count',
      );
      expect(result.isDataGap, isTrue);
    });

    test('a cup of something with no density and no package', () {
      // Almond flour's label states grams only. Crossing to a volume needs a
      // density the food does not have, and §4 forbids inventing one.
      final Food flour = SeedFixtures.almondFlour;

      final IngredientMacros result = MacroCalculator.forIngredient(
        _line('almond flour', 1, Units.cup, flour.id),
        food: flour,
      );

      expect(result.status, IngredientMacroStatus.unconvertible);
      expect(result.macros.kcal, 0);
    });
  });

  group('the negatives: variant safety', () {
    test('a plain "corn" line does not silently pick a variant', () {
      // Both cans are defaults. Two defaults is deliberately no suggestion —
      // the app shows a short menu — and the thing that must never happen is
      // one of them being applied unasked.
      final MatchSuggestion? suggestion = IngredientMatcher.suggest(
        ingredientName: 'corn',
        library: SeedFixtures.libraryWithBothCorns,
      );

      expect(
        suggestion,
        isNull,
        reason:
            'with a regular and a 50%-less-sodium can both in the library, '
            'a bare "corn" line was answered with one of them',
      );
    });
  });

  group('the generated case matrix agrees with all of that', () {
    test('every case the verifier generates for the corn passes', () {
      // The same engine the tool runs after a batch. If this disagrees with
      // the hand-written cases above, one of the two is wrong.
      final Food corn = SeedFixtures.lessSodiumCorn;
      final List<LinkCase> cases = SeedVerifier.casesFor(
        corn,
        category: PackCategory.cannedOrJarred,
        expectedKcal: null,
      );

      expect(cases, isNotEmpty);
      final List<LinkResult> failures = <LinkResult>[
        for (final LinkCase c in cases)
          SeedVerifier.check(c, library: SeedFixtures.library),
      ].where((LinkResult r) => !r.passed).toList();

      expect(
        failures.map((LinkResult r) => '${r.testCase.line}: ${r.note}'),
        isEmpty,
      );
    });

    test('and for the chicken, whose container cases must all be gaps', () {
      final Food chicken = SeedFixtures.chickenBreast;
      final List<LinkCase> cases = SeedVerifier.casesFor(
        chicken,
        category: PackCategory.freshMeat,
        expectedKcal: null,
      );

      final List<LinkResult> failures = <LinkResult>[
        for (final LinkCase c in cases)
          SeedVerifier.check(c, library: SeedFixtures.library),
      ].where((LinkResult r) => !r.passed).toList();

      expect(
        failures.map((LinkResult r) => '${r.testCase.line}: ${r.note}'),
        isEmpty,
      );
    });
  });
}

RecipeIngredient _line(String name, double amount, Unit unit, String foodId) =>
    RecipeIngredient(
      id: 'line',
      sectionId: 'section-main',
      name: name,
      sortOrder: 0,
      quantity: Quantity.of(amount, unit),
      foodId: foodId,
    );
