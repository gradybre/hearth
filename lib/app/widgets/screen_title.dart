import 'package:flutter/material.dart';

import '../a11y/accessibility.dart';
import '../theme/hearth_theme.dart';

/// A screen's own name, at the top of its content (spec §6.1, §6.3).
///
/// The one place in Hearth where type does not scale without limit, and the
/// reasoning is worth keeping next to the code because the rule it bends is a
/// non-negotiable.
///
/// [HearthTypography.screenTitle] is a 45pt serif — measured off the November
/// templates, deliberately the largest thing in the app. At three times the
/// text that is 135 points a line, and on a 320pt phone a four-word question
/// runs to four of them: a viewport containing a title and nothing else. No
/// list, no search field, no button. The screen still *works* — everything is
/// one scroll away — but somebody reading at 3x is the last person who should
/// have to scroll past a wall of their own screen's name to find out what the
/// screen is for.
///
/// So the display face alone stops growing at [maxScale], and everything else
/// on the screen — the instruction under the title, the rows, the fields, the
/// actions — keeps scaling at whatever the OS asks for. That is the half of
/// §6.3 that matters: the person who set 3x set it to read the content.
///
/// A screen reader is unaffected: the words are the same words, and capping a
/// visual size says nothing to VoiceOver.
class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.text, {super.key, this.semanticsLabel});

  final String text;

  /// Spoken instead of [text] where the written form is not the spoken one.
  final String? semanticsLabel;

  /// 1.6 rather than the reflow threshold's 1.4, so the title still steps up
  /// visibly from a body line at the same setting, and rather than 2, which
  /// on a 320pt phone is still three lines of nothing but the name.
  static const double maxScale = 1.6;

  @override
  Widget build(BuildContext context) {
    final double asked = A11y.scaleOf(context);
    return Text(
      text,
      style: context.text.screenTitle,
      semanticsLabel: semanticsLabel,
      // On the Text rather than on a MediaQuery around it: wrapping would
      // cap whatever else happened to be inside, which is the opposite of
      // what this is for.
      textScaler: TextScaler.linear(asked > maxScale ? maxScale : asked),
    );
  }
}
