import 'package:meta/meta.dart';

/// A measured pot, and the share of it somebody ate (review N12).
///
/// Foods already take a raw weight. A recipe only took servings, so a cook
/// weighing 320 g of chilli had to work out what fraction of the pot that was
/// before they could log it. This records the two weights instead and lets
/// the arithmetic happen here.
///
/// **The batch weight is the person's, never a sum of raw ingredients.**
/// Water leaves a braise and enters a risotto; raw grams are not cooked
/// grams, and a derived yield would be a confident wrong answer. If nobody
/// weighed the pot there is no [CookedBatch] — servings stay the default,
/// which is what N12 asks for.
///
/// **Per log, not per recipe.** Two batches of the same chilli legitimately
/// weigh different amounts, and both people eating from one pot record their
/// own share of it. So this is frozen into the log's snapshot alongside the
/// macros (spec §4), where correcting the recipe tomorrow cannot reach it.
@immutable
class CookedBatch {
  const CookedBatch._({
    required this.batchGrams,
    required this.eatenGrams,
    required this.batchServings,
  });

  /// Builds a basis, or null if the numbers cannot describe a pot.
  ///
  /// Both weights must be positive and finite, and the batch must have a
  /// positive serving count to scale against. Returning null rather than
  /// throwing because this sits on the logging path: a bad number should stop
  /// the basis being recorded, not stop the meal being logged.
  ///
  /// `double.tryParse` accepts 'NaN' and 'Infinity' and hands back doubles,
  /// so `isFinite` is checked rather than assumed — the same hole the macro
  /// target validator had.
  static CookedBatch? tryFrom({
    required double batchGrams,
    required double eatenGrams,
    required double batchServings,
  }) {
    if (!_usable(batchGrams) ||
        !_usable(eatenGrams) ||
        !_usable(batchServings)) {
      return null;
    }
    return CookedBatch._(
      batchGrams: batchGrams,
      eatenGrams: eatenGrams,
      batchServings: batchServings,
    );
  }

  static bool _usable(double value) =>
      value.isFinite && value > 0 && value < 1e9;

  /// What the whole finished batch weighed, as measured.
  final double batchGrams;

  /// What this person ate of it.
  final double eatenGrams;

  /// How many servings the recipe said the batch made, at log time.
  ///
  /// Frozen here because it is the denominator the stored `servings` count
  /// was derived through. A recipe rescaled from 4 to 6 servings tomorrow
  /// must not change what this meal says it was — and without this number,
  /// reading the share back would silently use the new yield.
  final double batchServings;

  /// The share of the pot this portion was, between 0 and more than 1.
  ///
  /// Can exceed 1: somebody who ate 1,700 g of a 1,600 g batch has had a
  /// little more than the pot, probably because the measured weight was of
  /// the pot before a top-up. Recording it honestly beats clamping it to a
  /// number nobody ate.
  double get fractionOfBatch => eatenGrams / batchGrams;

  /// The serving count this share works out to, which is what gets stored.
  double get servings => fractionOfBatch * batchServings;

  Map<String, Object?> toJson() => <String, Object?>{
    'batch_grams': batchGrams,
    'eaten_grams': eatenGrams,
    'batch_servings': batchServings,
  };

  /// Reads a basis back, or null if it is absent or unusable.
  ///
  /// Null for anything malformed, for the reason the snapshot mapper gives
  /// about `coverage`: a meal frozen before this existed, or written by a
  /// version this one cannot read, was not logged by weight — and inventing
  /// a pot for it would put a claim into history nobody made.
  static CookedBatch? fromJson(Object? raw) {
    if (raw is! Map<String, Object?>) return null;
    // A pot whose share was corrected away is no longer evidence of the
    // count, and must not come back just because it still parses. The same
    // guard, and the same key, `LoggedPortion.fromJson` uses — without it the
    // invalidated record written by `MealPlanEntry.log` would be read
    // straight back as live.
    if (raw.containsKey('invalidated') && raw['invalidated'] != false) {
      return null;
    }
    final double? batch = _number(raw['batch_grams']);
    final double? eaten = _number(raw['eaten_grams']);
    final double? servings = _number(raw['batch_servings']);
    if (batch == null || eaten == null || servings == null) return null;
    return tryFrom(
      batchGrams: batch,
      eatenGrams: eaten,
      batchServings: servings,
    );
  }

  static double? _number(Object? value) =>
      value is num && value.isFinite ? value.toDouble() : null;

  /// Whether this basis still describes the count a snapshot stores.
  ///
  /// The same check [LoggedPortion.matchesServings] makes, for the same
  /// reason: an older client can correct the portion on an entry while
  /// preserving this object, and a basis that no longer agrees with the
  /// count must not be presented as evidence of it.
  bool matchesServings(double stored) =>
      (servings - stored).abs() <= 1e-6 * (stored.abs() < 1 ? 1 : stored.abs());

  @override
  bool operator ==(Object other) =>
      other is CookedBatch &&
      other.batchGrams == batchGrams &&
      other.eatenGrams == eatenGrams &&
      other.batchServings == batchServings;

  @override
  int get hashCode => Object.hash(batchGrams, eatenGrams, batchServings);

  @override
  String toString() =>
      'CookedBatch(${eatenGrams}g of ${batchGrams}g, '
      '$batchServings servings)';
}
