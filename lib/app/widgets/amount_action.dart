import 'package:flutter/material.dart';

import '../a11y/accessibility.dart';
import '../theme/hearth_spacing.dart';
import '../theme/hearth_theme.dart';

/// The primary action, with what it will record at the far end of it.
///
/// **Log lunch** at the start, *545 cal* at the end. Not "Log lunch · 545
/// cal", and not "Log lunch (545 cal)": a button label joined to a number by
/// punctuation reads as one odd phrase, and the number is not part of the
/// name of the action. Position separates them, which is the same rule the
/// rest of this vocabulary follows.
///
/// Speech input matches a control on its accessible name, and WCAG 2.5.3 asks
/// that the name contain the words printed on it — so the semantic label
/// leads with [label] and the amount follows as its own clause. Saying "Log
/// lunch" presses this.
///
/// At large text the two stop sharing a line rather than shrinking, and the
/// button grows: a frequent logging action gets the kitchen target where
/// there is room for it.
class AmountAction extends StatelessWidget {
  const AmountAction({
    required this.label,
    required this.onPressed,
    this.amount,
    this.busy = false,
    this.busyLabel,
    super.key,
  });

  /// What the button does, in words — "Log lunch", "Save food & review
  /// portion", "Review bowl".
  final String label;

  /// What it will record, if that is known — "545 cal". Omitted where no
  /// amount applies, and the button is then an ordinary full-width action.
  final String? amount;

  /// Null disables the button. A save in progress uses [busy] instead, so the
  /// label can say so rather than the control simply going dead.
  final VoidCallback? onPressed;

  final bool busy;
  final String? busyLabel;

  @override
  Widget build(BuildContext context) {
    final String visible = busy ? (busyLabel ?? 'Saving…') : label;
    final String? trailing = busy ? null : amount;
    final bool stacked = A11y.scaleOf(context) >= A11y.reflowThreshold;

    final Widget content = trailing == null
        ? Text(visible, style: context.text.label, textAlign: TextAlign.center)
        : stacked
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(visible, style: context.text.label),
              Text(
                trailing,
                style: context.text.metadata.copyWith(
                  color: context.colors.onAccent,
                ),
              ),
            ],
          )
        : Row(
            children: <Widget>[
              Expanded(child: Text(visible, style: context.text.label)),
              const SizedBox(width: HearthSpacing.sm),
              Text(
                trailing,
                style: context.text.label.copyWith(
                  color: context.colors.onAccent,
                ),
              ),
            ],
          );

    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: busy ? null : onPressed,
        style: FilledButton.styleFrom(
          // The same hands and the same action as the day screen's, so the
          // same target (spec §5.6, §6.3).
          minimumSize: const Size.fromHeight(HearthTouch.kitchenTarget),
        ),
        child: Semantics(
          label: trailing == null ? visible : '$visible. $trailing.',
          excludeSemantics: true,
          child: content,
        ),
      ),
    );
  }
}
