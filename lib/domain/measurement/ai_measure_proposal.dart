import 'package:meta/meta.dart';

import '../parsing/usda_portion_parser.dart';
import '../units/portion_measure.dart';
import '../units/quantity.dart';
import '../units/unit.dart';

/// What a model is allowed to be asked, and therefore what it may answer.
///
/// The candidate list is the whole of the trust boundary. A model does not get
/// to introduce a food, a form or a reference — it gets to pick among records
/// Hearth already holds and can go back to, or to say plainly that it is
/// guessing. Everything in [candidates] came from a source with a locator.
@immutable
class AiMeasureRequest {
  const AiMeasureRequest({
    required this.ingredientText,
    required this.quantity,
    required this.foodName,
    required this.candidates,
    this.foodBrand,
  });

  /// The line as the cook wrote it: "2 cups lettuce, chopped or torn".
  final String ingredientText;

  /// What the recipe asks for.
  final Quantity quantity;

  final String foodName;
  final String? foodBrand;

  /// The verified measures in scope — the only ones a reply may name.
  final List<PortionMeasure> candidates;

  /// The units a reply may state a portion in: the ones Hearth can convert.
  Set<Unit> get permittedUnits => <Unit>{
    quantity.preferredUnit ?? Units.gram,
    for (final PortionMeasure c in candidates)
      if (c.portion.preferredUnit case final Unit u) u,
  };
}

/// A reply, once it has been checked. Three shapes, because they carry three
/// different amounts of authority and must not be collapsed into one.
@immutable
sealed class AiMeasureProposal {
  const AiMeasureProposal();
}

/// The model picked one of the records we sent.
///
/// The grams come from *that record*, never from the model's arithmetic. This
/// is the only reply that is not an estimate, and it is not an estimate
/// precisely because the model contributed a choice rather than a number.
@immutable
final class AiChoseCandidate extends AiMeasureProposal {
  const AiChoseCandidate({
    required this.measure,
    this.assumptions = const <String>[],
  });

  final PortionMeasure measure;
  final List<String> assumptions;
}

/// The model proposed a weight of its own.
///
/// Always labelled, always editable, never promoted to the curated library
/// and never turned into a remembered household rule (packet §5). A later
/// real measurement replaces it.
@immutable
final class AiEstimated extends AiMeasureProposal {
  const AiEstimated({required this.grams, this.assumptions = const <String>[]});

  final double grams;
  final List<String> assumptions;

  PortionMeasure asMeasure(Quantity portion) => PortionMeasure(
    portion: portion,
    grams: grams,
    isApproximate: true,
    source: const MeasureSource(
      kind: MeasureSourceKind.aiEstimate,
      displayName: 'AI estimate',
    ),
  );
}

/// The model said it does not know. A permitted, useful answer.
@immutable
final class AiInsufficient extends AiMeasureProposal {
  const AiInsufficient({this.note});

  final String? note;
}

/// Why a reply was thrown away. Shown to nobody, logged for the developer.
enum AiMeasureRejection {
  notAnObject,
  unknownCandidate,
  unusableGrams,
  implausibleDensity,
  noAnswer,
}

/// Checking a reply against what was actually asked.
///
/// The rule the packet is most insistent about: **a model-supplied citation
/// cannot establish verification.** A reply that says "per USDA SR28" while
/// naming no candidate we sent is, at the very best, a guess with a footnote.
/// It is accepted as an estimate or not at all — never as a sourced measure.
/// So this class never reads a `source`, `citation` or `reference` field. It
/// cannot be fooled by one because it does not look.
abstract final class AiMeasureValidator {
  /// Returns the proposal, or the reason it was refused.
  static (AiMeasureProposal?, AiMeasureRejection?) validate(
    Object? raw, {
    required AiMeasureRequest against,
  }) {
    if (raw is! Map) return (null, AiMeasureRejection.notAnObject);

    final List<String> assumptions = _assumptions(raw['assumptions']);

    if (raw['insufficient'] == true) {
      return (AiInsufficient(note: _line(raw['note'])), null);
    }

    // A named candidate is checked by locator *and* form: a locator alone
    // would let "chopped" be answered with the shredded row of the same food,
    // which is the exact confusion this whole feature exists to settle.
    final String? locator = _line(raw['candidate_locator']);
    if (locator != null) {
      final String? form = _line(raw['candidate_preparation']);
      for (final PortionMeasure c in against.candidates) {
        if (c.source.locator != locator) continue;
        if (form != null && (c.preparation ?? '') != form) continue;
        // Grams from the record, not from the reply. Any number the model put
        // beside its choice is ignored rather than cross-checked, because a
        // disagreement would only ever be resolved in the record's favour.
        return (AiChoseCandidate(measure: c, assumptions: assumptions), null);
      }
      return (null, AiMeasureRejection.unknownCandidate);
    }

    final Object? gramsRaw = raw['estimate_grams'];
    final double? grams = gramsRaw is num
        ? gramsRaw.toDouble()
        : double.tryParse('${gramsRaw ?? ''}');
    if (grams == null) return (null, AiMeasureRejection.noAnswer);
    if (!grams.isFinite || grams <= 0) {
      return (null, AiMeasureRejection.unusableGrams);
    }

    // The same window the USDA parser uses, named once. Its job here is the
    // same: catch an answer that is wrong by a factor, not second-guess an
    // unusual ingredient.
    if (!_plausible(grams, against.quantity)) {
      return (null, AiMeasureRejection.implausibleDensity);
    }

    return (AiEstimated(grams: grams, assumptions: assumptions), null);
  }

  static bool _plausible(double grams, Quantity quantity) {
    final double? ml = quantity.kind == UnitKind.volume
        ? quantity.canonicalAmount
        : null;
    if (ml == null || ml <= 0) return true;
    final double density = grams / ml;
    return density >= UsdaPortionParser.minGramsPerMl &&
        density <= UsdaPortionParser.maxGramsPerMl;
  }

  /// At most three short lines. Bounded because this is rendered, and an
  /// unbounded field from a model is an unbounded field on somebody's screen.
  static List<String> _assumptions(Object? raw) {
    if (raw is! List) return const <String>[];
    return <String>[
      for (final Object? entry in raw.take(3))
        if (_line(entry) case final String s) s,
    ];
  }

  static String? _line(Object? value) {
    final String s = '${value ?? ''}'.trim();
    if (s.isEmpty) return null;
    return s.length <= 120 ? s : '${s.substring(0, 119)}…';
  }
}
