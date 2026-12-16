/// Reading USDA FoodData Central portion rows into [PortionMeasure]s.
///
/// The wire format is not what you would guess. A record's `foodPortions`
/// carry a `measureUnit`, and for SR Legacy it is almost always the literal
/// string "undetermined" — the real unit is buried in free text:
///
///     {"amount": 1.0, "modifier": "cup, chopped (1/2\" pieces, loosely
///      packed)", "gramWeight": 57.0, "measureUnit": {"name": "undetermined"}}
///
/// So the unit, the preparation and the edible state all have to be read out
/// of one human sentence, and read *conservatively*: the same lettuce record
/// also carries "cup shredded" at 72 g, and a parser that shrugged and called
/// both of them "cup" would hand the resolver two contradictory numbers with
/// nothing to tell them apart.
///
/// Three real rows from the records this was built against, each a trap:
///
///   - Balsamic vinegar states `tbsp` at 16 g **and** `cup` at 255 g. Two
///     tablespoons off the cup row is 31.875 g; off the tablespoon row it is
///     32 g. The cup figure was rounded to the cup, and dividing it by eight
///     multiplies that rounding straight back up.
///   - Sunflower seeds state `cup` at 140 g and `cup, with hulls, edible
///     yield` at 46 g, three times apart, in the same record.
///   - Iceberg lettuce states nine portions, of which only two are volumes.
///     The rest are heads and leaves.
library;

import '../units/portion_measure.dart';
import '../units/quantity.dart';
import '../units/unit.dart';

/// One portion row as FDC states it.
class UsdaPortionRow {
  const UsdaPortionRow({
    required this.amount,
    required this.gramWeight,
    this.modifier,
    this.measureUnitName,
    this.portionDescription,
  });

  final num? amount;
  final num? gramWeight;
  final String? modifier;
  final String? measureUnitName;
  final String? portionDescription;
}

abstract final class UsdaPortionParser {
  /// Densities outside this window are a misparse, not a light or heavy food.
  ///
  /// Public because phase 5 checks a model's proposed weight against the same
  /// window, and two windows would eventually disagree about the same food.
  ///
  /// Puffed cereal sits near 0.05 g/ml and honey near 1.42; the window is
  /// wider than both on purpose, because its job is to catch a row whose
  /// units were read wrongly, not to second-guess an unusual ingredient.
  static const double minGramsPerMl = 0.02;
  static const double maxGramsPerMl = 3.0;

  /// Every usable volume measure in [rows], for a food identified by
  /// [locator] at [version].
  ///
  /// Count portions — heads, leaves, slices — are deliberately **not**
  /// returned yet. They are real and useful, and they share [UnitKind.count]
  /// with every other countable thing, so "1 head" would answer a recipe
  /// asking for two leaves. That is the same hundredfold mistake a pinch
  /// answering for a packet once made here, and it is left as a known gap
  /// rather than reintroduced quietly.
  static List<PortionMeasure> measuresFrom(
    List<UsdaPortionRow> rows, {
    required String locator,
    String? version,
    String? displayName,
  }) {
    final List<PortionMeasure> measures = <PortionMeasure>[];
    final Set<String> seen = <String>{};
    for (final UsdaPortionRow row in rows) {
      final PortionMeasure? measure = parseRow(
        row,
        locator: locator,
        version: version,
        displayName: displayName,
      );
      if (measure == null) continue;
      // The same form twice in one record is a duplicate, not a second
      // opinion. First wins; nothing here averages two sources.
      final String key =
          '${measure.portion.preferredUnit?.id}|${measure.preparation}'
          '|${measure.basis.name}';
      if (!seen.add(key)) continue;
      measures.add(measure);
    }
    return measures;
  }

  /// One row, or null when it cannot be read with confidence.
  static PortionMeasure? parseRow(
    UsdaPortionRow row, {
    required String locator,
    String? version,
    String? displayName,
  }) {
    final num? amount = row.amount;
    final num? grams = row.gramWeight;
    if (amount == null || grams == null) return null;
    final double portionAmount = amount.toDouble();
    final double gramWeight = grams.toDouble();
    if (!portionAmount.isFinite || portionAmount <= 0) return null;
    if (!gramWeight.isFinite || gramWeight <= 0) return null;

    final String text = _text(row);
    if (text.isEmpty) return null;

    final _UnitRead? read = _readUnit(text);
    if (read == null) return null;
    if (read.unit.kind != UnitKind.volume) return null;

    final Quantity portion = Quantity.of(portionAmount, read.unit);
    final double density = gramWeight / portion.canonicalAmount;
    if (density < minGramsPerMl || density > maxGramsPerMl) return null;

    return PortionMeasure(
      portion: portion,
      grams: gramWeight,
      preparation: read.preparation,
      basis: _basisOf(text),
      source: MeasureSource(
        kind: MeasureSourceKind.usda,
        locator: locator,
        version: version,
        displayName: displayName,
      ),
    );
  }

  static String _text(UsdaPortionRow row) {
    final String modifier = (row.modifier ?? '').trim();
    if (modifier.isNotEmpty) return modifier.toLowerCase();
    // Some records put the wording in `portionDescription` instead, and a
    // few state a real unit on `measureUnit`.
    final String described = (row.portionDescription ?? '').trim();
    if (described.isNotEmpty) return described.toLowerCase();
    final String unitName = (row.measureUnitName ?? '').trim().toLowerCase();
    return unitName == 'undetermined' ? '' : unitName;
  }

  /// Pulls the unit off the front of [text], leaving the preparation.
  ///
  /// Only the front. A unit word appearing later is describing something
  /// else — "miniature box (.5 oz)" is a box, not half an ounce — and
  /// reading it as the portion's unit is how a box of raisins becomes a
  /// fluid measure.
  static _UnitRead? _readUnit(String text) {
    final String cleaned = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    // "fl oz" before "oz", longest first, so the two-word unit wins.
    for (final String word in _volumeWords) {
      if (cleaned == word) {
        return _UnitRead(_volumeUnits[word]!, null);
      }
      for (final String separator in <String>[', ', ' ', '(']) {
        final String prefix = '$word$separator';
        if (cleaned.startsWith(prefix)) {
          final String rest = cleaned
              .substring(separator == '(' ? word.length : prefix.length)
              .trim();
          return _UnitRead(_volumeUnits[word]!, _preparation(rest));
        }
      }
    }
    return null;
  }

  static String? _preparation(String rest) {
    final String trimmed = rest
        .replaceAll(RegExp(r'^[(\s,]+'), '')
        .replaceAll(RegExp(r'[)\s,]+$'), '')
        .trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// What state the food was in, where the wording says so.
  static EdibleBasis _basisOf(String text) {
    if (text.contains('with hulls') ||
        text.contains('in shell') ||
        text.contains('in-shell')) {
      return EdibleBasis.inShell;
    }
    if (text.contains('shelled') || text.contains('without hulls')) {
      return EdibleBasis.shelled;
    }
    if (text.contains('drained')) return EdibleBasis.drained;
    // "not packed" and "loosely packed" both have to be read before
    // "packed", or every loose measure reports itself as a packed one.
    if (text.contains('not packed') || text.contains('loosely packed')) {
      return EdibleBasis.loose;
    }
    if (text.contains('packed')) return EdibleBasis.packed;
    return EdibleBasis.unspecified;
  }

  static const Map<String, Unit> _volumeUnits = <String, Unit>{
    'fl oz': Units.flOz,
    'fluid ounce': Units.flOz,
    'tablespoon': Units.tbsp,
    'teaspoon': Units.tsp,
    'tbsp': Units.tbsp,
    'tsp': Units.tsp,
    'cup': Units.cup,
    'cups': Units.cup,
    'quart': Units.quart,
    'pint': Units.pint,
    // "liter", not "litre": FoodData Central is an American source and
    // spells it that way, so the other spelling would match nothing.
    'liter': Units.litre,
    'ml': Units.millilitre,
  };

  /// Longest first, so "fluid ounce" is not read as "fl oz" + junk and
  /// "cups" is not read as "cup" + "s".
  static final List<String> _volumeWords = _volumeUnits.keys.toList()
    ..sort((String a, String b) => b.length.compareTo(a.length));
}

class _UnitRead {
  const _UnitRead(this.unit, this.preparation);
  final Unit unit;
  final String? preparation;
}
