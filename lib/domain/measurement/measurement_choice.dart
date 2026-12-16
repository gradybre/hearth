/// A decision somebody made about what one recipe line weighs (spec §5.2).
///
/// Kept apart from the food on purpose. An ingredient can have exactly the
/// right food behind it and still not know what two cups of it weigh, and the
/// repair for that must not require inventing a second food or retyping a
/// nutrition panel. Food identity, measurement and household preference are
/// three questions, and this type answers only the second.
library;

import 'package:meta/meta.dart';

import '../units/portion_measure.dart';

/// How far a decision reaches.
enum MeasurementScope {
  /// This line of this recipe. The default, and deliberately so: most
  /// measurements are a fact about tonight's dinner, not a household rule.
  thisRecipe,

  /// Remembered for the household, for this food in this form.
  ///
  /// Only ever reached through a separate, unchecked opt-in. The packet's
  /// rule is that cancelling a review must not create one of these, and that
  /// reusing one must not alter recipes that were saved before it existed.
  household,
}

/// A reviewed measurement attached to one ingredient line.
@immutable
class MeasurementChoice {
  const MeasurementChoice({
    required this.ingredientId,
    required this.foodId,
    required this.measure,
    required this.reviewedAt,
    this.scope = MeasurementScope.thisRecipe,
    this.againstPreparation,
  });

  /// The line this belongs to.
  ///
  /// `RecipeIngredient.id`, never its position: sections get reordered and
  /// quantities get edited, and a measurement that travelled by index would
  /// land on its neighbour. A recipe with two lettuce lines in different
  /// sections, one chopped and one torn, is the case that breaks anything
  /// weaker than an id.
  final String ingredientId;

  /// The food this decision was made against.
  ///
  /// Stored so the decision can be *invalidated*. Swapping the matched food
  /// changes what the question even means, and a weight reviewed for iceberg
  /// lettuce must not quietly go on applying to romaine.
  final String foodId;

  /// What was chosen.
  final PortionMeasure measure;

  final DateTime reviewedAt;

  final MeasurementScope scope;

  /// The line's own preparation wording when the decision was made.
  ///
  /// Editing "chopped" to "shredded" is a new question, and this is how the
  /// review screen knows to ask it again rather than carry a stale answer
  /// forward.
  final String? againstPreparation;

  /// Whether this decision still applies to a line matched to [currentFoodId]
  /// and reading [currentPreparation].
  ///
  /// Deliberately strict. A stale measurement is worse than a missing one,
  /// because a missing one shows up in the repair queue and a stale one shows
  /// up as a confident wrong number.
  bool appliesTo({
    required String? currentFoodId,
    required String? currentPreparation,
  }) =>
      currentFoodId == foodId &&
      _fold(currentPreparation) == _fold(againstPreparation);

  MeasurementChoice copyWith({
    PortionMeasure? measure,
    MeasurementScope? scope,
    DateTime? reviewedAt,
    String? againstPreparation,
  }) => MeasurementChoice(
    ingredientId: ingredientId,
    foodId: foodId,
    measure: measure ?? this.measure,
    reviewedAt: reviewedAt ?? this.reviewedAt,
    scope: scope ?? this.scope,
    againstPreparation: againstPreparation ?? this.againstPreparation,
  );

  static String? _fold(String? value) {
    final String? trimmed = value?.trim().toLowerCase();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}
