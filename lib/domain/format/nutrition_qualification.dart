/// Why a nutrition figure might not be exactly what it looks like, and the
/// one place that decides how to say so (review N03).
///
/// Before this, qualification was ten hand-written `≈` and `'about '`
/// literals across six files, and nothing owned it. The two were not even
/// kept together: `NutritionLine` took a caller-formatted `figure` string
/// *and* an `approximate` flag, and the flag reached only the semantics
/// label — so a sighted reader and a screen-reader user were told different
/// things by the same widget, and the package review screen stated the same
/// fact twice:
///
/// ```dart
/// figure: '${draft.packageServingsApproximate ? '≈' : ''}${whole.kcal.round()}',
/// approximate: draft.packageServingsApproximate,
/// ```
///
/// Two statements of one fact can disagree, and eventually do.
///
/// **The distinctions are not interchangeable.** A nutrient that is known
/// to be zero and a nutrient nobody has measured are different facts, and
/// printing `0` for both is the specific dishonesty this type exists to
/// prevent. So is a total that is a floor because two ingredients could not
/// be matched. They also coexist: a package quantity can be approximate
/// while the fiber in it is simply unknown.
library;

/// A reason a figure is not exact.
///
/// Several can apply at once — an AI-estimated ingredient measured in cups
/// in a recipe with an unmatched line is all three.
enum NutritionCaveat {
  /// Derived from a label's rounded serving count: "about 3½ servings per
  /// can" gives a whole-can number that inherits the rounding.
  approximatePackage,

  /// Crossed a volume/weight bridge that is itself approximate — a cup of
  /// something is grams only via a density.
  approximateConversion,

  /// The model's own number, for an ingredient the real lookup could not
  /// match (§5.4 — generated recipes are not trusted on AI macros).
  aiEstimate,

  /// Some of what this total is made of could not be counted, so the
  /// number is a floor rather than an answer.
  partial;

  /// The sentence a detail surface shows to explain itself.
  ///
  /// Written as what was done, not as a warning: somebody reading this has
  /// a number in front of them and wants to know where it came from.
  String get note => switch (this) {
    NutritionCaveat.approximatePackage =>
      'Uses the package’s rounded serving count.',
    NutritionCaveat.approximateConversion =>
      'Converted between volume and weight.',
    NutritionCaveat.aiEstimate => 'Includes an AI estimate.',
    NutritionCaveat.partial => 'Some ingredients are not counted yet.',
  };

  /// Whether this caveat makes the number inexact rather than incomplete.
  ///
  /// [partial] is the odd one out: its number is exact as far as it goes.
  /// Saying "about" of it would be wrong in the other direction — it is not
  /// fuzzy, it is short.
  bool get blursTheNumber => this != NutritionCaveat.partial;
}

/// A nutrition figure together with what is true about it.
///
/// A null [value] is missing, and `0` is a measured zero. Nothing else in
/// the app may use one to mean the other.
class QualifiedFigure {
  const QualifiedFigure(this.value, {this.caveats = const <NutritionCaveat>{}});

  /// Nobody has measured this. Distinct from [QualifiedFigure.zero].
  const QualifiedFigure.missing({
    Set<NutritionCaveat> caveats = const <NutritionCaveat>{},
  }) : value = null,
       caveats = caveats;

  /// Measured, and it is none.
  const QualifiedFigure.zero() : value = 0, caveats = const {};

  /// Exactly this, with nothing to add.
  const QualifiedFigure.exact(double this.value) : caveats = const {};

  final double? value;
  final Set<NutritionCaveat> caveats;

  bool get isMissing => value == null;

  /// Measured as none — not the same as unmeasured.
  bool get isKnownZero => value == 0 && caveats.isEmpty;

  /// Inexact: the number is in the right place but not the exact one.
  bool get isApproximate =>
      caveats.any((NutritionCaveat c) => c.blursTheNumber);

  /// Incomplete: the number is a floor.
  bool get isPartial => caveats.contains(NutritionCaveat.partial);

  /// The caveats worth printing under a figure, in a fixed order so two
  /// screens listing the same ones list them the same way.
  List<NutritionCaveat> get notes => <NutritionCaveat>[
    for (final NutritionCaveat c in NutritionCaveat.values)
      if (caveats.contains(c)) c,
  ];

  QualifiedFigure withCaveat(NutritionCaveat caveat) =>
      QualifiedFigure(value, caveats: <NutritionCaveat>{...caveats, caveat});

  /// Carries every caveat of both, for a figure made by combining two.
  ///
  /// A sum of an approximate part and an exact one is approximate; a sum
  /// that skipped something is partial. Caveats only ever accumulate,
  /// which is the arithmetic that keeps a total honest.
  static Set<NutritionCaveat> combined(Iterable<QualifiedFigure> parts) =>
      <NutritionCaveat>{
        for (final QualifiedFigure part in parts) ...part.caveats,
      };

  @override
  bool operator ==(Object other) =>
      other is QualifiedFigure &&
      other.value == value &&
      other.caveats.length == caveats.length &&
      other.caveats.containsAll(caveats);

  @override
  int get hashCode => Object.hash(value, caveats.length);

  @override
  String toString() => 'QualifiedFigure($value, $caveats)';
}

/// How a [QualifiedFigure] reads, on screen and aloud.
///
/// Both forms come from here, so they cannot drift apart. That they had
/// drifted — the `≈` visible and the "about" spoken set independently — is
/// half of what N03 is about.
abstract final class Qualify {
  /// A dash, not a zero. Printed where a figure is missing.
  static const String missingMark = '—';

  /// What a reader sees: the digits with any marker.
  ///
  /// [digits] is the number already rounded, because only the caller knows
  /// which rounding rule applies to it. It must not carry a qualifier of
  /// its own; [NutritionLine] asserts on one.
  static String visible(QualifiedFigure figure, {required String digits}) {
    if (figure.isMissing) return missingMark;
    final String approx = figure.isApproximate ? '≈' : '';
    final String floor = figure.isPartial ? '+' : '';
    return '$approx$digits$floor';
  }

  /// The figure as a phrase, for prose and for a screen reader alike.
  ///
  /// Words, because "≈" is not one. The order matters when both apply:
  /// "about 420 calories or more" says the number is fuzzy *and* short, in
  /// the order somebody would say it.
  ///
  /// The prose surfaces were the worse half of N03. Three of them appended
  /// their own word for partial — `' known'`, `' (known)'`, and nothing —
  /// beside their own `'about '`, so two facts had five spellings between
  /// four files. "420 kcal each known" was one of them, which is not a
  /// sentence anybody says.
  static String phrase(
    QualifiedFigure figure, {
    required String digits,
    required String unit,
  }) {
    if (figure.isMissing) return '$unit not known';
    final String about = figure.isApproximate ? 'about ' : '';
    final String orMore = figure.isPartial ? ' or more' : '';
    return '$about$digits $unit$orMore';
  }

  /// What a screen reader says: [phrase], deliberately the same function.
  ///
  /// Not a second implementation that happens to agree. The visible `≈`
  /// and the spoken "about" were set independently before this, and they
  /// disagreed — one widget telling a sighted reader and a screen-reader
  /// user two different things about the same number.
  static String spoken(
    QualifiedFigure figure, {
    required String digits,
    required String unit,
  }) => phrase(figure, digits: digits, unit: unit);
}
