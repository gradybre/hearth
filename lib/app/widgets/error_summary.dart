import 'package:flutter/material.dart';

import '../theme/hearth_colors.dart';
import '../theme/hearth_spacing.dart';
import '../theme/hearth_theme.dart';

/// One reason a save stopped, and the way to the field it stopped on.
@immutable
class FormProblem {
  const FormProblem({
    required this.message,
    required this.fieldLabel,
    required this.goTo,
  });

  /// The correction, in words and specific: "The serving amount must be
  /// greater than zero." Not "Invalid input" — a message that names no
  /// action leaves the person where the silent failure did.
  final String message;

  /// What the offending field is called on screen, so the link can say "Go to
  /// serving amount" rather than "Go to the error".
  final String fieldLabel;

  /// Opens whatever section holds the field, scrolls it into view and focuses
  /// it. The form supplies this because only the form knows all three.
  final VoidCallback goTo;
}

/// What a refused save says, at the top of the form.
///
/// The defect this answers (F01) is a Save button that validated, found a
/// problem, set a flag and returned — leaving the person pressing a control
/// that appeared to do nothing while the explanation sat below the fold.
///
/// W3C asks for both halves: an overall notification that the submission
/// failed, *and* the error described in text beside the field it belongs to.
/// This is the first half; [FormProblem.message] is repeated inline by the
/// field itself. A red border is neither half.
///
/// **The announcement and the link are deliberately separate nodes.** The
/// summary text is wrapped in a live region carrying the whole sentence as
/// its label — `liveRegion: true` on a node with no label of its own
/// announces nothing, which is the trap — and its visible text is excluded so
/// it is not also read a second time on the way past. The link sits outside
/// that wrapper, because `ExcludeSemantics` takes a button's tap action with
/// it and a control that announces as a button without one is what
/// `test/app/a11y/activatable_test.dart` fails the build over.
///
/// One link, to the first problem, even when there are several. The form
/// focuses the first blocking field; working down from there is the person's
/// own order, and five links at the top of a form is a second form.
class FormErrorSummary extends StatelessWidget {
  const FormErrorSummary({required this.problems, super.key});

  final List<FormProblem> problems;

  @override
  Widget build(BuildContext context) {
    if (problems.isEmpty) return const SizedBox.shrink();
    final HearthColors colors = context.colors;

    final String heading = problems.length == 1
        ? 'Check 1 item to save'
        : 'Check ${problems.length} items to save';
    final FormProblem first = problems.first;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(HearthSpacing.md),
      decoration: BoxDecoration(
        color: colors.surface,
        // A bar down the leading edge rather than a filled red panel: the
        // problem is usually one field, and a form that shouts is read less
        // carefully than one that points.
        border: Border(
          left: BorderSide(color: colors.error, width: HearthSpacing.xxs),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Semantics(
            liveRegion: true,
            label:
                '$heading. '
                '${problems.map((FormProblem p) => p.message).join(' ')}',
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    heading,
                    style: context.text.label.copyWith(color: colors.error),
                  ),
                  const SizedBox(height: HearthSpacing.xs),
                  for (final FormProblem problem in problems)
                    Padding(
                      padding: const EdgeInsets.only(bottom: HearthSpacing.xxs),
                      child: Text(
                        problem.message,
                        style: context.text.body.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          TextButton(
            onPressed: first.goTo,
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, HearthTouch.minTarget),
              alignment: Alignment.centerLeft,
            ),
            child: Text(
              'Go to ${first.fieldLabel.toLowerCase()}',
              style: context.text.label.copyWith(color: colors.accent),
            ),
          ),
        ],
      ),
    );
  }
}
