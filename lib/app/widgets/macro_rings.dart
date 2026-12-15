import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/format/figure_format.dart';
import '../../domain/models/macros.dart';
import '../../domain/planning/day_progress.dart';
import '../a11y/accessibility.dart';
import '../theme/hearth_colors.dart';
import '../theme/hearth_spacing.dart';
import '../theme/hearth_theme.dart';
import '../theme/hearth_typography.dart';

/// A day's four macros, each as a ring against its target (spec §5.6).
///
/// One widget for the day view and the week view, so the same four numbers
/// cannot come to read two different ways on two screens.
///
/// A ring rather than a bar because the question is *how full is this*, and a
/// proportion is what a ring draws. That decides what goes in the middle of
/// it: the amount eaten, which is the thing the arc is a picture of. A bar can
/// lead with what is left because it is only a length; a ring cannot, without
/// the number and the drawing disagreeing.
///
/// What is left has not been dropped — it moved below the ring, where §6.3
/// requires words anyway:
///
///  * **Under target** says nothing. A part-filled ring already says it, and
///    "142 left" under all four rings every day is noise rather than news.
///  * **On or over** says so with an icon and a word, because that is the
///    state worth interrupting for, and colour must never be carrying it.
class MacroRings extends StatelessWidget {
  const MacroRings({required this.progress, this.onSelect, super.key});

  final DayProgress progress;
  final ValueChanged<MacroKind>? onSelect;

  static const Map<MacroKind, String> _labels = <MacroKind, String>{
    MacroKind.calories: 'kCal',
    MacroKind.protein: 'Protein',
    MacroKind.carbs: 'Carbs',
    MacroKind.fat: 'Fat',
  };

  /// What the macro is called on screen, shared with the compact readout so
  /// the two cannot drift apart.
  static String labelFor(MacroKind kind) => _labels[kind]!;

  /// What a target is counted in, when it is not the macro's own word.
  static String unitFor(MacroKind kind) =>
      kind == MacroKind.calories ? 'kcal' : 'g';

  @override
  Widget build(BuildContext context) {
    final int columns = A11y.macroColumns(context);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        const double spacing = HearthSpacing.md;
        final double itemWidth =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: <Widget>[
            for (final MacroProgress macro in progress.all)
              SizedBox(
                width: itemWidth,
                child: _MacroRing(
                  macro: macro,
                  maxWidth: itemWidth,
                  onTap: onSelect == null ? null : () => onSelect!(macro.kind),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _MacroRing extends StatelessWidget {
  const _MacroRing({required this.macro, required this.maxWidth, this.onTap});

  final MacroProgress macro;
  final double maxWidth;
  final VoidCallback? onTap;

  /// The ring's diameter at default text size.
  ///
  /// Sized around the numbers rather than chosen for looks: a 36pt readout
  /// with a line under it needs about 70pt of clear space inside the arc, and
  /// anything smaller clips one of them.
  static const double _baseDiameter = 104;

  /// The clear space the numbers are given inside the arc, as a fraction of
  /// the diameter, and what is left for them after it.
  static const double _paddingFraction = 0.11;
  static const double _insideFraction = 1 - 2 * _paddingFraction;

  /// Room added to a measured line so that rounding cannot wrap it.
  static const double _slack = 2;

  /// How wide [string] is in [style] on one line at this text size.
  static double _widthOf(BuildContext context, String string, TextStyle style) {
    final TextPainter painter = TextPainter(
      text: TextSpan(text: string, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final double width = painter.width;
    painter.dispose();
    return width;
  }

  /// How tall [string] is in [style] at this reader's text size, wrapped to
  /// [maxWidth]. Wrapping is the point: "1,840" at 36pt in a narrow circle
  /// becomes two lines, and two lines is what overflows.
  static double _heightOf(
    BuildContext context,
    String string,
    TextStyle style,
    double maxWidth,
  ) {
    final TextPainter painter = TextPainter(
      text: TextSpan(text: string, style: style),
      textDirection: Directionality.of(context),
      textAlign: TextAlign.center,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: maxWidth);
    final double height = painter.height;
    painter.dispose();
    return height;
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final HearthTextStyles text = context.text;

    final String eaten = macro.hasKnownIntake
        ? macro.consumed.round().toString()
        : '—';
    if (!macro.canCompare) {
      return _action(
        context,
        label: !macro.hasKnownIntake
            ? '${MacroRings.labelFor(macro.kind)}: saved nutrition unavailable.'
            : macro.availability == SavedNutritionAvailability.partial
            ? '${MacroRings.labelFor(macro.kind)}: $eaten ${MacroRings.unitFor(macro.kind)} known subtotal. Incomplete saved nutrition.'
            : '${MacroRings.labelFor(macro.kind)}: $eaten ${MacroRings.unitFor(macro.kind)} consumed.',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(MacroRings.labelFor(macro.kind), style: _labelStyle(context)),
            const SizedBox(height: HearthSpacing.sm),
            // The unit on the figure's own line, on its baseline: a "g" on a
            // line of its own under "62" read as two unrelated things. One
            // piece of text rather than a row of two, so at a large size it
            // wraps instead of overflowing.
            if (macro.hasKnownIntake)
              Text.rich(
                TextSpan(
                  text: eaten,
                  style: text.macroReadout,
                  children: <InlineSpan>[
                    TextSpan(
                      text: ' ${MacroRings.unitFor(macro.kind)}',
                      style: text.metadata.copyWith(color: colors.textMuted),
                    ),
                  ],
                ),
                textAlign: TextAlign.center,
              )
            else
              Text(
                eaten,
                style: text.macroReadout,
                textAlign: TextAlign.center,
              ),
            if (!macro.hasKnownIntake ||
                macro.availability == SavedNutritionAvailability.partial)
              Text(
                macro.hasKnownIntake ? 'known' : 'Unavailable',
                style: text.metadata.copyWith(color: colors.textMuted),
              ),
          ],
        ),
      );
    }
    // No unit inside the ring — the label above it already says which macro
    // this is, and the two words together would not fit without shrinking the
    // numbers, which is the one thing the dashboard never does. The spoken
    // label below keeps the unit.
    final String target = 'of ${groupedFigure(macro.target.round())}';
    final String spokenTarget = '$target ${MacroRings.unitFor(macro.kind)}';

    // Grows with the type rather than staying put and clipping it. The columns
    // have already given way by the time the scale is large (see
    // A11y.macroColumns), so there is room for the ring to take.
    //
    // And with the figure: a four-digit day ("1445") is wider than the space
    // inside a 104pt ring, and a ring that stayed at 104 while its column had
    // room to spare broke the number in two. So it grows to hold the widest
    // line unwrapped, as far as the column lets it — with a point of slack,
    // because text sized to exactly its own width wraps on the rounding.
    final TextStyle targetStyle = text.metadata.copyWith(
      color: colors.textMuted,
    );
    final double widestLine =
        math.max(
          _widthOf(context, eaten, text.macroReadout),
          _widthOf(context, target, targetStyle),
        ) +
        _slack;
    final double diameter = math.min(
      math.max(
        _baseDiameter * A11y.scaleOf(context),
        widestLine / _insideFraction,
      ),
      maxWidth,
    );

    // Whether the readout still fits inside the arc, measured rather than
    // assumed.
    //
    // The ring stops growing when the column runs out of width; the numbers
    // do not stop. Past that point the figure wraps inside the circle and
    // the pair is taller than the space it is drawn in — clipped content,
    // which §6.3 does not allow a text size to produce. So ask the painter,
    // at this scale and this width, and when the answer is no, let the ring
    // give way: the arc is drawn on its own and the numbers go underneath
    // it, in the shape the no-target branch above already uses. The figures
    // are never shrunk to fit a circle.
    //
    // Both lines must fit unwrapped as well as stacked: measured wrapped, a
    // figure broken over two lines inside the circle passed for fitting.
    final double inside = diameter * _insideFraction;
    final bool readoutFitsInside =
        widestLine <= inside &&
        _heightOf(context, eaten, text.macroReadout, inside) +
                _heightOf(context, target, targetStyle, inside) <=
            inside;
    final List<Widget> readout = <Widget>[
      Text(eaten, style: text.macroReadout, textAlign: TextAlign.center),
      Text(target, style: targetStyle, textAlign: TextAlign.center),
    ];

    // Driven by tone rather than by position, so that passing a protein
    // target reads as an achievement rather than a warning. Neutral says
    // nothing at all: a part-filled ring already says "still going", and
    // repeating it under all four rings every day is noise.
    final TargetIndicator? indicator = switch (macro.tone) {
      MacroTone.neutral => null,
      MacroTone.good => TargetIndicator.forState(TargetState.met),
      MacroTone.over => TargetIndicator.forState(
        TargetState.over,
        amount: macro.remaining!.abs().round().toString(),
      ),
    };
    final Color toneColor = switch (macro.tone) {
      MacroTone.neutral => colors.accent,
      MacroTone.good => colors.goodAccent,
      // The arc up to the target stays green — you did land on it — and only
      // the lap past it is red. The overshoot is then visible as a shape and
      // not only as a hue.
      MacroTone.over => colors.goodAccent,
    };

    return _action(
      context,
      label:
          '${MacroRings._labels[macro.kind]}: $eaten $spokenTarget'
          '${indicator == null ? '' : '. ${indicator.semanticLabel}'}',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(MacroRings._labels[macro.kind]!, style: _labelStyle(context)),
          const SizedBox(height: HearthSpacing.sm),
          SizedBox(
            width: diameter,
            height: diameter,
            child: CustomPaint(
              painter: _RingPainter(
                fill: macro.barFill,
                // Only ever set past a ceiling — see MacroTone.
                overflow: macro.tone == MacroTone.over
                    ? (macro.fraction - 1).clamp(0.0, 1.0).toDouble()
                    : 0,
                track: colors.progressTrack,
                // Colour reinforces the state; the icon and words below carry
                // it (§6.3), which here is not a formality — this pair is a
                // green and a red, and they are near-identical to a
                // deuteranope.
                fillColor: toneColor,
                overflowColor: colors.overAccent,
              ),
              child: readoutFitsInside
                  ? Center(
                      child: Padding(
                        // Keeps the numbers off the arc rather than shrinking
                        // them to fit inside it.
                        padding: EdgeInsets.all(diameter * _paddingFraction),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: readout,
                        ),
                      ),
                    )
                  : null,
            ),
          ),
          if (!readoutFitsInside) ...<Widget>[
            const SizedBox(height: HearthSpacing.sm),
            ...readout,
          ],
          if (indicator != null) ...<Widget>[
            const SizedBox(height: HearthSpacing.sm),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(indicator.icon, size: 14, color: colors.textMuted),
                const SizedBox(width: HearthSpacing.xxs),
                Flexible(
                  child: Text(
                    indicator.shortLabel,
                    style: text.metadata.copyWith(color: colors.textMuted),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  TextStyle _labelStyle(BuildContext context) => context.text.metadata.copyWith(
    color: context.colors.textSecondary,
    decoration: onTap == null ? null : TextDecoration.underline,
  );

  Widget _action(
    BuildContext context, {
    required String label,
    required Widget child,
  }) => Semantics(
    key: onTap == null
        ? null
        : ValueKey<String>('macro-total-${macro.kind.name}'),
    label: label,
    hint: onTap == null ? null : 'Show logged meals contributing to this total',
    button: onTap == null ? null : true,
    onTap: onTap,
    excludeSemantics: true,
    child: onTap == null
        ? child
        : InkWell(
            onTap: onTap,
            excludeFromSemantics: true,
            borderRadius: BorderRadius.circular(HearthRadius.sm),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: child,
            ),
          ),
  );
}

/// The ring itself: a full track, and an arc over it from the top.
///
/// Deliberately not animated. The numbers move when a meal is logged, not
/// continuously, and an arc that sweeps into place is a moment spent watching
/// rather than reading — which is the wrong trade on the screen the app is
/// judged on (§6.3 also asks for motion to be earned).
class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.fill,
    required this.overflow,
    required this.track,
    required this.fillColor,
    required this.overflowColor,
  });

  /// 0..1, already clamped by [MacroProgress.barFill].
  final double fill;

  /// How far past the target this went, as a second lap of the ring. Zero
  /// unless the macro is over a ceiling.
  final double overflow;

  final Color track;
  final Color fillColor;
  final Color overflowColor;

  /// Thick enough to read at arm's length on a worktop, thin enough to leave
  /// the numbers room.
  static const double _stroke = 8;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect bounds = Rect.fromLTWH(
      _stroke / 2,
      _stroke / 2,
      size.width - _stroke,
      size.height - _stroke,
    );

    canvas.drawArc(
      bounds,
      0,
      math.pi * 2,
      false,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke,
    );

    if (fill <= 0) return;
    canvas.drawArc(
      bounds,
      // From the top, clockwise — the direction a dial is read.
      -math.pi / 2,
      math.pi * 2 * fill,
      false,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke
        ..strokeCap = StrokeCap.round,
    );

    if (overflow <= 0) return;
    // A second lap over the first, from the top again. Overshoot becomes a
    // shape — a short arc riding on a full ring — rather than a hue swap that
    // a colour-blind reader would never see.
    canvas.drawArc(
      bounds,
      -math.pi / 2,
      math.pi * 2 * overflow,
      false,
      Paint()
        ..color = overflowColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.fill != fill ||
      old.overflow != overflow ||
      old.fillColor != fillColor ||
      old.overflowColor != overflowColor ||
      old.track != track;
}
