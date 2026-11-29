import 'package:flutter/material.dart';

import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../domain/format/quantity_format.dart';
import '../../domain/recipes/recipe_scaler.dart';

/// The scale control on a recipe (spec §5.2).
///
/// Target servings is the primary control — "I want 6" is the thought a cook
/// actually has — with multipliers offered beside it for the times the thought
/// is "double this". Both drive the same factor underneath.
class ScaleControl extends StatelessWidget {
  const ScaleControl({
    required this.originalServings,
    required this.targetServings,
    required this.onChanged,
    this.compact = false,
    super.key,
  });

  final double originalServings;
  final double targetServings;
  final ValueChanged<double> onChanged;

  /// Inline beside the Ingredients heading, as the templates draw it,
  /// rather than a bordered card of its own further down the page.
  ///
  /// The card was the second-largest thing on a recipe and it sat between
  /// the nutrition and the ingredients it scales — the reader had to go
  /// past the control to reach the list it changes. Compact puts it on the
  /// heading of that list. The one-tap multipliers do not disappear with
  /// the card: they move to their own quiet line underneath, because
  /// doubling a twelve-serving recipe is one tap there and twelve on the
  /// stepper.
  final bool compact;

  /// Multipliers worth one tap. Halving and doubling are the two a cook
  /// reaches for; anything else is faster through the stepper.
  static const List<double> multipliers = <double>[0.5, 2, 3];

  double get factor =>
      originalServings <= 0 ? 1 : targetServings / originalServings;

  bool get isScaled => (factor - 1).abs() > 1e-9;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;

    if (compact) return _compact(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: isScaled ? colors.surfaceSunken : colors.surface,
        borderRadius: BorderRadius.circular(HearthRadius.lg),
        border: Border.all(
          color: isScaled ? colors.outlineStrong : colors.outline,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(HearthSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                // The value lives in the stepper, so the label is just the
                // label — "Makes 8" beside a stepper reading 8 says it twice.
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    label: 'Makes ${_servings(targetServings)} servings',
                    excludeSemantics: true,
                    child: Text('Makes', style: context.text.label),
                  ),
                ),
                _Step(
                  icon: Icons.remove_circle_outline,
                  label: 'One fewer serving',
                  // Never below one: a recipe that makes nothing is not a
                  // scale, it is a mistake.
                  onPressed: targetServings > 1
                      ? () => onChanged(
                          (targetServings - 1).clamp(1, double.infinity),
                        )
                      : null,
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 56),
                  child: Text(
                    _servings(targetServings),
                    textAlign: TextAlign.center,
                    style: context.text.ingredient.copyWith(fontSize: 20),
                  ),
                ),
                _Step(
                  icon: Icons.add_circle_outline,
                  label: 'One more serving',
                  onPressed: () => onChanged(targetServings + 1),
                ),
              ],
            ),
            const SizedBox(height: HearthSpacing.sm),
            Wrap(
              runSpacing: HearthSpacing.sm,
              children: <Widget>[
                for (final double multiplier in multipliers)
                  _Multiplier(
                    label: '${QuantityFormat.count(multiplier)}×',
                    selected: (factor - multiplier).abs() < 1e-9,
                    onTap: () => onChanged(originalServings * multiplier),
                  ),
                if (isScaled)
                  TextButton(
                    onPressed: () => onChanged(originalServings),
                    child: const Text('Reset'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// The heading-row arrangement: what it makes, and two steps.
  ///
  /// The stepper alone. The one-tap multipliers are [ScaleShortcuts] and
  /// sit on their own line, because a two-row control on a heading makes
  /// the heading beside it centre against the gap between them.
  Widget _compact(BuildContext context) => Wrap(
    // A Wrap, not a Row. At three times the text on a 320pt phone the
    // phrase and its two buttons come to more than the screen is wide,
    // and a Row in a Wrap cannot shrink — it overflowed by eight points.
    // The steps drop under the phrase instead.
    alignment: WrapAlignment.end,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: <Widget>[
      // Said once, as a phrase, because here there is no separate label
      // to read it against: "12 servings" beside two steps.
      Semantics(
        liveRegion: true,
        label: 'Makes ${_servings(targetServings)} servings',
        excludeSemantics: true,
        child: Text(
          '${_servings(targetServings)} servings',
          style: context.text.label,
        ),
      ),
      const SizedBox(width: HearthSpacing.xs),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _Step(
            icon: Icons.remove_circle_outline,
            label: 'One fewer serving',
            onPressed: targetServings > 1
                ? () =>
                      onChanged((targetServings - 1).clamp(1, double.infinity))
                : null,
          ),
          _Step(
            icon: Icons.add_circle_outline,
            label: 'One more serving',
            onPressed: () => onChanged(targetServings + 1),
          ),
        ],
      ),
    ],
  );

  static String _servings(double value) => QuantityFormat.count(value);
}

/// Halve it, double it, treble it — and put it back.
///
/// Lifted out of the card with [ScaleControl.compact] so it can sit on a
/// line of its own beneath the heading. It earns the line: doubling a
/// twelve-serving recipe is one tap here and twelve on the stepper.
class ScaleShortcuts extends StatelessWidget {
  const ScaleShortcuts({
    required this.originalServings,
    required this.targetServings,
    required this.onChanged,
    super.key,
  });

  final double originalServings;
  final double targetServings;
  final ValueChanged<double> onChanged;

  double get _factor =>
      originalServings <= 0 ? 1 : targetServings / originalServings;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.end,
    crossAxisAlignment: WrapCrossAlignment.center,
    runSpacing: HearthSpacing.xs,
    children: <Widget>[
      for (final double multiplier in ScaleControl.multipliers)
        _Multiplier(
          label: '${QuantityFormat.count(multiplier)}×',
          selected: (_factor - multiplier).abs() < 1e-9,
          onTap: () => onChanged(originalServings * multiplier),
        ),
      if ((_factor - 1).abs() > 1e-9)
        TextButton(
          onPressed: () => onChanged(originalServings),
          child: const Text('Reset'),
        ),
    ],
  );
}

class _Step extends StatelessWidget {
  const _Step({required this.icon, required this.label, this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    icon: Icon(icon),
    tooltip: label,
    onPressed: onPressed,
    color: context.colors.accent,
  );
}

class _Multiplier extends StatelessWidget {
  const _Multiplier({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(right: HearthSpacing.sm),
      child: Semantics(
        button: true,
        selected: selected,
        label: 'Scale by $label',
        onTap: onTap,
        excludeSemantics: true,
        child: Material(
          color: selected ? colors.accent : colors.surface,
          borderRadius: BorderRadius.circular(HearthRadius.md),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(HearthRadius.md),
            child: Container(
              constraints: const BoxConstraints(
                minWidth: HearthTouch.minTarget,
                minHeight: HearthTouch.minTarget,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(HearthRadius.md),
                border: Border.all(
                  color: selected ? colors.accent : colors.outline,
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: HearthSpacing.md),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  label,
                  style: context.text.label.copyWith(
                    color: selected ? colors.onAccent : colors.textPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What scaling deliberately did not do for you (spec §5.2).
///
/// Flagged, never auto-adjusted: salt, leavening, and cook times do not follow
/// a multiplier, and quietly tripling the baking powder would ruin the dish
/// more surely than saying nothing.
class ScalingNotes extends StatelessWidget {
  const ScalingNotes({required this.warnings, super.key});

  final List<ScalingWarning> warnings;

  @override
  Widget build(BuildContext context) {
    if (warnings.isEmpty) return const SizedBox.shrink();
    final HearthColors colors = context.colors;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(HearthRadius.md),
        border: Border.all(color: colors.outline),
      ),
      child: Padding(
        padding: const EdgeInsets.all(HearthSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.info_outline, size: 18, color: colors.textSecondary),
                const SizedBox(width: HearthSpacing.sm),
                Expanded(
                  child: Text(
                    'Check these yourself',
                    style: context.text.label,
                  ),
                ),
              ],
            ),
            const SizedBox(height: HearthSpacing.sm),
            for (final ScalingWarning warning in warnings)
              Padding(
                padding: const EdgeInsets.only(bottom: HearthSpacing.xs),
                child: Text(
                  _describe(warning),
                  style: context.text.metadata.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String _describe(ScalingWarning warning) => switch (warning.kind) {
    ScalingWarningKind.seasoning =>
      '${warning.subject} — season to taste rather than by the multiplier.',
    ScalingWarningKind.leavening =>
      '${warning.subject} — leavening does not scale in a straight line.',
    ScalingWarningKind.cookTime =>
      'Timings are unchanged — cook time follows pan size and volume, '
          'not the multiplier.',
  };
}
