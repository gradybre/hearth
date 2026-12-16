/// What a line's measurement question resolved to, and why (spec §5.2).
library;

import 'package:meta/meta.dart';

import '../models/food.dart';
import '../units/portion_measure.dart';

/// Which rule answered the line.
///
/// Carried all the way to the receipt. "About 32 g" with no account of where
/// the 32 came from is the state this whole project is replacing, so every
/// resolution names its rule and every screen that shows a number can show
/// this beside it.
enum MeasurementReason {
  /// Somebody reviewed this exact line and said so.
  reviewedForThisLine,

  /// The household remembered this food in this form.
  rememberedByHousehold,

  /// The food states a serving in exactly these units, with its own macros.
  /// No weight is involved and none should be invented.
  directServing,

  /// Mass against mass, or volume against volume, on the food's own basis:
  /// three ounces against a per-100 g record needs arithmetic, not evidence.
  sameKindServing,

  /// A documented portion on the food's own source record.
  foodOwnMeasure,

  /// Hearth's offline reference library.
  curatedReference,

  /// A reviewed package relationship.
  packageRelationship,

  /// The generic density-by-name table: the weakest rule, and the last.
  genericDensity,

  /// A model's proposal, accepted by a human but never promoted.
  aiEstimate,
}

/// How a line's measurement question came out.
enum MeasurementOutcome {
  /// Answered. Nutrition can be calculated.
  resolved,

  /// There is evidence, but it does not say which form the cook meant.
  /// "Chopped or torn" against a chopped-only reference is this.
  needsPreparationChoice,

  /// Matched to the right food, and still nothing can say what it weighs.
  /// The cook can weigh it, read a label, ask, or skip.
  weightNeeded,

  /// No food behind the line yet, so the question cannot be asked.
  noFood,

  /// No quantity on the line.
  noQuantity,
}

/// The answer, with everything a screen or a receipt needs to explain it.
@immutable
class MeasurementResolution {
  const MeasurementResolution._({
    required this.outcome,
    required this.reason,
    this.grams,
    this.measure,
    this.serving,
    this.servingCount,
    this.candidates = const <PortionMeasure>[],
  });

  /// Answered through a weight: [grams] of the food, via [measure].
  factory MeasurementResolution.weighed({
    required double grams,
    required PortionMeasure measure,
    required MeasurementReason reason,
  }) => MeasurementResolution._(
    outcome: MeasurementOutcome.resolved,
    reason: reason,
    grams: grams,
    measure: measure,
  );

  /// Answered without any weight at all: the line is [servingCount] of a
  /// serving the food already states.
  ///
  /// "A gram conversion is unnecessary when a direct compatible serving
  /// already answers the line" — a quarter cup of cheddar against a food
  /// whose serving *is* a quarter cup is one serving, and turning that into
  /// grams and back is two chances to be wrong for no gain.
  factory MeasurementResolution.byServing({
    required ServingOption serving,
    required double servingCount,
    required MeasurementReason reason,
  }) => MeasurementResolution._(
    outcome: MeasurementOutcome.resolved,
    reason: reason,
    serving: serving,
    servingCount: servingCount,
  );

  /// There is evidence but it does not pin the form. [candidates] are the
  /// forms worth offering, in the order they should be shown.
  factory MeasurementResolution.choose(List<PortionMeasure> candidates) =>
      MeasurementResolution._(
        outcome: MeasurementOutcome.needsPreparationChoice,
        reason: MeasurementReason.curatedReference,
        candidates: List<PortionMeasure>.unmodifiable(candidates),
      );

  static const MeasurementResolution weightNeeded = MeasurementResolution._(
    outcome: MeasurementOutcome.weightNeeded,
    reason: MeasurementReason.genericDensity,
  );

  static const MeasurementResolution noFood = MeasurementResolution._(
    outcome: MeasurementOutcome.noFood,
    reason: MeasurementReason.genericDensity,
  );

  static const MeasurementResolution noQuantity = MeasurementResolution._(
    outcome: MeasurementOutcome.noQuantity,
    reason: MeasurementReason.genericDensity,
  );

  final MeasurementOutcome outcome;
  final MeasurementReason reason;

  /// The weight this line contributes, when a weight is what answered.
  final double? grams;

  /// The measure that supplied [grams].
  final PortionMeasure? measure;

  /// The nutrition row that answered, when no weight was needed. Carried
  /// rather than re-derived: finding it twice is how two screens come to
  /// disagree about the same line.
  final ServingOption? serving;

  /// How many of [serving] this line is.
  final double? servingCount;

  /// The forms to offer when [outcome] is a preparation choice.
  final List<PortionMeasure> candidates;

  bool get isResolved => outcome == MeasurementOutcome.resolved;

  /// Whether this line still needs a human before its nutrition can be
  /// trusted.
  bool get needsReview =>
      outcome == MeasurementOutcome.needsPreparationChoice ||
      outcome == MeasurementOutcome.weightNeeded;

  /// Whether the number should be shown hedged.
  ///
  /// An exact serving the food itself states is not an estimate. A weight
  /// borrowed from a compatible generic record is, and stays one through the
  /// receipt, the shopping list and the log.
  bool get isEstimate => measure?.isEstimate ?? false;
}
