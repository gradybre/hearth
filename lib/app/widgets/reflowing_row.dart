import 'package:flutter/material.dart';

import '../a11y/accessibility.dart';
import '../theme/hearth_spacing.dart';

/// Two things side by side that become one above the other at large text.
///
/// A label and its answer are two columns, and at triple text size on a
/// narrow phone they are wider than the display — which is not a cosmetic
/// overflow but an answer the reader never sees. Past the house reflow
/// threshold the two stack, which costs height and keeps every word.
///
/// Shared rather than repeated because the second place that needed it was
/// found by the accessibility sweep rather than by reading the code, and a
/// third one will be too.
class ReflowingRow extends StatelessWidget {
  const ReflowingRow({
    required this.leading,
    required this.trailing,
    super.key,
  });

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
