/// Turning a resolved measurement into nutrition (spec §5.2).
///
/// Deliberately the only arithmetic step after [MeasurementResolver]: the
/// resolver decides *which* evidence answers and this multiplies by it, so
/// there is exactly one place where a ratio meets a nutrient. Nothing here
/// rounds — the packet's rule is full precision carried until formatting, and
/// every screen formats at the very end.
library;

import '../models/food.dart';
import '../models/macros.dart';
import '../units/unit.dart';
import 'measurement_resolution.dart';

abstract final class MeasurementMacros {
  /// What [resolution] contributes, on [food]'s own nutrient values.
  ///
  /// The selected food's nutrients are always the ones used, even when the
  /// *weight* was borrowed from a compatible generic reference. Borrowing a
  /// USDA cup weight to size a branded raisin is sound; borrowing USDA's
  /// calories for it is not, and keeping the two apart is what makes the
  /// first safe.
  ///
  /// Returns null when the line contributes nothing knowable, which is not
  /// the same as zero and must never be added in as one.
  static Macros? of(Food food, MeasurementResolution resolution) {
    if (!resolution.isResolved) return null;

    final double? count = resolution.servingCount;
    final ServingOption? serving = resolution.serving;
    if (count != null && serving != null) {
      return serving.macros.scaledBy(count);
    }

    final double? grams = resolution.grams;
    if (grams == null) return null;

    final ServingOption? basis = _massBasis(food);
    if (basis == null) return null;
    final double basisGrams = basis.amount.canonicalAmount;
    if (!basisGrams.isFinite || basisGrams == 0) return null;

    return basis.macros.scaledBy(grams / basisGrams);
  }

  /// The food's nutrition stated against a weight, which is what a resolved
  /// gram figure has to be multiplied against.
  static ServingOption? _massBasis(Food food) =>
      food.servingForKind(UnitKind.mass);
}
