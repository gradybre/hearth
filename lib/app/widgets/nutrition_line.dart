import 'package:flutter/material.dart';

import '../a11y/accessibility.dart';
import '../theme/hearth_colors.dart';
import '../theme/hearth_spacing.dart';
import '../theme/hearth_theme.dart';
import 'figure_text.dart';

/// A calorie figure and the portion it describes, which cannot be separated.
///
/// **One widget, so they cannot drift apart.** The review's central display
/// rule is that every calorie number needs a nearby basis: "110 cal **per ½
/// cup (117 g)**", "about 385 cal **per can**", "250 cal **per 8-piece
/// order**". An unqualified calorie count is the defect — a food whose only
/// known fact is per 100 g must say so rather than wear the number as if it
/// described the can.
///
/// Making the pair a single widget is the cheapest enforcement available:
/// there is no way to render the figure through this without handing it a
/// basis, and no later layout change can lift one away from the other.
///
/// [approximate] marks a figure derived from a rounded label count — "about
/// 3½ servings per can" gives an approximate whole-can number, and the
/// qualification travels with it into new log snapshots.
class NutritionLine extends StatelessWidget {
  const NutritionLine({
    required this.figure,
    required this.basis,
    this.unit = 'calories',
    this.approximate = false,
    this.emphasis = NutritionEmphasis.headline,
    super.key,
  });

  /// The number as it reads — "110", "≈385". Formatted by the caller, which
  /// is the only place that knows the rounding rule that applies.
  final String figure;

  /// What the figure is *of*: "per ½ cup (117 g)", "per can", "per serving".
  /// Always begins with its preposition, so the two read as one sentence.
  final String basis;

  /// Said after the figure. "calories" in prose; the editor says "Calories".
  final String unit;

  final bool approximate;
  final NutritionEmphasis emphasis;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final TextStyle figureStyle = switch (emphasis) {
      NutritionEmphasis.headline => context.text.heroReadout,
      NutritionEmphasis.row => context.text.listTitle,
      NutritionEmphasis.quiet => context.text.label,
    };

    final String spokenApprox = approximate ? 'about ' : '';
    final Widget figureAndUnit = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: <Widget>[
        Flexible(child: FigureText(figure, style: figureStyle)),
        const SizedBox(width: HearthSpacing.xs),
        Text(
          unit,
          style: context.text.body.copyWith(color: colors.textSecondary),
        ),
      ],
    );

    final Widget basisText = Text(
      basis,
      style: context.text.metadata.copyWith(color: colors.textSecondary),
    );

    // Beside it where there is room; below it where the figure is a headline
    // or the type has grown. Never anywhere else on the screen.
    final bool below =
        emphasis == NutritionEmphasis.headline ||
        A11y.scaleOf(context) >= A11y.reflowThreshold;

    return Semantics(
      label: '$spokenApprox$figure $unit $basis.',
      excludeSemantics: true,
      child: below
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[basisText, figureAndUnit],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                figureAndUnit,
                const SizedBox(width: HearthSpacing.sm),
                Flexible(child: basisText),
              ],
            ),
    );
  }
}

/// How loudly a [NutritionLine] is drawn.
enum NutritionEmphasis {
  /// The one figure a detail screen is about.
  headline,

  /// A figure in a list of foods or ingredients.
  row,

  /// A supporting figure inside a panel of other facts.
  quiet,
}
