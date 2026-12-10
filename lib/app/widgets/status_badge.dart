import 'package:flutter/material.dart';

import '../theme/hearth_colors.dart';
import '../theme/hearth_spacing.dart';
import '../theme/hearth_theme.dart';

/// How much attention a [StatusBadge] is asking for.
enum StatusTone {
  /// A fact about the product or the record: "Low sodium", "Conversion
  /// reviewed", "Remembered wording".
  neutral,

  /// Something is missing or unverified and the person may want to act:
  /// "Partial nutrition", "Needs review".
  attention,
}

/// A small, quiet marker of state — never a control, never colour alone.
///
/// Two rules this exists to hold.
///
/// **It carries an icon and words, always.** §6.3's "never colour alone" is
/// not satisfied by a tinted pill: under deuteranopia Hearth's good and over
/// accents collapse to about 1.2:1 apart, so the shape and the sentence are
/// the signal and the hue is only what makes it quick. [StatusTone] changes
/// the icon as well as the tint, and the label is required.
///
/// **It does not look tappable.** A badge describes state; it does not imply
/// that pressing it will filter the screen. So no chevron, no ink response,
/// and no `button: true` in the semantics — a badge announced as a button is
/// a promise the screen does not keep.
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    required this.label,
    this.icon,
    this.tone = StatusTone.neutral,
    super.key,
  });

  final String label;

  /// Defaults to the tone's own icon. Pass one where the specific meaning has
  /// a better symbol than "something to look at".
  final IconData? icon;

  final StatusTone tone;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final IconData glyph =
        icon ??
        switch (tone) {
          StatusTone.neutral => Icons.check_circle_outline,
          StatusTone.attention => Icons.error_outline,
        };
    final Color ink = switch (tone) {
      StatusTone.neutral => colors.textSecondary,
      StatusTone.attention => colors.textPrimary,
    };

    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: HearthSpacing.sm,
          vertical: HearthSpacing.xxs,
        ),
        decoration: BoxDecoration(
          color: colors.surfaceSunken,
          borderRadius: BorderRadius.circular(HearthRadius.sm),
          border: tone == StatusTone.attention
              ? Border.all(color: colors.outlineStrong)
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              glyph,
              size: MediaQuery.textScalerOf(context).scale(13),
              color: ink,
            ),
            const SizedBox(width: HearthSpacing.xxs),
            Flexible(
              child: Text(
                label,
                style: context.text.metadata.copyWith(color: ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
