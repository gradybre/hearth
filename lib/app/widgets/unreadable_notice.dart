import 'package:flutter/material.dart';

import '../theme/hearth_colors.dart';
import '../theme/hearth_spacing.dart';
import '../theme/hearth_theme.dart';

/// What a screen is when the thing it exists to show could not be read
/// (review N07).
///
/// Three screens had grown their own version of this before the fourth
/// made it obvious, and the versions disagreed about the thing that
/// matters: whether anything was lost. One of them printed the raw
/// exception, which is a sentence for whoever wrote the code rather than
/// whoever is holding the phone.
///
/// The three parts are the ones a reader needs: what could not be read,
/// what that means for their data, and a way to try again. The reassurance
/// is not decoration — a failed read looks exactly like a library that has
/// been emptied, and only the app knows which it is.
///
/// Never colour alone (§6.3): the state is carried by the icon, its
/// semantic label and the words.
class UnreadableNotice extends StatelessWidget {
  const UnreadableNotice({
    required this.what,
    required this.onRetry,
    this.reassurance = 'Nothing has been lost — this is a read, not a write.',
    this.compact = false,
    super.key,
  });

  /// What could not be read, as a sentence: "Your saved weeks could not be
  /// read."
  final String what;

  /// Reads the thing again. Usually a provider invalidation.
  final VoidCallback onRetry;

  /// What this means for what they have already written. The default is
  /// true of any read; a screen whose failure has a particular
  /// consequence — a form that stays locked, say — says that instead.
  final String reassurance;

  /// Inline within a sheet or a list rather than filling a screen.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final Widget icon = Icon(
      Icons.error_outline,
      size: compact ? 20 : 32,
      color: colors.textSecondary,
      semanticLabel: 'Could not be read',
    );
    final Widget heading = Text(
      what,
      textAlign: compact ? TextAlign.start : TextAlign.center,
      style: compact ? context.text.body : context.text.sectionHeader,
    );

    // Scrolls in its own right. At three times the text on a 320x568
    // phone the three parts are taller than the screen, and every caller
    // puts this inside a Center — which is not a scroll view, so the
    // notice about a failure became a failure of its own. Found by the
    // test below rather than by a phone.
    final Widget body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: compact
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: <Widget>[
        if (compact)
          Row(
            children: <Widget>[
              icon,
              const SizedBox(width: HearthSpacing.sm),
              Expanded(child: heading),
            ],
          )
        else ...<Widget>[
          icon,
          const SizedBox(height: HearthSpacing.md),
          heading,
        ],
        SizedBox(height: compact ? HearthSpacing.xs : HearthSpacing.sm),
        Text(
          reassurance,
          textAlign: compact ? TextAlign.start : TextAlign.center,
          style: (compact ? context.text.metadata : context.text.body).copyWith(
            color: compact ? colors.textMuted : colors.textSecondary,
          ),
        ),
        SizedBox(height: compact ? HearthSpacing.md : HearthSpacing.xl),
        // Minimum target rather than the kitchen one: this is a recovery
        // action, not something reached with wet hands.
        SizedBox(
          height: HearthTouch.minTarget,
          child: FilledButton(
            onPressed: onRetry,
            child: const Text('Try again'),
          ),
        ),
      ],
    );

    return compact ? body : SingleChildScrollView(child: body);
  }
}
