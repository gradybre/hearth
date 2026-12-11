import 'package:flutter/material.dart';

import '../../domain/planning/day_format.dart';
import '../../domain/planning/meal_plan.dart';
import '../a11y/accessibility.dart';
import '../theme/hearth_colors.dart';
import '../theme/hearth_spacing.dart';
import '../theme/hearth_theme.dart';

/// One fact in a [ContextStrip]: what it is, and what it currently says.
@immutable
class ContextFact {
  const ContextFact({
    required this.icon,
    required this.label,
    required this.value,
  });

  /// Supports the words; never replaces them. Hidden from screen readers by
  /// [ContextStrip], which speaks the label and value instead.
  final IconData icon;

  /// The quiet word naming the kind of fact — "Date", "Meal".
  final String label;

  /// The fact itself — "Today", "Lunch". The real destination, never a fixed
  /// string: a backdated lunch says so here, which is the whole point of
  /// showing it.
  final String value;
}

/// The quiet inset panel that says which meal you are working on.
///
/// Hearth's answer to a problem the review found in several places at once:
/// a screen that has left the day behind and no longer says where what you
/// are about to save is going. Creating a food from Tuesday's lunch walks
/// three screens away from Tuesday, and the only thing that kept the
/// destination honest was the log sheet still being mounted underneath.
///
/// **One group, because these facts belong together.** The handoff is
/// specific that date and meal are grouped and everything else is not: a
/// screen where every detail is its own card is a wall of cards, and a wall
/// of cards has no hierarchy. So this is the only boxed context on a screen,
/// and recipe time, yield, package and servings stay unboxed.
///
/// **No separators between the facts.** Not a centred dot, not a comma, not
/// "Today, lunch" joined into a string. Meaning is carried by position and by
/// the labels; a reader who meets "Chipotle, Today, lunch" has to work out
/// which of three unrelated things each fragment was.
class ContextStrip extends StatelessWidget {
  const ContextStrip({required this.facts, super.key});

  /// The strip every screen reached from a meal shows: which day, which meal.
  ///
  /// Three screens wrote these two facts out by hand, each with its own copy
  /// of "is this today?", and the restaurant flow was about to be the fourth.
  /// One spelling of Tuesday, in one place.
  factory ContextStrip.forMeal({
    required DateTime date,
    required MealSlot slot,
    DateTime? today,
    Key? key,
  }) => ContextStrip(
    key: key,
    facts: <ContextFact>[
      ContextFact(
        icon: Icons.calendar_today,
        label: 'Date',
        value: relativeDay(date, today: today) ?? longDate(date),
      ),
      ContextFact(icon: Icons.restaurant, label: 'Meal', value: slot.label),
    ],
  );

  final List<ContextFact> facts;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    // Past the reflow threshold the two columns stop being columns. Halving a
    // phone's width and then growing the type inside it is how "Breakfast"
    // ends up hyphenated down the right-hand side.
    final bool stacked = A11y.scaleOf(context) >= A11y.reflowThreshold;

    final List<Widget> cells = <Widget>[
      for (final ContextFact fact in facts) _Fact(fact: fact),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: HearthSpacing.md,
        vertical: HearthSpacing.md,
      ),
      decoration: BoxDecoration(
        color: colors.surfaceSunken,
        borderRadius: BorderRadius.circular(HearthRadius.md),
      ),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (int i = 0; i < cells.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(height: HearthSpacing.md),
                  cells[i],
                ],
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (int i = 0; i < cells.length; i++) ...<Widget>[
                  if (i > 0)
                    Container(
                      width: 1,
                      height: HearthSpacing.xxl,
                      margin: const EdgeInsets.symmetric(
                        horizontal: HearthSpacing.md,
                      ),
                      color: colors.outline,
                    ),
                  Expanded(child: cells[i]),
                ],
              ],
            ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.fact});

  final ContextFact fact;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    // Spoken as one thought. Two nodes would read "Date" and "Today" with a
    // swipe between them, which is slower and says less than the sentence.
    return Semantics(
      label: '${fact.label}, ${fact.value}',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            fact.icon,
            // Keeps pace with dynamic type rather than staying a 16pt stamp
            // beside 48pt words.
            size: MediaQuery.textScalerOf(context).scale(18),
            color: colors.textSecondary,
          ),
          const SizedBox(width: HearthSpacing.sm),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  fact.label,
                  style: context.text.metadata.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                Text(fact.value, style: context.text.label),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
