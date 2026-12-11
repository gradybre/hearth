import 'package:flutter/material.dart';

import '../a11y/accessibility.dart';
import '../theme/hearth_colors.dart';
import '../theme/hearth_spacing.dart';
import '../theme/hearth_theme.dart';

/// A quiet label over the value it names: **Package** over *14.5 oz can*.
///
/// Unboxed on purpose. These are read-only facts, so they carry no chevron,
/// no hover treatment and no button semantics — a fact that looks tappable
/// and is not is a worse answer than a fact that looks like a fact.
///
/// Give [icon] only where the pair appears without the surrounding context
/// that would otherwise name it; most pairs need no icon at all.
class FactPair extends StatelessWidget {
  const FactPair({
    required this.label,
    required this.value,
    this.icon,
    this.alignEnd = false,
    super.key,
  });

  final String label;
  final String value;
  final IconData? icon;

  /// Right-aligns the pair, for a column of numbers read down a page.
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final CrossAxisAlignment cross = alignEnd
        ? CrossAxisAlignment.end
        : CrossAxisAlignment.start;
    final TextAlign align = alignEnd ? TextAlign.end : TextAlign.start;

    final Widget labelText = Text(
      label,
      textAlign: align,
      style: context.text.metadata.copyWith(color: colors.textSecondary),
    );

    return Semantics(
      label: '$label, $value',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: cross,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon == null)
            labelText
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  icon,
                  size: MediaQuery.textScalerOf(context).scale(14),
                  color: colors.textSecondary,
                ),
                const SizedBox(width: HearthSpacing.xxs),
                Flexible(child: labelText),
              ],
            ),
          Text(value, textAlign: align, style: context.text.label),
        ],
      ),
    );
  }
}

/// Several [FactPair]s across a line, stacking rather than shrinking when the
/// type grows.
///
/// The reflow is the §6.3 rule applied to a row of facts: at 1.4× and above,
/// "About 3½" beside "14.5 oz can" in half a phone's width wraps mid-value,
/// and a value broken across two lines reads as two values.
class FactPairRow extends StatelessWidget {
  const FactPairRow({required this.pairs, super.key});

  final List<FactPair> pairs;

  @override
  Widget build(BuildContext context) {
    if (A11y.scaleOf(context) >= A11y.reflowThreshold) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (int i = 0; i < pairs.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: HearthSpacing.sm),
            pairs[i],
          ],
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (int i = 0; i < pairs.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: HearthSpacing.lg),
          Expanded(child: pairs[i]),
        ],
      ],
    );
  }
}
