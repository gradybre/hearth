import 'package:flutter/material.dart';

import '../theme/hearth_spacing.dart';
import '../theme/hearth_theme.dart';

/// Whose food this is, on its own line above the screen's title.
///
/// "Chipotle" over **Build your bowl**; "Everyday Pantry" over **Black
/// beans**. A brand or a restaurant is not part of the name of the thing —
/// writing "Chipotle Build your bowl" makes a title nobody would say aloud,
/// and appending ", Chipotle" makes the comma-joined metadata string this
/// design exists to remove.
///
/// The icon says which kind of identity it is — a storefront for a chain, a
/// package for a grocery brand — and is hidden from screen readers, because
/// the name beside it already says it.
class IdentityLine extends StatelessWidget {
  const IdentityLine({required this.icon, required this.name, super.key});

  final IconData icon;
  final String name;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      ExcludeSemantics(
        child: Icon(
          icon,
          size: MediaQuery.textScalerOf(context).scale(16),
          color: context.colors.accent,
        ),
      ),
      const SizedBox(width: HearthSpacing.xs),
      Flexible(
        child: Text(
          name,
          style: context.text.label.copyWith(color: context.colors.accent),
        ),
      ),
    ],
  );
}
