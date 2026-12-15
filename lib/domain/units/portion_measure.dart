/// A documented relationship between a portion somebody cooks with and what
/// that portion weighs (spec §5.2, §5.5).
///
/// This is the piece the app did not have. A food knew its nutrition per
/// 100 g and the recipe said "2 cups", and nothing in between could say what
/// two cups of it weighed — so the line was reported as *unconvertible* and
/// silently left out of the total. A [PortionMeasure] is that missing
/// sentence: "one cup of raw iceberg lettuce, chopped and loosely packed,
/// weighs 57 grams", said by somebody identifiable.
///
/// Three things about it are load-bearing.
///
/// **It carries its preparation.** A cup of shredded lettuce is 72 g and a cup
/// of chopped is 57 g; the same leaf, a quarter apart. A measure that does not
/// say which one it describes cannot be matched to a recipe line safely, so
/// [preparation] is part of the identity rather than a label on it.
///
/// **It carries where it came from.** [source] names the record and its
/// version, because "57 g" with no provenance cannot be reviewed, cannot be
/// re-checked when the dataset moves, and cannot be told apart from a guess.
/// The UI's estimate badges read from it.
///
/// **It never supplies nutrients.** A measure answers *how much*, never *of
/// what*. Borrowing a generic reference to weigh a branded raisin is fine;
/// borrowing the generic's calories is not, and keeping those two questions
/// in separate types is what makes the first safe.
library;

import 'package:meta/meta.dart';

import 'quantity.dart';
import 'unit.dart';

/// Which state of an ingredient a measure was taken in.
///
/// Two measures with different bases describe different substances and are
/// never interchangeable: a cup of shelled sunflower kernels and a cup of
/// seeds still in their shells differ by more than half, and drained chickpeas
/// are not the tin they came in. The packet's phrase for the rule is
/// "shelled versus edible yield from in-shell, drained versus as sold, and
/// packed versus loose" — all three are this field.
enum EdibleBasis {
  /// Nothing recorded. Matches only another [unspecified] measure, so an old
  /// row never silently claims to be drained or packed.
  unspecified,

  /// The whole thing as bought, shells, stones, liquid and all.
  asSold,

  /// Only the part that gets eaten.
  edible,

  /// Solids, with packing liquid poured off.
  drained,

  /// Pressed down into the cup.
  packed,

  /// Spooned in without pressing.
  loose,

  /// Kernels, out of the shell.
  shelled,

  /// Still in the shell.
  inShell,
}

/// Who says so.
enum MeasureSourceKind {
  /// A portion row on a USDA FoodData Central record.
  usda,

  /// A serving stated by Open Food Facts.
  openFoodFacts,

  /// Read off the physical package in front of the cook.
  label,

  /// Hearth's own offline reference library (phase 3).
  curated,

  /// The household weighed it and chose to remember it.
  householdMeasured,

  /// The cook weighed it for this recipe only.
  recipeMeasured,

  /// A model's proposal. Always an estimate, never promoted (phase 5).
  aiEstimate,
}

/// Where a measure came from, precisely enough to go back and check.
@immutable
class MeasureSource {
  const MeasureSource({
    required this.kind,
    this.locator,
    this.version,
    this.displayName,
  });

  final MeasureSourceKind kind;

  /// The identifier *in that source*: an FDC id, an NDB number, a barcode, a
  /// curated row key. Deliberately not Hearth's own UUID — the packet's rule
  /// is that an external record is never identified by its display name, and
  /// a local id cannot be looked up anywhere outside this database.
  final String? locator;

  /// Which version of the source said it: a dataset release, a retrieval
  /// date. A measure that cannot say *when* cannot be rechecked when the
  /// upstream record changes under it.
  final String? version;

  /// Human wording for a receipt line: "USDA SR28", "Measured at home".
  final String? displayName;

  /// Whether a figure from this source should always read as an estimate,
  /// whatever else is true of it.
  ///
  /// A model's number is one even after a human taps Accept: confirming that
  /// a guess is reasonable does not turn it into a measurement, and the
  /// packet is explicit that it stays an AI estimate until independently
  /// measured.
  bool get isAlwaysEstimate => kind == MeasureSourceKind.aiEstimate;

  @override
  bool operator ==(Object other) =>
      other is MeasureSource &&
      other.kind == kind &&
      other.locator == locator &&
      other.version == version &&
      other.displayName == displayName;

  @override
  int get hashCode => Object.hash(kind, locator, version, displayName);
}

/// One documented portion-to-weight relationship.
@immutable
class PortionMeasure {
  const PortionMeasure({
    required this.portion,
    required this.grams,
    required this.source,
    this.preparation,
    this.description,
    this.basis = EdibleBasis.unspecified,
    this.isApproximate = false,
  });

  /// The portion as the source states it: 1 cup, 2 tbsp, 1 slice.
  final Quantity portion;

  /// What [portion] weighs. "A half-cup row weighing 70 g means 70 g for that
  /// half cup" — the number is never pre-divided to a per-unit rate on the
  /// way in, because dividing early is how a rounding error gets multiplied
  /// back up again.
  final double grams;

  final MeasureSource source;

  /// The source's own wording for this portion, for display only.
  ///
  /// USDA states the lettuce row as `cup, chopped (1/2" pieces, loosely
  /// packed)`. Folded to "chopped" it matches a recipe line that says
  /// chopped; shown as "chopped" it tells a cook almost nothing next to
  /// "shredded", which is the one moment they have to tell the two apart.
  /// So the form that *matches* and the words that are *read* are separate
  /// fields rather than one doing both jobs badly.
  ///
  /// Deliberately not persisted with a reviewed choice. What has to survive
  /// is the decision — form, basis, weight, locator, version — and the
  /// stored version already says which edition of the table answered. This
  /// is that edition's phrasing, so a saved measure read back simply falls
  /// to [preparation], and no migration is owed for a caption.
  final String? description;

  /// What to show a person: the source's words where there are any.
  String? get label => description ?? preparation;

  /// The form this was measured in: "chopped", "shredded", "seedless, not
  /// packed". Null means the source said nothing, which matches only a line
  /// that also says nothing.
  final String? preparation;

  final EdibleBasis basis;

  /// Whether the source itself hedged, or this measure was borrowed from a
  /// compatible generic record rather than the chosen food's own.
  final bool isApproximate;

  /// True when this measure can only ever be shown as an estimate.
  bool get isEstimate => isApproximate || source.isAlwaysEstimate;

  /// Whether this measure is usable at all.
  ///
  /// A zero or negative weight, a zero portion, or a non-finite number is a
  /// broken row rather than a small one. The packet asks for these to be
  /// rejected at the door, because the damage they do downstream is a
  /// division by zero or a confident zero-calorie answer — and a confident
  /// zero is the single failure this whole project exists to stop.
  bool get isUsable =>
      grams.isFinite &&
      grams > 0 &&
      portion.canonicalAmount.isFinite &&
      portion.canonicalAmount > 0;

  /// What [amount] of this food, in this form, weighs — or null when this
  /// measure cannot answer.
  ///
  /// Scales the documented portion **once**. Going via a per-unit rate would
  /// be two roundings where one will do, and the packet asks for full
  /// precision carried until formatting, so nothing here rounds at all.
  ///
  /// Returns null when [amount] measures a different [UnitKind] than the
  /// portion does. That refusal is deliberate: a measure stated in cups says
  /// nothing about three ounces, and answering anyway is how a fluid ounce
  /// becomes an ounce of weight.
  double? gramsFor(Quantity amount) {
    if (!isUsable) return null;
    if (amount.kind != portion.kind) return null;
    if (!amount.canonicalAmount.isFinite) return null;
    return grams * (amount.canonicalAmount / portion.canonicalAmount);
  }

  /// Whether this measure and [other] describe the same form of the same
  /// state, and so may be compared or ranked against each other.
  ///
  /// Preparation is compared as written after case folding, not by any
  /// cleverness: "chopped" and "chopped or torn" are different claims, and
  /// deciding they are the same is exactly the silent substitution the packet
  /// forbids.
  bool describesSameFormAs(PortionMeasure other) =>
      basis == other.basis &&
      _foldPreparation(preparation) == _foldPreparation(other.preparation);

  /// Whether this measure states a portion in exactly [unit].
  ///
  /// The arithmetic rule is "prefer the exact matching portion before a
  /// proportional one of the same preparation": a tablespoon row for a
  /// tablespoon line beats a cup row divided by sixteen, because the cup
  /// figure was rounded to the cup.
  bool statesUnit(Unit unit) => portion.preferredUnit == unit;

  static String? _foldPreparation(String? value) {
    final String? trimmed = value?.trim().toLowerCase();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  @override
  String toString() =>
      'PortionMeasure(${portion.preferredUnit?.label ?? portion.kind.name} '
      '-> ${grams}g${preparation == null ? '' : ', $preparation'})';
}
