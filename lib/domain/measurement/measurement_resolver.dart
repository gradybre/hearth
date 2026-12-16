/// The one place that decides what a recipe line's quantity amounts to
/// (spec §5.2).
///
/// Every surface asks this: the recipe's nutrition, the receipt, a planned
/// meal, a log entry, the shopping list. They used to each do a little of it
/// themselves, which is how the same ingredient could read as resolved on one
/// screen and missing on another.
///
/// The order below is the whole design, and it runs strongest evidence first:
///
///   1. A human reviewed *this line*. Nothing outranks that.
///   2. The food states a serving in exactly these units. A quarter cup of
///      cheddar against a food whose serving is a quarter cup is one serving;
///      converting to grams and back is two chances to be wrong for no gain.
///   3. The same kind of unit against the food's own basis. Three ounces
///      against a per-100 g record is arithmetic, not evidence, and the
///      line's preparation note is irrelevant to it.
///   4. A documented measure: the food's own source record first, then what
///      the household remembered, then Hearth's curated library.
///   5. Nothing. Which is an answer — the line says so, the total says so,
///      and the cook gets offered a way to fix it.
///
/// What it will not do is guess between forms. A cup of shredded lettuce
/// outweighs a cup of chopped by a quarter, so when the evidence does not say
/// which the cook meant, this returns a *question* rather than a number.
library;

import '../models/food.dart';
import '../units/portion_measure.dart';
import '../units/quantity.dart';
import '../units/unit.dart';
import 'measurement_choice.dart';
import 'measurement_resolution.dart';

/// Everything needed to answer one line, with no repository behind it.
///
/// Pure data in, pure answer out — this is the cheapest test surface in the
/// app and the packet's acceptance arithmetic runs straight through it.
class MeasurementRequest {
  const MeasurementRequest({
    required this.amount,
    this.food,
    this.preparation,
    this.reviewed,
    this.measures = const <PortionMeasure>[],
  });

  /// The line's quantity, as authored. Never rewritten: "2 cups" stays two
  /// cups in the recipe whatever this resolves to.
  final Quantity? amount;

  final Food? food;

  /// The line's own preparation wording: "chopped or torn", "diced".
  final String? preparation;

  /// A decision already made for this line, if any.
  final MeasurementChoice? reviewed;

  /// Every measure available for the matched food, from any source. The
  /// caller assembles these; ranking them is this file's job.
  final List<PortionMeasure> measures;
}

abstract final class MeasurementResolver {
  /// Answer one line.
  static MeasurementResolution resolve(MeasurementRequest request) {
    final Quantity? amount = request.amount;
    if (amount == null || !amount.canonicalAmount.isFinite) {
      return MeasurementResolution.noQuantity;
    }
    final Food? food = request.food;
    if (food == null) return MeasurementResolution.noFood;

    // 1. A reviewed decision for this line, if it still applies to the food
    // and wording it was made against.
    final MeasurementChoice? reviewed = request.reviewed;
    if (reviewed != null &&
        reviewed.appliesTo(
          currentFoodId: food.id,
          currentPreparation: request.preparation,
        )) {
      final double? grams = reviewed.measure.gramsFor(amount);
      if (grams != null) {
        return MeasurementResolution.weighed(
          grams: grams,
          measure: reviewed.measure,
          reason: reviewed.scope == MeasurementScope.household
              ? MeasurementReason.rememberedByHousehold
              : MeasurementReason.reviewedForThisLine,
        );
      }
    }

    // 2. The food states this exact unit. Count units need the strict match:
    // a pinch is not a packet.
    final Unit? authored = amount.preferredUnit;
    final ServingOption? exact = authored == null
        ? null
        : food.servingForUnit(authored);
    final double? exactCount = _countOf(amount, exact);
    if (exactCount != null) {
      return MeasurementResolution.byServing(
        serving: exact!,
        servingCount: exactCount,
        reason: MeasurementReason.directServing,
      );
    }

    // 3. Same kind of unit against the food's own basis. Every mass converts
    // into every other mass, so three ounces of a per-100 g food needs no
    // evidence at all — and no preparation note changes a weight.
    if (amount.kind != UnitKind.count) {
      final ServingOption? sameKind = food.servingForKind(amount.kind);
      final double? kindCount = _countOf(amount, sameKind);
      if (kindCount != null) {
        return MeasurementResolution.byServing(
          serving: sameKind!,
          servingCount: kindCount,
          reason: MeasurementReason.sameKindServing,
        );
      }
    }

    // 4. Documented measures.
    final bool wantsShells =
        _namesShells(request.preparation) || _namesShells(food.name);
    final List<PortionMeasure> usable = request.measures
        .where(
          (PortionMeasure m) =>
              m.isUsable &&
              m.portion.kind == amount.kind &&
              (wantsShells || m.basis != EdibleBasis.inShell),
        )
        .toList();
    if (usable.isEmpty) return MeasurementResolution.weightNeeded;

    final String? wanted = _soleFormNamed(request.preparation);
    final bool lineIsAmbiguous = _namesSeveralForms(request.preparation);

    // The cook already said which form, and something documents exactly that
    // form: prefill it rather than asking a question already answered.
    if (wanted != null) {
      final List<PortionMeasure> matching = usable
          .where((PortionMeasure m) => _folded(m.preparation) == wanted)
          .toList();
      if (matching.isNotEmpty) {
        return _best(matching, amount, confirmed: true);
      }
    }

    final List<PortionMeasure> distinctForms = _byDistinctForm(usable);

    // More than one form on offer, or a line that names more than one form
    // itself. Either way this is the cook's call, not ours.
    if (distinctForms.length > 1 || lineIsAmbiguous) {
      return MeasurementResolution.choose(
        _rankedForChoice(distinctForms, amount),
      );
    }

    // Exactly one form documented and nothing contradicting it. Usable, but
    // nobody has confirmed the form, so it reads as an estimate.
    return _best(usable, amount, confirmed: false);
  }

  /// [amount] as a multiple of [serving], or null when that cannot be said.
  static double? _countOf(Quantity amount, ServingOption? serving) {
    if (serving == null) return null;
    if (serving.amount.kind != amount.kind) return null;
    final double size = serving.amount.canonicalAmount;
    if (!size.isFinite || size == 0) return null;
    return amount.canonicalAmount / size;
  }

  /// The strongest measure in [options], scaled.
  static MeasurementResolution _best(
    List<PortionMeasure> options,
    Quantity amount, {
    required bool confirmed,
  }) {
    final List<PortionMeasure> ranked = List<PortionMeasure>.of(options)
      ..sort(
        (PortionMeasure a, PortionMeasure b) =>
            _rank(a, amount).compareTo(_rank(b, amount)),
      );

    for (final PortionMeasure measure in ranked) {
      final double? grams = measure.gramsFor(amount);
      if (grams == null) continue;
      return MeasurementResolution.weighed(
        grams: grams,
        measure: confirmed ? measure : _asEstimate(measure),
        reason: _reasonFor(measure.source.kind),
      );
    }
    return MeasurementResolution.weightNeeded;
  }

  /// Lower sorts first.
  ///
  /// An exact unit match beats a proportional one of the same preparation:
  /// a tablespoon row for a tablespoon line beats a cup row divided by
  /// sixteen, because the cup figure was rounded to the cup and the division
  /// multiplies that rounding straight back up.
  static int _rank(PortionMeasure measure, Quantity amount) {
    final Unit? authored = amount.preferredUnit;
    final bool exactUnit = authored != null && measure.statesUnit(authored);
    final int sourceRank = switch (measure.source.kind) {
      MeasureSourceKind.label => 0,
      MeasureSourceKind.recipeMeasured => 1,
      MeasureSourceKind.householdMeasured => 2,
      MeasureSourceKind.usda => 3,
      MeasureSourceKind.openFoodFacts => 4,
      MeasureSourceKind.curated => 5,
      MeasureSourceKind.aiEstimate => 9,
    };
    return (exactUnit ? 0 : 100) +
        (measure.isApproximate ? 10 : 0) +
        sourceRank;
  }

  static MeasurementReason _reasonFor(MeasureSourceKind kind) => switch (kind) {
    MeasureSourceKind.curated => MeasurementReason.curatedReference,
    MeasureSourceKind.householdMeasured =>
      MeasurementReason.rememberedByHousehold,
    MeasureSourceKind.aiEstimate => MeasurementReason.aiEstimate,
    MeasureSourceKind.label ||
    MeasureSourceKind.usda ||
    MeasureSourceKind.openFoodFacts ||
    MeasureSourceKind.recipeMeasured => MeasurementReason.foodOwnMeasure,
  };

  /// The same measure, marked as the assumption it is.
  ///
  /// Reached when exactly one form is documented and nobody confirmed that it
  /// is the form the cook meant. The number is the best available and the
  /// badge says so; what it must never do is read as settled.
  static PortionMeasure _asEstimate(PortionMeasure measure) =>
      measure.isApproximate
      ? measure
      : PortionMeasure(
          portion: measure.portion,
          grams: measure.grams,
          source: measure.source,
          preparation: measure.preparation,
          basis: measure.basis,
          isApproximate: true,
        );

  /// One measure per distinct form, keeping the strongest of each.
  static List<PortionMeasure> _byDistinctForm(List<PortionMeasure> options) {
    final Map<String, PortionMeasure> seen = <String, PortionMeasure>{};
    for (final PortionMeasure measure in options) {
      final String key =
          '${measure.basis.name}|${_folded(measure.preparation)}';
      seen.putIfAbsent(key, () => measure);
    }
    return seen.values.toList();
  }

  static List<PortionMeasure> _rankedForChoice(
    List<PortionMeasure> options,
    Quantity amount,
  ) {
    final List<PortionMeasure> ranked = List<PortionMeasure>.of(options)
      ..sort((PortionMeasure a, PortionMeasure b) {
        final int byRank = _rank(a, amount).compareTo(_rank(b, amount));
        if (byRank != 0) return byRank;
        // Stable and order-independent: reordering the search results must
        // never change which form is offered first, let alone which answer
        // a cook ends up with.
        return (_folded(a.preparation) ?? '').compareTo(
          _folded(b.preparation) ?? '',
        );
      });
    return List<PortionMeasure>.unmodifiable(ranked);
  }

  /// The single form a line names, or null when it names none or several.
  static String? _soleFormNamed(String? preparation) {
    final String? folded = _folded(preparation);
    if (folded == null) return null;
    return _namesSeveralForms(preparation) ? null : folded;
  }

  /// Whether in-shell evidence is wanted here.
  ///
  /// An in-shell row answers a different question from the rest. USDA's
  /// sunflower record states "cup" at 140 g and "cup, with hulls, edible
  /// yield" at 46 g: the second is how much kernel you get from a cup of
  /// unshelled seeds, not what a cup of this food weighs. Offering it beside
  /// the first would turn an answered line into a question, and picking it
  /// by accident would cost two thirds of the ingredient.
  ///
  /// So it is held back unless the cook or the food actually says shells.
  static bool _namesShells(String? text) {
    final String? folded = _folded(text);
    if (folded == null) return false;
    return folded.contains('in shell') ||
        folded.contains('in-shell') ||
        folded.contains('with hulls') ||
        folded.contains('unshelled');
  }

  /// Whether the line offers the cook a choice in its own words.
  ///
  /// "Chopped or torn" is two instructions, and an app that silently picks
  /// one of them has decided something the recipe deliberately left open.
  static bool _namesSeveralForms(String? preparation) {
    final String? folded = _folded(preparation);
    if (folded == null) return false;
    return folded.contains(' or ') || folded.contains('/');
  }

  static String? _folded(String? value) {
    final String? trimmed = value?.trim().toLowerCase();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}
