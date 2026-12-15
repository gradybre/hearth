import 'package:meta/meta.dart';

import '../measurement/measure_library.dart';
import '../measurement/measurement_macros.dart';
import '../measurement/measurement_resolution.dart';
import '../measurement/measurement_resolver.dart';
import '../models/food.dart';
import '../models/macros.dart';
import '../models/recipe.dart';
import '../planning/nutrient_coverage.dart';
import '../units/portion_measure.dart';
import '../units/quantity.dart';
import '../units/unit.dart';
import '../units/unit_converter.dart';

/// Why an ingredient did or did not contribute to a recipe's macros.
///
/// The distinction that matters: [optionalExcluded] is a *deliberate*
/// exclusion, while the others are data gaps that must raise the recipe's
/// incomplete flag (spec §4, §5.2).
enum IngredientMacroStatus {
  /// Counted in full.
  resolved,

  /// Salt to taste, garnish — excluded on purpose, not a gap.
  optionalExcluded,

  /// Marked as a line that will never have a food: salt, pepper, a spice.
  ///
  /// Kept apart from [optionalExcluded] because the recipe page prints that
  /// one as the word "optional", and salt in a bread recipe is not optional.
  /// Both contribute nothing; only one of them is a claim about the recipe.
  noMatchNeeded,

  /// No quantity on the line, so nothing can be computed.
  noQuantity,

  /// No food matched to this ingredient yet.
  noFoodMatch,

  /// Matched, but the ingredient's unit can't reach any of the food's serving
  /// sizes — a volume ingredient against a weight-only food with no known
  /// density.
  unconvertible,

  /// Matched, and there *is* evidence — but it does not say which form the
  /// cook meant.
  ///
  /// Kept apart from [unconvertible] because the two want opposite fixes. An
  /// unconvertible line needs somebody to find a weight; this one already has
  /// two of them and needs somebody to pick. "2 cups lettuce, chopped or
  /// torn" against a record stating 57 g chopped and 72 g shredded is this: a
  /// quarter apart, and nothing in the recipe says which.
  needsPreparationChoice,
}

/// One ingredient's contribution to a recipe.
@immutable
class IngredientMacros {
  const IngredientMacros({
    required this.ingredient,
    required this.macros,
    required this.status,
    this.usesApproximatePackage = false,
    this.usesGenericDensity = false,
    this.serving,
    this.servingCount,
    this.measure,
  });

  final RecipeIngredient ingredient;
  final Macros macros;
  final IngredientMacroStatus status;

  /// The exact nutrition row and multiplier that supplied [macros].
  ///
  /// Receipt metadata only: choosing the row and doing the arithmetic still
  /// happen together in the calculator. Null on excluded or unresolved lines.
  final ServingOption? serving;
  final double? servingCount;

  /// The documented portion that supplied the weight, when one did.
  ///
  /// Receipt metadata, like [serving]: it is what lets a screen say *"57 g
  /// per cup, USDA SR Legacy"* under a number instead of leaving the cook to
  /// take 19 kcal on trust. A reader with no provenance was the state this
  /// replaced.
  final PortionMeasure? measure;

  /// Whether this contribution should be shown hedged.
  /// True when the weight came from the generic density table rather than
  /// from the food, a published portion row or a person.
  ///
  /// `DensityTable` holds one number per food, chosen from "standard baking
  /// references" with no locator on any row — so unlike every row in
  /// [MeasureLibrary] it cannot be rechecked, and the packet is explicit
  /// that such entries must not be presented as newly verified.
  final bool usesGenericDensity;

  bool get isEstimate => (measure?.isEstimate ?? false) || usesGenericDensity;

  /// True when this ingredient's macros were bridged through a package's
  /// "about N servings" count rather than an exact one (spec R10, R12).
  ///
  /// Carried on the ingredient rather than folded silently into [macros] so
  /// a recipe or food nutrition screen can show "uses approximate package
  /// servings" beside a number that still looks, and adds up, exactly like
  /// any other.
  final bool usesApproximatePackage;

  bool get isResolved => status == IngredientMacroStatus.resolved;

  /// True when this ingredient is a *gap* rather than a deliberate exclusion.
  bool get isDataGap => switch (status) {
    IngredientMacroStatus.resolved => false,
    IngredientMacroStatus.optionalExcluded => false,
    IngredientMacroStatus.noMatchNeeded => false,
    IngredientMacroStatus.noQuantity => true,
    IngredientMacroStatus.noFoodMatch => true,
    IngredientMacroStatus.unconvertible => true,
    IngredientMacroStatus.needsPreparationChoice => true,
  };
}

/// A recipe's macros, whole and per serving, with the honesty flag attached.
@immutable
class RecipeMacros {
  const RecipeMacros({
    required this.total,
    required this.perServing,
    required this.ingredients,
  });

  /// Macros for the whole recipe as written.
  final Macros total;

  /// Macros for one serving — the default nutrition basis (spec §5.2).
  final Macros perServing;

  final List<IngredientMacros> ingredients;

  /// True when at least one ingredient couldn't be counted for want of data.
  ///
  /// Missing data flags, never blocks: the recipe still saves and still shows
  /// what is known (spec §5.3).
  bool get isIncomplete => ingredients.any((IngredientMacros i) => i.isDataGap);

  /// True when at least one resolved ingredient's macros came from an
  /// approximate package/serving count (spec R10, R12).
  ///
  /// The recipe/food nutrition screen's cue to show "Nutrition uses
  /// approximate package servings" beside an otherwise ordinary-looking
  /// total.
  bool get usesApproximatePackageNutrition =>
      ingredients.any((IngredientMacros i) => i.usesApproximatePackage);

  /// The ingredients behind [isIncomplete], for the UI to name explicitly.
  List<RecipeIngredient> get incompleteIngredients => <RecipeIngredient>[
    for (final IngredientMacros i in ingredients)
      if (i.isDataGap) i.ingredient,
  ];

  /// The gaps that really are a missing food match.
  ///
  /// Split out from the other two because they ask different things of the
  /// user: this one is fixed by matching a food, and telling someone to match
  /// an ingredient they have already matched is worse than saying nothing —
  /// it reads as the app losing their work.
  List<RecipeIngredient> get ingredientsMissingFood =>
      _withStatus(IngredientMacroStatus.noFoodMatch);

  /// Matched, but the ingredient's unit cannot reach the food's servings —
  /// half an onion against a food that only knows grams, with no density to
  /// bridge them. Fixed by giving the food a serving in the ingredient's own
  /// unit, not by matching anything.
  List<RecipeIngredient> get ingredientsUnconvertible =>
      _withStatus(IngredientMacroStatus.unconvertible);

  /// Matched, with evidence that does not say which form was meant. Fixed by
  /// choosing one, not by finding anything new.
  List<RecipeIngredient> get ingredientsNeedingPreparation =>
      _withStatus(IngredientMacroStatus.needsPreparationChoice);

  /// Quantified nowhere on the line, and not marked optional either. Fixed by
  /// writing an amount.
  List<RecipeIngredient> get ingredientsWithoutQuantity =>
      _withStatus(IngredientMacroStatus.noQuantity);

  List<RecipeIngredient> _withStatus(IngredientMacroStatus status) =>
      <RecipeIngredient>[
        for (final IngredientMacros i in ingredients)
          if (i.status == status) i.ingredient,
      ];

  /// How many of the ingredients that actually counted knew nothing about
  /// [nutrient] (spec §5.6).
  ///
  /// Only the resolved ones are asked. An ingredient excluded as optional, or
  /// marked as a seasoning, is not a gap in the fiber total any more than it
  /// is a gap in the calories — it was never going to contribute.
  int unknownCountFor(MinorNutrient nutrient) => ingredients
      .where((IngredientMacros i) => i.isResolved && !i.macros.knows(nutrient))
      .length;

  /// How much of this recipe's total each minor nutrient speaks for.
  ///
  /// Only the ingredients that actually *counted* are asked. One excluded as
  /// optional, or marked as a seasoning, is no more a gap in the fiber total
  /// than it is in the calories — it was never going to contribute, so its
  /// silence is not a hole in what the rest add up to.
  ///
  /// This is what survives being logged. [partialNoteFor] says the same thing
  /// in words for the recipe page; this says it in a form a frozen snapshot
  /// can carry, because once a meal is eaten the ingredients are no longer
  /// reachable and the qualification cannot be recomputed (spec §4).
  NutrientCoverage get coverage {
    // A data gap contributes nothing to the total *because* it is a hole —
    // an unmatched food, a line with no amount, a unit nothing can convert.
    // On the recipe page that is safe, because `incompleteReason` sits beside
    // the number saying so; frozen into a snapshot it is not, because the
    // reason does not travel. So a gap makes every nutrient partial rather
    // than being quietly excused.
    final bool anyGap = ingredients.any((IngredientMacros i) => i.isDataGap);

    final List<NutrientCoverage> counted = <NutrientCoverage>[
      for (final IngredientMacros i in ingredients)
        // The two deliberate exclusions really are excused: salt to taste and
        // a line marked as needing no food were never going to contribute, so
        // their silence is not a hole in what the rest add up to.
        if (i.isResolved) NutrientCoverage.ofOne(i.macros),
      if (anyGap) const NutrientCoverage.someUnknown(),
    ];

    if (counted.isEmpty) {
      // A recipe of nothing but salt to taste contributes no nutrition at
      // all, so nothing about it is missing — it is vacuously covered, and
      // calling it unknown would drag an otherwise complete day to "partial"
      // on account of an entry that added nothing.
      if (!anyGap) return const NutrientCoverage.allComplete();
      // Everything asked, nothing known — not "nobody wrote it down". A
      // wholly unmatched recipe is a real answer about a real meal, and
      // `notRecorded` would absorb every other meal in the day.
      return const NutrientCoverage.allUnknown();
    }
    return NutrientCoverage.sum(counted);
  }

  /// One phrase saying a [nutrient] total is only part of the story, or null
  /// when every counted ingredient knew it.
  ///
  /// A partial total looks exactly like a whole one on screen, which is how
  /// "12 g fiber" from half a recipe becomes a number somebody trusts. §4's
  /// rule is that incomplete data flags rather than blocks; this is the flag.
  String? partialNoteFor(MinorNutrient nutrient) {
    if (total.minor(nutrient) == null) return null;
    final int unknown = unknownCountFor(nutrient);
    if (unknown == 0) return null;
    return unknown == 1
        ? '1 ingredient did not say'
        : '$unknown ingredients did not say';
  }

  /// One sentence naming what is actually missing, or null when nothing is.
  ///
  /// Every gap used to be reported as "not matched to a food", whatever its
  /// real cause. A recipe whose ingredients were all matched — but four of
  /// which were counts against weight-only foods — therefore said four were
  /// unmatched, sending the user back to re-match things that were already
  /// matched and could not have been the problem.
  String? get incompleteReason {
    final List<String> reasons = <String>[
      if (ingredientsMissingFood.isNotEmpty)
        '${_count(ingredientsMissingFood)} not matched to a food',
      if (ingredientsUnconvertible.isNotEmpty)
        '${_count(ingredientsUnconvertible)} matched to a food that has no '
            'serving in that unit',
      if (ingredientsNeedingPreparation.isNotEmpty)
        '${_count(ingredientsNeedingPreparation)} waiting on which '
            'preparation was meant',
      if (ingredientsWithoutQuantity.isNotEmpty)
        '${_count(ingredientsWithoutQuantity)} with no amount',
    ];
    if (reasons.isEmpty) {
      // Nothing is missing, but the answer can still be nonsense: a meal made
      // of deductions and nothing else. The builder will not let you assemble
      // one, but the recipe editor will let you delete the burger afterwards
      // and keep the lettuce wrap, and a total below zero is worth saying out
      // loud before it is logged into a day (spec §5.2).
      if (total.isBelowNothing) {
        return 'This comes to less than nothing — a deduction with nothing '
            'left to take it from.';
      }
      return null;
    }
    return '${reasons.join('; ')} — not counted here.';
  }

  static String _count(List<RecipeIngredient> ingredients) =>
      ingredients.length == 1
      ? '1 ingredient'
      : '${ingredients.length} ingredients';
}

/// Macro maths. Pure, exact, and unrounded (spec §9.1).
abstract final class MacroCalculator {
  /// Macros for [count] portions of one of a food's serving options — the
  /// logging path.
  static Macros forServings(ServingOption serving, double count) =>
      serving.macros.scaledBy(count);

  /// One ingredient's contribution, given the food it resolved to.
  static IngredientMacros forIngredient(
    RecipeIngredient ingredient, {
    Food? food,
  }) {
    if (ingredient.isOptional) {
      return IngredientMacros(
        ingredient: ingredient,
        macros: Macros.zero,
        status: IngredientMacroStatus.optionalExcluded,
      );
    }
    // Before the quantity check, deliberately: "salt to taste" has no amount
    // either, and reporting it as a missing quantity would be the same
    // permanent, unfixable warning by another name.
    if (ingredient.needsNoMatch) {
      return IngredientMacros(
        ingredient: ingredient,
        macros: Macros.zero,
        status: IngredientMacroStatus.noMatchNeeded,
      );
    }

    final Quantity? quantity = ingredient.quantity;
    if (quantity == null) {
      return IngredientMacros(
        ingredient: ingredient,
        macros: Macros.zero,
        status: IngredientMacroStatus.noQuantity,
      );
    }
    if (food == null || food.servingOptions.isEmpty) {
      return IngredientMacros(
        ingredient: ingredient,
        macros: Macros.zero,
        status: IngredientMacroStatus.noFoodMatch,
      );
    }

    // Prefer a serving measured the same way the ingredient is — no
    // conversion, no assumptions.
    //
    // For a count, "the same way" means the same *unit* first and not merely
    // the same kind. Every mass reaches every other mass, but a scoop, a bar
    // and a can are three unrelated things sharing one [UnitKind], so asking
    // by kind answered "2 cans" with whichever count row came first — a
    // tub's "1 scoop" among them. The loose same-kind match is still tried,
    // below, so a line in cloves still reaches a food served by the item.
    final bool isCount = quantity.kind == UnitKind.count;
    final bool namesPackage =
        isCount && (quantity.preferredUnit?.namesAPackage ?? false);
    if (isCount) {
      final IngredientMacros? sameUnit = _scaleToServing(
        ingredient,
        quantity,
        food.servingForUnit(quantity.preferredUnit),
      );
      if (sameUnit != null) return sameUnit;

      // A count naming a container — "2 cans", "1 packet" — is answered by
      // the package's own reviewed serving count (spec R9, R10). Tried
      // before the loose same-kind match, and regardless of whether the food
      // has a density of its own: a density is the wrong tool entirely here,
      // because no conversion crosses into a count. R12's precedence is
      // about which figure bridges mass and volume, and says nothing about
      // this, which is the only thing that can answer at all.
      final IngredientMacros? viaPackageCount = _tryPackageCount(
        ingredient,
        quantity,
        food,
      );
      if (viaPackageCount != null) return viaPackageCount;
    }

    // The loose same-kind match, which is what lets "3 cloves" reach a food
    // served by the item. A container word is held back from it: having just
    // declined to read "2 cans" through a package, the one thing left to
    // decline is reading it as two of whatever portion row came first. A
    // pinch is not a packet, the number that came back was wrong by a
    // hundredfold, and it wore `resolved` — so it never reached the repair
    // queue, which a gap does. Another container word is still fair game:
    // all five mean the whole thing the food is sold in.
    final IngredientMacros? direct = _scaleToServing(
      ingredient,
      quantity,
      namesPackage
          ? food.servingForPackageUnit
          : food.servingForKind(quantity.kind),
    );
    if (direct != null) return direct;

    // Otherwise try to cross volume <-> weight. The food's own density —
    // stated, or inferred from its own servings — always answers first.
    final double? ownDensity = food.ownGramsPerMillilitre;
    if (ownDensity != null) {
      final IngredientMacros? resolved = _tryCrossKind(
        ingredient,
        quantity,
        food,
        ownDensity,
        namesPackage: namesPackage,
      );
      if (resolved != null) return resolved;
    }

    // With no density of its own, a reviewed package relationship (spec
    // R9–R13) can bridge the gap — but only against the specific serving it
    // was reviewed for, never an arbitrary volume row on the food.
    if (ownDensity == null) {
      final ServingOption? packageServing = food.activePackageServing;
      final double? packageDensity = food.packageGramsPerMillilitre;
      if (packageServing != null &&
          packageDensity != null &&
          packageServing.amount.canonicalAmount != 0) {
        final ConversionResult converted = UnitConverter.crossKind(
          quantity,
          packageServing.amount.kind,
          gramsPerMillilitre: packageDensity,
        );
        if (converted.isExact) {
          final double ratio =
              converted.quantity.canonicalAmount /
              packageServing.amount.canonicalAmount;
          return IngredientMacros(
            ingredient: ingredient,
            macros: packageServing.macros.scaledBy(ratio),
            status: IngredientMacroStatus.resolved,
            serving: packageServing,
            servingCount: ratio,
            usesApproximatePackage:
                food.packageNutrition?.isApproximate ?? false,
          );
        }
      }
    }

    // A documented portion measure: what a cup of this food, in this form,
    // actually weighs. Ahead of the generic table below because it names a
    // form and a source, and the table below names neither.
    final IngredientMacros? viaMeasure = _tryDocumentedMeasure(
      ingredient,
      quantity,
      food,
    );
    if (viaMeasure != null) return viaMeasure;

    // Last resort: the generic density-by-name table.
    final IngredientMacros? viaGenericTable = _tryCrossKind(
      ingredient,
      quantity,
      food,
      null,
      namesPackage: namesPackage,
      viaGenericTable: true,
    );
    if (viaGenericTable != null) return viaGenericTable;

    return IngredientMacros(
      ingredient: ingredient,
      macros: Macros.zero,
      status: IngredientMacroStatus.unconvertible,
    );
  }

  /// The offline reference library, through the shared resolver.
  ///
  /// Returns null when nothing is known, so the caller falls through to the
  /// generic density table exactly as before. Returns a *gap* when the
  /// evidence is real but ambiguous, because answering anyway would mean
  /// choosing a cut on the cook's behalf.
  static IngredientMacros? _tryDocumentedMeasure(
    RecipeIngredient ingredient,
    Quantity quantity,
    Food food,
  ) {
    final List<PortionMeasure> measures = MeasureLibrary.lookup(
      ingredient.name,
    );
    if (measures.isEmpty) return null;

    final MeasurementResolution resolution = MeasurementResolver.resolve(
      MeasurementRequest(
        amount: quantity,
        food: food,
        preparation: ingredient.prepNote,
        measures: measures,
      ),
    );

    if (resolution.outcome == MeasurementOutcome.needsPreparationChoice) {
      return IngredientMacros(
        ingredient: ingredient,
        macros: Macros.zero,
        status: IngredientMacroStatus.needsPreparationChoice,
      );
    }
    if (!resolution.isResolved) return null;

    final Macros? macros = MeasurementMacros.of(food, resolution);
    if (macros == null) return null;

    return IngredientMacros(
      ingredient: ingredient,
      macros: macros,
      status: IngredientMacroStatus.resolved,
      serving: resolution.serving,
      servingCount: resolution.servingCount,
      measure: resolution.measure,
    );
  }

  /// [quantity] as a multiple of [serving], or null when there is no serving
  /// or it has no size to divide by.
  ///
  /// Both are already canonical in the same kind, so this is a ratio and
  /// needs no unit arithmetic. A serving of zero is left to fall through to
  /// the conversion attempts rather than dividing by it.
  static IngredientMacros? _scaleToServing(
    RecipeIngredient ingredient,
    Quantity quantity,
    ServingOption? serving,
  ) {
    if (serving == null || serving.amount.canonicalAmount == 0) return null;
    final double ratio =
        quantity.canonicalAmount / serving.amount.canonicalAmount;
    return IngredientMacros(
      ingredient: ingredient,
      macros: serving.macros.scaledBy(ratio),
      status: IngredientMacroStatus.resolved,
      serving: serving,
      servingCount: ratio,
    );
  }

  /// A count of whole packages — "2 cans" — read through the food's reviewed
  /// package relationship (spec R9, R10). Null in every other case.
  ///
  /// Nothing is inferred here that the food does not already state. The
  /// relationship records how many of one nutrition serving a single package
  /// holds, a human confirmed it in the editor, and [Food.activePackageServing]
  /// has already refused it if the pack size or the serving has moved since.
  /// Two packages are twice that count of that row, which is arithmetic on
  /// the label rather than a guess about it.
  ///
  /// The unit has to name the container and not a portion out of it, or a box
  /// of twelve bars would read "2 bars" as two boxes — see
  /// [Unit.namesAPackage]. The relationship's own `asPackaged` basis is what
  /// keeps a drained or as-prepared panel out of this, exactly as it keeps it
  /// out of the density route.
  static IngredientMacros? _tryPackageCount(
    RecipeIngredient ingredient,
    Quantity quantity,
    Food food,
  ) {
    final Unit? unit = quantity.preferredUnit;
    if (unit == null || !unit.namesAPackage) return null;

    // Both halves from one lookup. Asking [Food.activePackageServing] and
    // [Food.servingsPerActivePackage] separately established the same
    // relationship twice, and establishing it encodes the record to JSON —
    // four encodings for one line, on a path recomputed on every ingredient
    // edit (§4).
    final ActivePackageCount? active = food.activePackageCount;
    if (active == null) return null;

    final double count = quantity.canonicalAmount * active.perPackage;
    if (!count.isFinite) return null;

    return IngredientMacros(
      ingredient: ingredient,
      macros: active.serving.macros.scaledBy(count),
      status: IngredientMacroStatus.resolved,
      serving: active.serving,
      servingCount: count,
      usesApproximatePackage: food.packageNutrition?.isApproximate ?? false,
    );
  }

  /// Tries every serving option on [food] against [density] — or, when
  /// [density] is null, the generic table looked up by [food]'s name —
  /// returning the first exact match.
  ///
  /// "Cross kind" undersells it: a request for the kind the quantity already
  /// is comes back exact and unchanged, so for a count this loop is a second
  /// same-kind match over *every* row rather than the first. [namesPackage]
  /// says the line is written in a container word, which has already been
  /// answered properly above and must not be answered loosely here.
  static IngredientMacros? _tryCrossKind(
    RecipeIngredient ingredient,
    Quantity quantity,
    Food food,
    double? density, {
    bool namesPackage = false,
    bool viaGenericTable = false,
  }) {
    for (final ServingOption option in food.servingOptions) {
      if (option.amount.canonicalAmount == 0) continue;
      // A container word has already had its say, through the relationship
      // and then through [Food.servingForPackageUnit]. It must not get a
      // second, looser one here: [UnitConverter.crossKind] answers a
      // same-kind request with an exact *identity* conversion, so this loop
      // is also a same-kind match for anything counted — and without this it
      // handed "2 cans" whichever portion row came first, the same
      // hundredfold-wrong `resolved` by a different door.
      if (namesPackage &&
          option.amount.kind == UnitKind.count &&
          !(option.amount.preferredUnit?.namesAPackage ?? false)) {
        continue;
      }
      // Only a genuine cross-kind conversion consults a density at all; a
      // same-kind request comes back as an identity and borrows nothing.
      // So the generic table is credited for this row only where it was
      // actually asked, which keeps the hedge off numbers it never touched.
      final bool borrowed =
          viaGenericTable && quantity.kind != option.amount.kind;
      final ConversionResult converted = UnitConverter.crossKind(
        quantity,
        option.amount.kind,
        ingredient: food.name,
        gramsPerMillilitre: density,
      );
      if (!converted.isExact) continue;
      final double ratio =
          converted.quantity.canonicalAmount / option.amount.canonicalAmount;
      return IngredientMacros(
        ingredient: ingredient,
        macros: option.macros.scaledBy(ratio),
        status: IngredientMacroStatus.resolved,
        serving: option,
        servingCount: ratio,
        usesGenericDensity: borrowed,
      );
    }
    return null;
  }

  /// A recipe's macros, derived live from its ingredients (spec §4).
  ///
  /// [foods] maps food id to food; an ingredient whose food is absent counts
  /// as unmatched rather than as zero calories.
  static RecipeMacros forRecipe(
    Recipe recipe, {
    Map<String, Food> foods = const <String, Food>{},
  }) {
    final List<IngredientMacros> parts = <IngredientMacros>[
      for (final RecipeIngredient ingredient in recipe.allIngredients)
        forIngredient(
          ingredient,
          food: ingredient.foodId == null ? null : foods[ingredient.foodId],
        ),
    ];

    final Macros total = Macros.sum(
      parts.map((IngredientMacros p) => p.macros),
    );

    // Yield is required by spec §5.2, but a zero would turn every macro into
    // infinity — treat a missing yield as one serving rather than poisoning
    // the whole screen with NaN.
    final double servings = recipe.servings > 0 ? recipe.servings : 1;

    return RecipeMacros(
      total: total,
      perServing: total.scaledBy(1 / servings),
      ingredients: parts,
    );
  }
}
