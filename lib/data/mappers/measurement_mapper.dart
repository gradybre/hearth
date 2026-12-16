/// Moving a reviewed measurement between the domain and SQL.
///
/// The one rule that shapes this file: a row written by a *newer* build must
/// not break an older one. The two phones in a household update at different
/// moments (§9), so an enum name this build has never heard of will arrive,
/// and throwing on it would take a sync down over a word.
///
/// So unknown values degrade instead. An unknown preparation state becomes
/// "unspecified", which matches only another unspecified row and therefore
/// claims nothing. An unknown source becomes an estimate, because a figure
/// whose provenance this build cannot read is exactly the kind that should
/// not wear full confidence.
library;

import '../../domain/measurement/measurement_choice.dart';
import '../../domain/units/portion_measure.dart';
import '../../domain/units/quantity.dart';
import 'quantity_mapper.dart';

abstract final class MeasurementMapper {
  static String basisToSql(EdibleBasis basis) => basis.name;

  static EdibleBasis basisFromSql(String? value) {
    for (final EdibleBasis basis in EdibleBasis.values) {
      if (basis.name == value) return basis;
    }
    return EdibleBasis.unspecified;
  }

  static String sourceKindToSql(MeasureSourceKind kind) => kind.name;

  /// Null when this build does not recognise the name, which the caller reads
  /// as "treat it as an estimate".
  static MeasureSourceKind? sourceKindFromSql(String? value) {
    for (final MeasureSourceKind kind in MeasureSourceKind.values) {
      if (kind.name == value) return kind;
    }
    return null;
  }

  static String scopeToSql(MeasurementScope scope) => scope.name;

  static MeasurementScope scopeFromSql(String? value) =>
      value == MeasurementScope.household.name
      ? MeasurementScope.household
      : MeasurementScope.thisRecipe;

  /// Rebuilds a measure, or null when the stored row cannot make one.
  ///
  /// A row with a nonpositive weight or portion is refused here as well as by
  /// the database's own CHECK, because a row can also arrive over sync from a
  /// build whose checks differed, and a division by zero downstream is worse
  /// than a missing measurement.
  static PortionMeasure? measureFromSql({
    required double? portionCanonical,
    required String? portionKind,
    required String? portionUnit,
    required double? grams,
    required String? preparation,
    required String? basis,
    required String? sourceKind,
    required String? sourceLocator,
    required String? sourceVersion,
    required String? sourceDisplayName,
    required bool isApproximate,
  }) {
    final Quantity? portion = QuantityMapper.fromSql(
      canonicalAmount: portionCanonical,
      kind: portionKind,
      unitId: portionUnit,
    );
    if (portion == null) return null;
    if (grams == null || !grams.isFinite || grams <= 0) return null;
    if (!portion.canonicalAmount.isFinite || portion.canonicalAmount <= 0) {
      return null;
    }

    final MeasureSourceKind? kind = sourceKindFromSql(sourceKind);
    return PortionMeasure(
      portion: portion,
      grams: grams,
      preparation: preparation,
      basis: basisFromSql(basis),
      // An unreadable provenance is a reason to hedge, not to discard: the
      // weight is probably right and somebody reviewed it, but this build
      // cannot say who vouched for it.
      isApproximate: isApproximate || kind == null,
      source: MeasureSource(
        kind: kind ?? MeasureSourceKind.curated,
        locator: sourceLocator,
        version: sourceVersion,
        displayName: sourceDisplayName,
      ),
    );
  }
}
