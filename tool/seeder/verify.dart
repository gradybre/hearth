import 'package:hearth/domain/foods/us_pack_conventions.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/recipes/ingredient_matcher.dart';
import 'package:hearth/domain/recipes/macro_calculator.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

/// What a line is supposed to do.
enum Expectation {
  /// Resolve to [LinkCase.foodId], as a match the app would apply unasked.
  takesTheFood,

  /// Match something other than [LinkCase.foodId], or nothing at all.
  ///
  /// The near-name cases. "corn tortillas" taking canned corn is the failure
  /// this catches, and it is worse than a gap because it is a plausible
  /// number nobody will question.
  doesNotTakeTheFood,

  /// Reach the food but produce no number: a gap, never a guess.
  isAGap,
}

/// One line to put to the matcher and the calculator.
class LinkCase {
  const LinkCase({
    required this.line,
    required this.amount,
    required this.unit,
    required this.expectation,
    required this.foodId,
    this.expectedKcal,
    this.why = '',
  });

  final String line;
  final double amount;
  final Unit unit;
  final Expectation expectation;

  /// The food this case is about — the one it must take, or must not.
  final String foodId;

  /// Computed from the label, independently of the code under test.
  final double? expectedKcal;

  /// Why this case exists, printed beside a failure.
  final String why;
}

/// What actually happened.
class LinkResult {
  const LinkResult({
    required this.testCase,
    required this.passed,
    required this.actualFoodId,
    required this.origin,
    required this.trusted,
    required this.status,
    required this.kcal,
    required this.note,
  });

  final LinkCase testCase;
  final bool passed;
  final String? actualFoodId;
  final MatchOrigin? origin;
  final bool trusted;
  final IngredientMacroStatus? status;
  final double kcal;
  final String note;
}

/// Puts seeded foods to the app's own matcher and calculator.
///
/// Pure, so the same engine runs in the tool after a batch and in CI against
/// a committed fixture library. It calls `IngredientMatcher` and
/// `MacroCalculator` directly rather than restating what they ought to do —
/// a verifier with its own idea of matching proves only that two pieces of
/// code agree with each other.
abstract final class SeedVerifier {
  /// The amount matrix, as the brief lists it.
  static const List<({double amount, String unitId})> amounts =
      <({double amount, String unitId})>[
        (amount: 1, unitId: 'can'),
        (amount: 2, unitId: 'can'),
        (amount: 1, unitId: 'package'),
        (amount: 10, unitId: 'oz'),
        (amount: 2, unitId: 'g'),
        (amount: 1, unitId: 'lb'),
        (amount: 1.5, unitId: 'lb'),
        (amount: 0.5, unitId: 'cup'),
        (amount: 1, unitId: 'tbsp'),
        (amount: 1, unitId: 'item'),
      ];

  /// Near-name foods that must never take [food], by category.
  ///
  /// These are the cases the brief calls as important as the positives. Each
  /// is a real wording somebody would write in a recipe, close enough to the
  /// seeded food's name that a loose matcher would take it.
  static List<String> nearNamesFor(PackCategory category, String name) {
    final String lower = name.toLowerCase();
    if (lower.contains('corn')) {
      return const <String>[
        'corn tortillas',
        'cornstarch',
        'creamed corn',
        'corn on the cob',
      ];
    }
    if (lower.contains('chicken breast')) {
      return const <String>['chicken thighs', 'chicken broth'];
    }
    if (lower.contains('ground beef')) {
      return const <String>['ground turkey'];
    }
    return const <String>[];
  }

  /// Every case for one seeded food.
  static List<LinkCase> casesFor(
    Food food, {
    required PackCategory category,
    required double Function(double amount, Unit unit)? expectedKcal,
  }) {
    final PackConvention convention = UsPackConventions.of(category);
    final List<LinkCase> cases = <LinkCase>[];

    for (final ({double amount, String unitId}) a in amounts) {
      final Unit? unit = Units.byId(a.unitId);
      if (unit == null) continue;

      final bool container = unit.namesAPackage;
      final bool hasContainer =
          convention.containerUnit != null && food.activePackageCount != null;

      // A container word on a food with no package relationship must be a
      // gap. That is the "1 can chicken breast" rule, and it has to hold for
      // every container word, not just the one the category uses.
      if (container && !hasContainer) {
        cases.add(
          LinkCase(
            line: '${_n(a.amount)} ${unit.label} ${food.name}',
            amount: a.amount,
            unit: unit,
            expectation: Expectation.isAGap,
            foodId: food.id,
            why: 'no package relationship, so a container word cannot resolve',
          ),
        );
        continue;
      }

      cases.add(
        LinkCase(
          line: '${_n(a.amount)} ${unit.label} ${food.name}',
          amount: a.amount,
          unit: unit,
          expectation: _canAnswer(food, unit)
              ? Expectation.takesTheFood
              : Expectation.isAGap,
          foodId: food.id,
          expectedKcal: expectedKcal?.call(a.amount, unit),
          why: _canAnswer(food, unit)
              ? 'the label supports this unit'
              : 'nothing on the label or in the relationship reaches this '
                    'unit, so it must be a gap rather than a guess',
        ),
      );
    }

    for (final String near in nearNamesFor(category, food.name)) {
      cases.add(
        LinkCase(
          line: '1 cup $near',
          amount: 1,
          unit: Units.cup,
          expectation: Expectation.doesNotTakeTheFood,
          foodId: food.id,
          why: 'a near name must not inherit this food’s numbers',
        ),
      );
    }

    return cases;
  }

  /// Whether the food can answer an amount in [unit] at all.
  ///
  /// Deliberately conservative and independent of the calculator: it asks
  /// what the label and the reviewed relationship offer, so a case expecting
  /// a gap is expecting one for a stated reason.
  static bool _canAnswer(Food food, Unit unit) {
    if (unit.namesAPackage) return food.activePackageCount != null;
    if (food.servingForUnit(unit) != null) return true;
    if (food.servingForKind(unit.kind) != null) return true;
    // Crossing kinds needs a density, from the food itself or its package.
    return food.effectiveGramsPerMillilitre != null &&
        unit.kind != UnitKind.count;
  }

  /// Runs one case against the real matcher and calculator.
  static LinkResult check(
    LinkCase testCase, {
    required List<Food> library,
    Map<String, String> remembered = const <String, String>{},
    double tolerance = 0.01,
  }) {
    final String name = _nameOf(testCase.line);
    final MatchSuggestion? suggestion = IngredientMatcher.suggest(
      ingredientName: name,
      library: library,
      remembered: remembered,
    );

    if (testCase.expectation == Expectation.doesNotTakeTheFood) {
      final bool took =
          suggestion != null &&
          suggestion.foodId == testCase.foodId &&
          suggestion.isTrusted;
      return LinkResult(
        testCase: testCase,
        passed: !took,
        actualFoodId: suggestion?.foodId,
        origin: suggestion?.origin,
        trusted: suggestion?.isTrusted ?? false,
        status: null,
        kcal: 0,
        note: took
            ? 'took the seeded food as a trusted match'
            : 'did not take it',
      );
    }

    final Food? food = _byId(library, testCase.foodId);
    final IngredientMacros macros = MacroCalculator.forIngredient(
      RecipeIngredient(
        id: 'case',
        sectionId: 'section-main',
        name: name,
        sortOrder: 0,
        quantity: Quantity.of(testCase.amount, testCase.unit),
        foodId: testCase.foodId,
      ),
      food: food,
    );

    if (testCase.expectation == Expectation.isAGap) {
      return LinkResult(
        testCase: testCase,
        passed: macros.isDataGap && macros.macros.kcal == 0,
        actualFoodId: testCase.foodId,
        origin: suggestion?.origin,
        trusted: suggestion?.isTrusted ?? false,
        status: macros.status,
        kcal: macros.macros.kcal,
        note: macros.isDataGap
            ? 'gap, as required'
            : 'produced ${macros.macros.kcal} kcal where a gap was required',
      );
    }

    final bool resolved = macros.status == IngredientMacroStatus.resolved;
    final double? want = testCase.expectedKcal;
    final bool numberOk =
        want == null ||
        (macros.macros.kcal - want).abs() <=
            tolerance * (want.abs() < 1 ? 1 : want.abs());

    return LinkResult(
      testCase: testCase,
      passed: resolved && numberOk,
      actualFoodId: testCase.foodId,
      origin: suggestion?.origin,
      trusted: suggestion?.isTrusted ?? false,
      status: macros.status,
      kcal: macros.macros.kcal,
      note: !resolved
          ? 'did not resolve (${macros.status.name})'
          : numberOk
          ? 'resolved'
          : 'resolved to ${macros.macros.kcal} kcal, expected $want',
    );
  }

  static Food? _byId(List<Food> library, String id) {
    for (final Food food in library) {
      if (food.id == id) return food;
    }
    return null;
  }

  /// The ingredient wording, with the leading amount and unit removed.
  static String _nameOf(String line) {
    final List<String> parts = line.split(' ');
    return parts.length > 2 ? parts.sublist(2).join(' ') : line;
  }

  static String _n(double value) =>
      value == value.roundToDouble() ? '${value.round()}' : '$value';
}
