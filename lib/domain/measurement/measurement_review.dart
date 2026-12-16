/// Everything one recipe's measurement review needs to show (spec §5.2).
///
/// One consolidated pass rather than a prompt per line. The reported salad
/// had three lines wearing *"no serving in tbsp. Tap to fix."* and a fourth
/// whose calculation nobody could see; fixing them one at a time means four
/// trips through a picker that was never the problem, because the food was
/// already right every time.
///
/// Built from pure data so it can be tested without a screen, and so the
/// same rows can answer a review, a receipt and a repair queue without three
/// slightly different ideas of what is outstanding.
library;

import 'package:meta/meta.dart';

import '../models/food.dart';
import '../models/recipe.dart';
import '../units/portion_measure.dart';
import 'measure_library.dart';
import 'measurement_choice.dart';
import 'measurement_resolution.dart';
import 'measurement_resolver.dart';

/// One ingredient line, as the review sees it.
@immutable
class MeasurementReviewRow {
  const MeasurementReviewRow({
    required this.ingredient,
    required this.food,
    required this.resolution,
    required this.reviewed,
  });

  final RecipeIngredient ingredient;
  final Food? food;
  final MeasurementResolution resolution;

  /// The decision already recorded for this line, if any.
  final MeasurementChoice? reviewed;

  bool get needsInput => resolution.needsReview;

  /// What to offer on the row.
  ///
  /// The packet's two labels: a row with evidence that does not pin a form
  /// asks you to choose, and a row with no evidence at all asks for a weight.
  /// They look identical today and want opposite things.
  String get actionLabel => switch (resolution.outcome) {
    MeasurementOutcome.needsPreparationChoice => 'Choose preparation',
    MeasurementOutcome.weightNeeded => 'Weight needed',
    MeasurementOutcome.noFood => 'Choose a food',
    MeasurementOutcome.noQuantity => 'Add an amount',
    MeasurementOutcome.resolved => '',
  };
}

/// A recipe's review, split the way the screen reads it.
@immutable
class MeasurementReview {
  const MeasurementReview({required this.rows});

  final List<MeasurementReviewRow> rows;

  /// Outstanding decisions, first — the packet's "bring them to the top".
  List<MeasurementReviewRow> get needsInput => <MeasurementReviewRow>[
    for (final MeasurementReviewRow row in rows)
      if (row.needsInput) row,
  ];

  /// Settled lines, kept inspectable rather than hidden. A cook checking a
  /// number wants to see the ones that are right as much as the ones that
  /// are not.
  List<MeasurementReviewRow> get ready => <MeasurementReviewRow>[
    for (final MeasurementReviewRow row in rows)
      if (!row.needsInput) row,
  ];

  int get outstanding => needsInput.length;

  /// Whether this review is worth showing at all.
  ///
  /// "Avoid an extra mandatory screen when all quantities are understood."
  /// A recipe whose every line already resolves should not make anybody tap
  /// through a page confirming it.
  bool get isWorthShowing => outstanding > 0;

  /// Reads a recipe and works out what is outstanding.
  static MeasurementReview forRecipe({
    required Recipe recipe,
    required Map<String, Food> foods,
    Map<String, MeasurementChoice> reviewed =
        const <String, MeasurementChoice>{},
    Map<String, List<PortionMeasure>> householdRules =
        const <String, List<PortionMeasure>>{},
  }) {
    final List<MeasurementReviewRow> rows = <MeasurementReviewRow>[];
    for (final RecipeIngredient line in recipe.allIngredients) {
      // A line nobody has to match is not a gap, and a deliberately excluded
      // one is a decision rather than an omission. Neither belongs here.
      if (line.needsNoMatch || line.isOptional) continue;
      if (line.quantity == null) continue;

      final Food? food = line.foodId == null ? null : foods[line.foodId];
      // A line with no food is the matching flow's business, not this one:
      // `needsReview` deliberately covers only a preparation choice and a
      // missing weight, so an unmatched line would otherwise sit under
      // "Ready to use" with a blank weight beside it — which is the exact
      // species of silent omission this screen exists to end. The repair
      // queue already counts it, and says so on the receipt.
      if (food == null) continue;
      final MeasurementChoice? choice = reviewed[line.id];
      final MeasurementResolution resolution = MeasurementResolver.resolve(
        MeasurementRequest(
          amount: line.quantity,
          food: food,
          preparation: line.prepNote,
          reviewed: choice,
          measures: measuresFor(
            line: line,
            food: food,
            householdRules: householdRules,
          ),
        ),
      );
      rows.add(
        MeasurementReviewRow(
          ingredient: line,
          food: food,
          resolution: resolution,
          reviewed: choice,
        ),
      );
    }
    return MeasurementReview(rows: rows);
  }

  /// Every measure available for a line, strongest source first.
  ///
  /// Order matters only as a tiebreak — the resolver ranks properly — but
  /// what the household measured itself goes in ahead of a published
  /// reference, because somebody in this kitchen put it on a scale.
  static List<PortionMeasure> measuresFor({
    required RecipeIngredient line,
    required Food? food,
    Map<String, List<PortionMeasure>> householdRules =
        const <String, List<PortionMeasure>>{},
  }) => <PortionMeasure>[
    if (food != null) ...?householdRules[food.id],
    ...MeasureLibrary.lookup(line.name),
  ];
}
