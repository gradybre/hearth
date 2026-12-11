import 'package:flutter/material.dart';

import '../../domain/format/nutrition_qualification.dart';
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
/// **The widget owns the qualifier, not the caller** (review N03). It used
/// to take a caller-formatted `figure` *and* a separate `approximate` flag,
/// and the flag reached only the semantics label — so the package review
/// screen wrote the `≈` into the string by hand and passed the flag as
/// well, stating one fact twice in two places that could disagree. Now the
/// caller hands over digits and a [QualifiedFigure], and [Qualify] decides
/// how both a reader and a screen reader hear it.
class NutritionLine extends StatelessWidget {
  const NutritionLine({
    required this.figure,
    required this.basis,
    this.unit = 'calories',
    this.qualification = const QualifiedFigure.exact(0),
    this.emphasis = NutritionEmphasis.headline,
    super.key,
  });

  /// The number already rounded, and nothing else — "110", "385". The
  /// caller owns the rounding rule, because only it knows which applies;
  /// it does not own the qualifier.
  final String figure;

  /// What the figure is *of*: "per ½ cup (117 g)", "per can", "per serving".
  /// Always begins with its preposition, so the two read as one sentence.
  final String basis;

  /// Said after the figure. "calories" in prose; the editor says "Calories".
  final String unit;

  /// What is true about [figure] beyond its digits: approximate, partial,
  /// an AI estimate, missing. Default exact.
  ///
  /// Its own `value` is not read here — the caller has already rounded it
  /// into [figure] — only its caveats.
  final QualifiedFigure qualification;

  final NutritionEmphasis emphasis;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final TextStyle figureStyle = switch (emphasis) {
      NutritionEmphasis.headline => context.text.heroReadout,
      NutritionEmphasis.row => context.text.listTitle,
      NutritionEmphasis.quiet => context.text.label,
    };

    // In build rather than the constructor, which stays const: the check
    // is on a String and so cannot be evaluated at compile time. It is a
    // debug-mode guard against the habit this widget was built to end —
    // a marker written into the digits by hand, which is how the visible
    // and spoken forms came to disagree (review N03).
    assert(
      !figure.contains('≈') &&
          !figure.contains('+') &&
          !figure.startsWith('about'),
      'Hand the digits over plain and let `qualification` say the rest. '
      'Got "$figure".',
    );

    final String shown = Qualify.visible(qualification, digits: figure);
    final Widget figureAndUnit = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: <Widget>[
        Flexible(child: FigureText(shown, style: figureStyle)),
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
      label:
          '${Qualify.spoken(qualification, digits: figure, unit: unit)} '
          '$basis.',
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
