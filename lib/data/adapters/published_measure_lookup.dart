import '../../domain/units/portion_measure.dart';
import '../../domain/units/unit.dart';
import 'nutrition_source.dart';
import 'usda_portion_lookup.dart';

/// One published record that can answer what a household measure weighs.
///
/// The record's own name travels with it because the user is choosing between
/// records, not between numbers: "Cream, fluid, half and half" and "Cream,
/// half and half, fat free" state different weights for the same cup, and
/// nothing but the name tells them apart.
class PublishedMeasureCandidate {
  const PublishedMeasureCandidate({
    required this.recordName,
    required this.fdcId,
    required this.measures,
  });

  /// What the source calls this record.
  final String recordName;

  final int fdcId;

  /// The locator to store on the food, so this is asked once and not again.
  String get locator => 'fdc:$fdcId';

  /// Documented measures in the unit that was asked about, strongest first.
  final List<PortionMeasure> measures;
}

/// Where a published weight comes from.
///
/// An interface because the catalogue is a swappable adapter like every other
/// external source here (CLAUDE.md non-negotiable 7): the screen asks this
/// question, and what answers it — USDA today, something else later, a fake
/// in a test — is not the screen's business.
abstract interface class PublishedMeasureSource {
  /// Published records stating a measure for [ingredient] in [unit].
  Future<List<PublishedMeasureCandidate>> forIngredient(
    String ingredient, {
    required Unit unit,
    int limit,
  });
}

/// Finds a published weight for an ingredient nothing in the kitchen knows.
///
/// The gap this closes: a food whose label states only "100 g" carries no
/// volume at all, so [Food.ownGramsPerMillilitre] has nothing to derive from
/// and the curated library only answers for ingredients somebody has written
/// a row for. Before this, the only routes left were typing a conversion by
/// hand or paying a model to guess one — and a typed conversion is a number
/// with no source, which is the thing §5.5 exists to prevent.
///
/// So: search the published catalogue by the **recipe's own words**, not the
/// matched food's name. The food is whatever packet was scanned; the line is
/// what is being cooked, and it is the line that has to be answered. A line
/// reading "half-and-half" finds "Cream, fluid, half and half" whatever the
/// carton in the fridge happens to be called.
///
/// Two rules carried over from [UsdaPortionLookup], for the same reasons:
/// this never throws, and a source that cannot be reached returns nothing
/// rather than an error that costs the screen its contents.
class PublishedMeasureLookup implements PublishedMeasureSource {
  PublishedMeasureLookup({
    required NutritionSource catalogue,
    required UsdaPortionLookup portions,
  }) : _catalogue = catalogue,
       _portions = portions;

  final NutritionSource _catalogue;
  final UsdaPortionLookup _portions;

  /// How many records to offer. Beyond a handful this is a catalogue browser
  /// rather than a question with an answer.
  static const int maxCandidates = 5;

  /// Published records stating a measure for [ingredient] in [unit].
  ///
  /// Empty when the catalogue has nothing, when nothing it has states this
  /// unit, or when it could not be reached — three different situations that
  /// the caller distinguishes by asking [UsdaPortionLookup.stateOf], exactly
  /// as the search screen does. Returning an empty list for all three keeps
  /// the failure out of the caller's happy path.
  @override
  Future<List<PublishedMeasureCandidate>> forIngredient(
    String ingredient, {
    required Unit unit,
    int limit = maxCandidates,
  }) async {
    final String query = ingredient.trim();
    if (query.isEmpty || limit <= 0) {
      return const <PublishedMeasureCandidate>[];
    }

    final List<NutritionMatch> matches;
    try {
      matches = await _catalogue.search(query, limit: limit * 2);
    } on Object {
      // Losing a weight is small; losing the screen is not.
      return const <PublishedMeasureCandidate>[];
    }

    // Only records this can actually ask about. A match with no locator came
    // from somewhere that does not publish portions, and guessing an id from
    // a name is the uncheckable citation rule 1 of the library forbids.
    final Map<int, String> byId = <int, String>{};
    for (final NutritionMatch match in matches) {
      final int? id = _fdcIdOf(match.food.externalRef);
      if (id == null || byId.containsKey(id)) continue;
      byId[id] = match.food.name;
      if (byId.length >= limit) break;
    }
    if (byId.isEmpty) return const <PublishedMeasureCandidate>[];

    final Map<int, List<PortionMeasure>> portions = await _portions.measuresFor(
      byId.keys,
    );

    final List<PublishedMeasureCandidate> candidates =
        <PublishedMeasureCandidate>[];
    for (final MapEntry<int, String> entry in byId.entries) {
      final List<PortionMeasure> stated = <PortionMeasure>[
        for (final PortionMeasure m in portions[entry.key] ?? const [])
          if (m.statesUnit(unit)) m,
      ];
      // A record that states no measure in this unit answers nothing here.
      // Offering it with an empty list would be offering the user a row that
      // cannot be tapped.
      if (stated.isEmpty) continue;
      candidates.add(
        PublishedMeasureCandidate(
          recordName: entry.value,
          fdcId: entry.key,
          measures: stated,
        ),
      );
    }
    return candidates;
  }

  /// The numeric id inside an `fdc:<id>` locator, or null for anything else.
  ///
  /// `off:<barcode>` deliberately returns null: Open Food Facts publishes no
  /// portion table, so an OFF-sourced food cannot be asked this question even
  /// though it carries a perfectly good locator.
  static int? _fdcIdOf(String? externalRef) {
    const String prefix = 'fdc:';
    if (externalRef == null || !externalRef.startsWith(prefix)) return null;
    return int.tryParse(externalRef.substring(prefix.length));
  }
}
