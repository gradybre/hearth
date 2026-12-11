import 'package:flutter/foundation.dart';

import '../plan/logging_intent.dart';

/// What the restaurant route was opened with (S17, S36).
///
/// The route took a bare [LoggingIntent] while the only way in was the log
/// sheet. The saved-orders screen needs to say more than which meal: it
/// opens the builder on a particular restaurant, sometimes with a particular
/// saved order already restored. One shape that carries all three, and the
/// bare intent still works because that is what most callers have.
@immutable
class EatOutArgs {
  const EatOutArgs({this.intent, this.restaurant, this.customizeOrderId});

  /// Reads whichever shape a route was given.
  factory EatOutArgs.from(Object? extra) => switch (extra) {
    final EatOutArgs args => args,
    final LoggingIntent intent => EatOutArgs(intent: intent),
    _ => const EatOutArgs(),
  };

  final LoggingIntent? intent;

  /// Opens straight on this restaurant, skipping the chooser.
  final String? restaurant;

  /// A saved order to restore into the builder. Needs [restaurant], since an
  /// order is only ever customized against the menu it came from.
  final String? customizeOrderId;
}
