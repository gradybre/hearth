import 'package:flutter/widgets.dart';

import '../../domain/planning/meal_plan.dart';
import '../../domain/planning/week.dart';

/// Why the restaurant builder was opened, and what to do when it finishes
/// (spec §5.6, U04).
///
/// Building a meal from a menu starts on the day screen — you are standing in
/// a queue, on a particular day, about to eat a particular meal — and ends
/// three screens later in the recipe editor. Without carrying that, the
/// editor knows only that a recipe was written: it saves it and stops, and
/// the meal you were in the middle of logging is not logged. Worse, anything
/// that recovered the day and slot at the far end would recover *today's*, so
/// a dinner built for last Tuesday would silently become tonight's.
///
/// Passed through the routes rather than held in a provider on purpose. A
/// provider would outlive a cancelled build and be waiting, still set, the
/// next time the editor was opened from somewhere else entirely.
@immutable
class LoggingIntent {
  const LoggingIntent({
    required this.date,
    required this.slot,
    required this.eaten,
  });

  /// A day ahead on the calendar starts as a plan, even across a daylight
  /// saving boundary. Today and backdated meals retain quick logging.
  factory LoggingIntent.forMeal({
    required DateTime date,
    required MealSlot slot,
    DateTime? today,
  }) => LoggingIntent(
    date: date,
    slot: slot,
    eaten: calendarDaysBetween(today ?? DateTime.now(), date) <= 0,
  );

  /// The day the meal belongs to. Never re-derived at the far end.
  final DateTime date;

  final MealSlot slot;

  /// Whether it was eaten, or is only planned.
  ///
  /// Preserved across the entire build; a future restaurant meal is a plan.
  final bool eaten;

  /// What the button at the end of the build should say.
  ///
  /// Named for the meal rather than "Save": three screens after tapping "Ate
  /// out" it is worth saying what is about to happen, and that the day is not
  /// today's is the part most worth being explicit about.
  String get action => eaten ? 'Save and log $_slot' : 'Save and add to $_slot';

  String get _slot => switch (slot) {
    MealSlot.preworkout => 'preworkout',
    MealSlot.breakfast => 'breakfast',
    MealSlot.lunch => 'lunch',
    MealSlot.dinner => 'dinner',
    MealSlot.snack => 'snacks',
  };

  @override
  bool operator ==(Object other) =>
      other is LoggingIntent &&
      other.date == date &&
      other.slot == slot &&
      other.eaten == eaten;

  @override
  int get hashCode => Object.hash(date, slot, eaten);

  @override
  String toString() => 'LoggingIntent($date, $slot, eaten: $eaten)';
}

/// The meal a screen's work belongs to, for the screens below the one that
/// knew it (spec §5.2, S01–S05).
///
/// Food creation is three or four screens deep: the log sheet offers a
/// barcode, the scanner finds nothing, the miss offers to add by hand, and
/// the editor saves. Threading an intent through each of those as a
/// constructor parameter means four call sites that can each forget it, and
/// forgetting it is silent — the food saves and the meal does not.
///
/// So each route that carries an intent in its extra puts it here, and
/// `IngredientFoodCaptureScope.routeExtra` reads it back when building the
/// next extra. Exactly the mechanism the ingredient capture beside it uses,
/// for exactly the same reason.
class LoggingIntentScope extends InheritedWidget {
  const LoggingIntentScope({
    required this.intent,
    required super.child,
    super.key,
  });

  final LoggingIntent intent;

  static LoggingIntent? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LoggingIntentScope>()?.intent;

  @override
  bool updateShouldNotify(LoggingIntentScope oldWidget) =>
      intent != oldWidget.intent;
}
