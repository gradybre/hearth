import 'package:flutter/material.dart';

import '../../app/a11y/accessibility.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/reading_column.dart';
import '../../app/widgets/screen_title.dart';
import '../../domain/format/quantity_format.dart';
import '../../domain/measurement/measurement_resolution.dart';
import '../../domain/measurement/measurement_review.dart';
import '../../domain/units/portion_measure.dart';
import '../../domain/units/quantity.dart';
import '../../domain/units/unit.dart';

/// One pass over everything a recipe does not know the weight of (spec §5.2).
///
/// The screen this replaces was no screen at all: three lines reading *"no
/// serving in tbsp. Tap to fix."* and a tap that led into a food picker, four
/// separate times, for a food that was already correct every time. Nothing
/// said how many there were, nothing said what fixing one would change, and
/// the recipe's total quietly left all four out.
///
/// So: the count up front, outstanding decisions at the top, settled lines
/// still visible underneath — a cook checking a number wants to see the ones
/// that are right as much as the ones that are not — and the authored amount
/// beside every action, because "2 cups" is what they wrote and what they
/// will cook with whatever this decides.
class MeasurementReviewScreen extends StatelessWidget {
  const MeasurementReviewScreen({
    required this.review,
    required this.onChoose,
    this.recipeTitle,
    this.onSkip,
    super.key,
  });

  final MeasurementReview review;

  /// Opens the choice for one line.
  final void Function(MeasurementReviewRow row) onChoose;

  final String? recipeTitle;

  /// Leaving without deciding is a legitimate answer, so it is on the screen
  /// rather than hidden behind the back gesture. The recipe is kept and the
  /// total stays visibly incomplete, which is the honest outcome — not a
  /// zero standing in for an unknown.
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final List<MeasurementReviewRow> outstanding = review.needsInput;
    final List<MeasurementReviewRow> ready = review.ready;

    return Scaffold(
      appBar: AppBar(title: const Text('Recipe review')),
      body: SafeArea(
        child: ReadingColumn(
          child: ListView(
            padding: const EdgeInsets.symmetric(
              horizontal: HearthSpacing.lg,
              vertical: HearthSpacing.lg,
            ),
            children: <Widget>[
              const ScreenTitle('Review measurements'),
              const SizedBox(height: HearthSpacing.xs),
              Text(
                _countLine(outstanding.length),
                style: context.text.metadata.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              if (outstanding.isNotEmpty) ...<Widget>[
                const SizedBox(height: HearthSpacing.xl),
                const _SectionHeader(
                  label: 'Needs your input',
                  icon: Icons.help_outline,
                ),
                for (final MeasurementReviewRow row in outstanding)
                  _OutstandingRow(row: row, onChoose: () => onChoose(row)),
              ],
              if (ready.isNotEmpty) ...<Widget>[
                const SizedBox(height: HearthSpacing.xl),
                const _SectionHeader(
                  label: 'Ready to use',
                  icon: Icons.check_circle_outline,
                ),
                for (final MeasurementReviewRow row in ready)
                  _ReadyRow(row: row),
              ],
              if (onSkip != null) ...<Widget>[
                const SizedBox(height: HearthSpacing.xl),
                Center(
                  child: TextButton(
                    key: const Key('measurement-review-skip'),
                    onPressed: onSkip,
                    child: const Text('Skip and keep nutrition incomplete'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _countLine(int outstanding) {
    final String what = recipeTitle == null
        ? 'this recipe'
        : 'this ${recipeTitle!.toLowerCase()}';
    if (outstanding == 0) return 'Every amount here is understood';
    return outstanding == 1
        ? '1 choice left for $what'
        : '$outstanding choices left for $what';
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: HearthSpacing.sm),
    child: Row(
      // Against the first line rather than the middle of the block: once the
      // heading wraps at large text, a centred icon floats beside the second
      // line and stops reading as its marker.
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // Beside the words, never instead of them: the section is not
        // distinguished by colour alone (spec §6.3).
        Padding(
          padding: const EdgeInsets.only(top: HearthSpacing.xs),
          child: Icon(icon, size: 18, color: context.colors.textSecondary),
        ),
        const SizedBox(width: HearthSpacing.sm),
        // Flexible, so the heading wraps at large text rather than running
        // off the side of a narrow phone. At double scale on a 320pt screen
        // this line was 297 pixels wider than the display.
        Flexible(child: Text(label, style: context.text.sectionHeader)),
      ],
    ),
  );
}

/// A line still waiting on a decision.
class _OutstandingRow extends StatelessWidget {
  const _OutstandingRow({required this.row, required this.onChoose});

  final MeasurementReviewRow row;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final String amount = _authored(row);
    final String? note = row.ingredient.prepNote;

    return Semantics(
      button: true,
      // The whole row read as one sentence, so this is navigable without
      // seeing the layout that makes it obvious.
      label: '$amount. ${row.actionLabel}.',
      child: InkWell(
        key: Key('measurement-row-${row.ingredient.id}'),
        onTap: onChoose,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: HearthSpacing.md),
          child: _Stackable(
            leading: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(amount, style: context.text.ingredient),
                if (note != null && note.isNotEmpty) ...<Widget>[
                  const SizedBox(height: HearthSpacing.xxs),
                  Text(
                    note,
                    style: context.text.metadata.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
            trailing: ExcludeSemantics(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Flexible(
                    child: Text(
                      row.actionLabel,
                      style: context.text.label.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: HearthSpacing.xs),
                  Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: colors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A line that already has its answer, kept visible rather than hidden.
class _ReadyRow extends StatelessWidget {
  const _ReadyRow({required this.row});

  final MeasurementReviewRow row;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final String amount = _authored(row);
    final String outcome = _outcomeOf(row);
    final String? source = _sourceOf(row.resolution);

    return Semantics(
      label: '$amount. $outcome.${source == null ? '' : ' $source.'}',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: HearthSpacing.md),
          child: _Stackable(
            leading: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(amount, style: context.text.ingredient),
                if (source != null) ...<Widget>[
                  const SizedBox(height: HearthSpacing.xxs),
                  Text(
                    source,
                    style: context.text.metadata.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
            trailing: Text(outcome, style: context.text.label),
          ),
        ),
      ),
    );
  }
}

/// A row that becomes a column when the text gets big.
///
/// Side by side, a line's name and its answer are two columns, and at double
/// text size on a narrow phone they are 297 pixels wider than the screen —
/// which is not a cosmetic overflow but an answer the cook cannot read. Past
/// the house reflow threshold the two stack instead, which costs a little
/// height and keeps every word.
class _Stackable extends StatelessWidget {
  const _Stackable({required this.leading, required this.trailing});

  final Widget leading;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    if (A11y.scaleOf(context) >= A11y.reflowThreshold) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          leading,
          const SizedBox(height: HearthSpacing.sm),
          Align(alignment: Alignment.centerLeft, child: trailing),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(child: leading),
        const SizedBox(width: HearthSpacing.md),
        Flexible(child: trailing),
      ],
    );
  }
}

String _authored(MeasurementReviewRow row) {
  final String amount = row.ingredient.quantity == null
      ? ''
      : QuantityFormat.formatAsAuthored(row.ingredient.quantity!);
  return '$amount ${row.ingredient.name}'.trim();
}

/// What the line resolved to, in the fewest words that stay true.
///
/// "1 serving" rather than a weight where no weight was involved: a quarter
/// cup of cheddar against a food whose serving *is* a quarter cup never
/// needed grams, and inventing some would be a number nobody stated.
///
/// A weight line is the exception. Three ounces of chicken resolves to
/// 0.85048569375 of a 100 g serving, and printing that is true and useless;
/// the cook wrote ounces and the scale says grams, so it reads as 85 g.
String _outcomeOf(MeasurementReviewRow row) {
  final MeasurementResolution resolution = row.resolution;
  if (resolution.servingCount != null) {
    final Quantity? amount = row.ingredient.quantity;
    if (amount != null && amount.kind == UnitKind.mass) {
      return '${_trim(_round(amount.canonicalAmount))} g';
    }
    final double count = resolution.servingCount!;
    if (count == 1) return '1 serving';
    return '${_trim(_round(count))} servings';
  }
  final double? grams = resolution.grams;
  if (grams == null) return '';
  final String figure = '${_trim(_round(grams))} g';
  // Hedged wherever it is shown, not just where it was decided.
  return resolution.isEstimate ? 'About $figure' : figure;
}

/// Who says so, in the words a cook would use.
String? _sourceOf(MeasurementResolution resolution) {
  final PortionMeasure? measure = resolution.measure;
  if (measure == null) {
    return switch (resolution.reason) {
      MeasurementReason.directServing ||
      MeasurementReason.sameKindServing => 'From your food',
      _ => null,
    };
  }
  final String? form = measure.preparation;
  final String? who = measure.source.displayName;
  if (form != null && who != null) return '$form · $who';
  return form ?? who;
}

double _round(double grams) => (grams * 10).roundToDouble() / 10;

String _trim(double value) =>
    value == value.roundToDouble() ? value.toStringAsFixed(0) : '$value';
