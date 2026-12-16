/// Hearth's own offline reference measures (spec §5.2, §12).
///
/// Spec §12 parked a density library as an open decision. The reported salad
/// settled it: four of seven lines could not be calculated at all, because
/// knowing a food's nutrition per 100 g says nothing about what two cups of
/// it weigh. This is the table that answers that, and it is deliberately not
/// the existing [DensityTable].
///
/// The difference matters. A density is one number per food, so it says a cup
/// of lettuce weighs whatever a cup of lettuce weighs — and a cup of shredded
/// iceberg is 72 g where a cup of chopped is 57 g, a quarter apart, from the
/// same leaf. One number per food cannot hold that, which is why every row
/// here names its form and why two rows for one food is the normal case
/// rather than a conflict.
///
/// **Rules for adding a row.**
///
///   1. It names a published source and the version of it. No locator, no
///      row. "Everyone knows a cup of X is about Y" is not a source, and a
///      row that cannot be rechecked cannot be corrected when it is wrong.
///   2. It names the form it was measured in, and the state (shelled,
///      drained, packed) wherever those change the answer.
///   3. The weight is recorded for the portion the source states. A half-cup
///      row stays a half-cup row; pre-dividing to a per-unit rate rounds once
///      on the way in and multiplies that rounding back up on the way out.
///   4. Where a figure is borrowed from a compatible generic record rather
///      than the food's own, it is marked approximate and reads as an
///      estimate everywhere it is shown.
///
/// Everything here works with no network. A source outage costs reviewed and
/// cached answers nothing, which is the point of holding it locally at all.
library;

import '../text/text_normaliser.dart';
import '../units/portion_measure.dart';
import '../units/quantity.dart';
import '../units/unit.dart';

/// One reference measure, with the names it answers to.
class LibraryMeasure {
  const LibraryMeasure({
    required this.ingredient,
    required this.measure,
    this.aliases = const <String>[],
  });

  /// The food this describes, as plainly as it can be said.
  final String ingredient;

  /// Other wordings a recipe might use for the same thing.
  ///
  /// Only true synonyms. "Sultanas" belongs against raisins; "currants" does
  /// not, because they are a different fruit that happens to look similar in
  /// a bowl.
  final List<String> aliases;

  final PortionMeasure measure;
}

abstract final class MeasureLibrary {
  /// Why every row here is marked approximate.
  ///
  /// The table is keyed by what a *recipe* calls something — "raisins" — and
  /// applied to whatever food the cook matched, which may be a supermarket
  /// brand. USDA's 145 g cup is then a compatible generic reference borrowed
  /// for that brand, and the packet is explicit that such a borrow stays
  /// visible as an estimate.
  ///
  /// It is conservative rather than correct: when the matched food really is
  /// the USDA record the figure came from, the weight is exact and the badge
  /// overstates the doubt. Telling those apart needs the food's external
  /// source id, which is tracked separately from its local UUID — until that
  /// is carried through, erring towards "estimate" is the honest way round,
  /// because the opposite error is a borrowed number wearing full confidence.
  ///
  /// Bumped whenever a row is added, corrected or withdrawn.
  ///
  /// Stored alongside any measurement taken from here, so a saved recipe can
  /// still say which edition of the table answered it — and so a correction
  /// can be told from a disagreement.
  static const String version = '2026.12.1';

  /// Every reference measure, as a flat list.
  static final List<LibraryMeasure> entries = <LibraryMeasure>[
    // -----------------------------------------------------------------
    // The five the reported salad needed. These are the acceptance
    // packet's own references, with its NDB numbers.
    // -----------------------------------------------------------------
    LibraryMeasure(
      ingredient: 'lettuce, iceberg',
      aliases: <String>['iceberg lettuce', 'lettuce'],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 57,
        preparation: 'chopped',
        // USDA states this row as `cup, chopped (1/2" pieces, loosely
        // packed)`. Beside "shredded", "chopped" alone is the difference
        // between 114 g and 144 g described in one word nobody can picture.
        description: 'chopped, \u00bd-inch pieces, loosely packed',
        basis: EdibleBasis.loose,
        isApproximate: true,
        source: _sr28('11252'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'lettuce, iceberg',
      aliases: <String>['iceberg lettuce', 'lettuce'],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 72,
        preparation: 'shredded',
        basis: EdibleBasis.loose,
        isApproximate: true,
        source: _sr28('11252'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'raisins',
      aliases: <String>['seedless raisins', 'sultanas'],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 145,
        preparation: 'seedless, not packed',
        basis: EdibleBasis.loose,
        isApproximate: true,
        source: _sr28('09298'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'raisins',
      aliases: <String>['seedless raisins', 'sultanas'],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 165,
        preparation: 'seedless, packed',
        basis: EdibleBasis.packed,
        isApproximate: true,
        source: _sr28('09298'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'sunflower seeds',
      aliases: <String>['sunflower kernels', 'sunflower seed kernels'],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 140,
        preparation: 'dried kernels without hulls',
        basis: EdibleBasis.shelled,
        isApproximate: true,
        source: _sr28('12036'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'balsamic vinegar',
      aliases: <String>['balsamic'],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 14.78676478125,
          kind: UnitKind.volume,
          preferredUnit: Units.tbsp,
        ),
        grams: 16,
        preparation: 'plain balsamic',
        isApproximate: true,
        source: _sr27('02069'),
      ),
    ),
    // -----------------------------------------------------------------
    // The four categories the first pass left empty: liquids, grains,
    // nuts and grated cheese (progress doc, phase 3). Every row below was
    // pulled from FoodData Central on 2026-12-15 and carries the FDC id it
    // came from, so any of them can be rechecked in one request.
    //
    // Deliberately filed under the dataset the record actually belongs to
    // rather than SR28. The rows above were transcribed from the
    // acceptance packet, which cites SR28; these came from today's API, and
    // claiming an edition they were not read from would be exactly the
    // unrecheckable citation rule 1 exists to stop.
    //
    // The nuts are the interesting ones. Almonds carry four cup rows —
    // whole 143 g, slivered 108 g, ground 95 g, sliced 92 g — which is a
    // third of the weight between the first and the last, from one nut. A
    // single density per food cannot hold that, and that is the whole
    // argument for this table.
    // -----------------------------------------------------------------
    LibraryMeasure(
      ingredient: 'milk, whole',
      aliases: <String>['whole milk', 'milk'],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 244,
        isApproximate: true,
        source: _fdc('171265', 'SR Legacy'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'milk, whole',
      aliases: <String>['whole milk', 'milk'],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 14.78676478125,
          kind: UnitKind.volume,
          preferredUnit: Units.tbsp,
        ),
        grams: 15,
        isApproximate: true,
        source: _fdc('171265', 'SR Legacy'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'olive oil',
      aliases: <String>[
        'oil, olive',
        'extra virgin olive oil',
        'extra-virgin olive oil',
      ],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 216,
        isApproximate: true,
        source: _fdc('171413', 'SR Legacy'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'olive oil',
      aliases: <String>[
        'oil, olive',
        'extra virgin olive oil',
        'extra-virgin olive oil',
      ],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 14.78676478125,
          kind: UnitKind.volume,
          preferredUnit: Units.tbsp,
        ),
        grams: 13.5,
        isApproximate: true,
        source: _fdc('171413', 'SR Legacy'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'honey',
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 339,
        isApproximate: true,
        source: _fdc('169640', 'SR Legacy'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'honey',
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 14.78676478125,
          kind: UnitKind.volume,
          preferredUnit: Units.tbsp,
        ),
        grams: 21,
        isApproximate: true,
        source: _fdc('169640', 'SR Legacy'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'flour, all-purpose',
      aliases: <String>[
        'all-purpose flour',
        'plain flour',
        'white flour',
        'flour',
      ],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 125,
        isApproximate: true,
        source: _fdc('169761', 'SR Legacy'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'rice, white, long-grain',
      aliases: <String>[
        'white rice',
        'long-grain rice',
        'long grain rice',
        'rice',
      ],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 185,
        preparation: 'raw',
        description: 'raw, before cooking',
        isApproximate: true,
        source: _fdc('168877', 'SR Legacy'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'oats, rolled',
      aliases: <String>[
        'rolled oats',
        'old-fashioned oats',
        'quick oats',
        'oats',
      ],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 81,
        preparation: 'dry',
        description: 'dry, before cooking',
        isApproximate: true,
        source: _fdc('173904', 'SR Legacy'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'almonds',
      aliases: <String>['nuts, almonds'],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 143,
        preparation: 'whole',
        basis: EdibleBasis.shelled,
        isApproximate: true,
        source: _fdc('170567', 'SR Legacy'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'almonds',
      aliases: <String>['nuts, almonds'],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 108,
        preparation: 'slivered',
        basis: EdibleBasis.shelled,
        isApproximate: true,
        source: _fdc('170567', 'SR Legacy'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'almonds',
      aliases: <String>['nuts, almonds'],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 92,
        preparation: 'sliced',
        basis: EdibleBasis.shelled,
        isApproximate: true,
        source: _fdc('170567', 'SR Legacy'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'almonds',
      aliases: <String>['nuts, almonds'],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 95,
        preparation: 'ground',
        basis: EdibleBasis.shelled,
        isApproximate: true,
        source: _fdc('170567', 'SR Legacy'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'walnuts',
      aliases: <String>['nuts, walnuts', 'english walnuts'],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 117,
        preparation: 'chopped',
        basis: EdibleBasis.shelled,
        isApproximate: true,
        source: _fdc('170187', 'SR Legacy'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'walnuts',
      aliases: <String>['nuts, walnuts', 'english walnuts'],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 100,
        preparation: 'halves',
        description: 'shelled, about 50 halves',
        basis: EdibleBasis.shelled,
        isApproximate: true,
        source: _fdc('170187', 'SR Legacy'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'walnuts',
      aliases: <String>['nuts, walnuts', 'english walnuts'],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 80,
        preparation: 'ground',
        basis: EdibleBasis.shelled,
        isApproximate: true,
        source: _fdc('170187', 'SR Legacy'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'cheese, parmesan, grated',
      aliases: <String>[
        'grated parmesan',
        'parmesan',
        'parmesan cheese',
        'parmigiano-reggiano',
      ],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 100,
        preparation: 'grated',
        isApproximate: true,
        source: _fdc('171247', 'SR Legacy'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'cheese, parmesan, grated',
      aliases: <String>[
        'grated parmesan',
        'parmesan',
        'parmesan cheese',
        'parmigiano-reggiano',
      ],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 14.78676478125,
          kind: UnitKind.volume,
          preferredUnit: Units.tbsp,
        ),
        grams: 5,
        preparation: 'grated',
        isApproximate: true,
        source: _fdc('171247', 'SR Legacy'),
      ),
    ),
    LibraryMeasure(
      ingredient: 'cheese, cheddar',
      aliases: <String>['cheddar', 'cheddar cheese', 'shredded cheddar'],
      measure: PortionMeasure(
        portion: const Quantity.canonical(
          canonicalAmount: 236.5882365,
          kind: UnitKind.volume,
          preferredUnit: Units.cup,
        ),
        grams: 105,
        preparation: 'shredded',
        isApproximate: true,
        source: _fdc('328637', 'Foundation'),
      ),
    ),
  ];

  /// A record as FoodData Central serves it today, by its FDC id.
  ///
  /// The id rather than an NDB number because it is what the API resolves
  /// and what `UsdaPortionLookup` produces, so a row here and a live lookup
  /// can be compared without a translation table. [dataset] is the record's
  /// own — "SR Legacy" or "Foundation" — and not an SR edition it was never
  /// read from.
  static MeasureSource _fdc(String fdcId, String dataset) => MeasureSource(
    kind: MeasureSourceKind.curated,
    locator: 'usda-fdc:$fdcId',
    version: dataset,
    displayName: 'USDA $dataset',
  );

  static MeasureSource _sr28(String ndb) => MeasureSource(
    kind: MeasureSourceKind.curated,
    locator: 'usda-sr28:$ndb',
    version: 'SR28',
    displayName: 'USDA SR28',
  );

  static MeasureSource _sr27(String ndb) => MeasureSource(
    kind: MeasureSourceKind.curated,
    locator: 'usda-sr27:$ndb',
    version: 'SR27',
    displayName: 'USDA SR27',
  );

  /// Every measure known for [ingredient], in no particular order.
  ///
  /// Ranking is [MeasurementResolver]'s job, not this table's: a lookup that
  /// also decided which row won would be a second place for that rule to
  /// live, and the two would drift.
  static List<PortionMeasure> lookup(String ingredient) {
    final String key = _key(ingredient);
    if (key.isEmpty) return const <PortionMeasure>[];
    return <PortionMeasure>[
      for (final LibraryMeasure entry in entries)
        if (_matches(entry, key)) entry.measure,
    ];
  }

  static bool knows(String ingredient) => lookup(ingredient).isNotEmpty;

  static bool _matches(LibraryMeasure entry, String key) {
    if (_key(entry.ingredient) == key) return true;
    for (final String alias in entry.aliases) {
      if (_key(alias) == key) return true;
    }
    return false;
  }

  /// Folds a name for lookup **without touching preparation words**.
  ///
  /// `DensityTable._stripQualifiers` drops "chopped", "shredded" and "dried"
  /// on the way in. That is right for a table holding one number per food and
  /// fatal for one holding a number per *form*: the form has to survive long
  /// enough to be matched. So this is the shared [normaliseKey] and nothing
  /// more — case, punctuation and spacing, with every word left standing.
  static String _key(String raw) => normaliseKey(raw);
}
