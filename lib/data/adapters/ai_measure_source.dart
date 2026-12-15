import 'package:meta/meta.dart';

import '../../domain/measurement/ai_measure_proposal.dart';

/// Why an ask did not produce a proposal.
///
/// Separate values because they need separate sentences on screen and they
/// differ in whether asking again could possibly help.
enum AiMeasureFailure {
  /// No network. The manual routes are all still there.
  offline,

  /// The service took too long. Worth another press.
  timedOut,

  /// This month's AI budget is spent. Pressing again cannot help, and saying
  /// "try again" would be a lie (spec §3, §8.1).
  budgetSpent,

  /// A reply arrived and did not survive checking. Logged, not shown in
  /// detail: the user cannot act on a schema complaint.
  unreadable,

  /// The person moved on, or asked again, before this landed. Not an error,
  /// and never shown.
  cancelled,
}

/// The result of one explicit, paid ask.
@immutable
sealed class AiMeasureOutcome {
  const AiMeasureOutcome();
}

@immutable
final class AiMeasureAnswered extends AiMeasureOutcome {
  const AiMeasureAnswered(this.proposal);

  final AiMeasureProposal proposal;
}

@immutable
final class AiMeasureRefused extends AiMeasureOutcome {
  const AiMeasureRefused(this.failure, this.message);

  final AiMeasureFailure failure;

  /// What to put in front of the person. Never a status code.
  final String message;

  bool get isRetryable =>
      failure == AiMeasureFailure.timedOut ||
      failure == AiMeasureFailure.offline ||
      failure == AiMeasureFailure.unreadable;
}

/// Something the person can trip to stop caring about an ask in flight.
///
/// The packet asks for cancellation *and* for late results to be handled, and
/// they are the same problem seen from two ends: a reply that arrives after
/// the person has moved on must not be applied to whatever they moved on to.
/// Checking this after the await covers both, and costs one boolean.
class AiMeasureCancellation {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;
}

/// A model's opinion about one ingredient line (packet §5, spec §5.3).
///
/// An interface because CLAUDE.md rule 7 says so, and because the tests for
/// every path here run against a fake rather than a charge. Nothing in Hearth
/// calls this except a button a person pressed.
abstract interface class AiMeasureSource {
  /// Ask. Never throws: a measurement that could not be settled is a small
  /// problem, and losing the review screen is a large one, so every failure
  /// comes back as an [AiMeasureRefused] the caller can show beside the
  /// manual options.
  Future<AiMeasureOutcome> propose(
    AiMeasureRequest request, {
    AiMeasureCancellation? cancellation,
  });
}
