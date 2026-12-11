import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../domain/models/food.dart';
import 'macro_targets_sheet.dart';

/// A short way in, for a library with nothing in it yet (review N19).
///
/// **A card, not a questionnaire.** §12 keeps targets and the food profile
/// optional and the review is explicit that neither becomes a gate: the app
/// logs a meal with none of this done. So the steps are four suggestions
/// with a dismissal, not a sequence with a finish line, and two of them say
/// "optional" on the face of them.
///
/// It also says the thing nothing else on this screen says: the library is
/// shared and the diary is not. That distinction decides what a partner
/// sees, and finding it out by accident is how somebody logs a week of
/// meals believing the other person can read them.
///
/// No starter content. The review asked for none, and a library seeded with
/// foods nobody eats is worse than an empty one: every search has to get
/// past it for ever.
class GettingStartedCard extends ConsumerWidget {
  const GettingStartedCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool show = ref.watch(gettingStartedProvider).value ?? false;
    if (!show) return const SizedBox.shrink();

    // Nothing to get started on once there is a library: the card is for a
    // first use, and a household that has been logging for a month has
    // answered the question it asks. It stays dismissible rather than
    // vanishing on a count alone, because one food saved is not the same as
    // having found your way around.
    final List<Food> foods =
        ref.watch(foodLibraryProvider).value ?? const <Food>[];
    if (foods.length > 3) return const SizedBox.shrink();

    final HearthColors colors = context.colors;
    return Container(
      margin: const EdgeInsets.only(bottom: HearthSpacing.lg),
      padding: const EdgeInsets.all(HearthSpacing.lg),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(HearthRadius.lg),
        border: Border.all(color: colors.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // At ordinary text the heading and the dismiss share a row. Once
          // the words are big they cannot: at 3x on a 320-point phone the
          // button took enough of the row that the heading had less width
          // than its own longest word, and it broke inside it —
          // "Gettin / g / starte / d". Nothing failed; it just could not
          // be read. Same threshold as the portion stepper and the batch
          // weight field.
          if (_tight(context))
            Semantics(
              header: true,
              child: Text('Getting started', style: context.text.sectionHeader),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Getting started',
                      style: context.text.sectionHeader,
                    ),
                  ),
                ),
                _dismiss(ref),
              ],
            ),
          if (_tight(context))
            Align(alignment: Alignment.centerRight, child: _dismiss(ref)),
          Text(
            // The sharing model, said once, where it matters.
            'Your library of foods and recipes is shared with your '
            'household. What you log is yours alone.',
            style: context.text.body.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: HearthSpacing.md),
          const _Step(
            label: 'Log something you ate',
            detail: 'Any meal above. Nothing else has to be set up first.',
            onTap: null,
          ),
          _Step(
            label: 'Save a food you eat often',
            detail: 'Then it is one tap next time, and pinned if you like.',
            onTap: () => context.push('/foods'),
          ),
          _Step(
            label: 'Set daily targets',
            detail: 'Optional. Without them, nothing is compared.',
            onTap: () => showMacroTargetsSheet(context),
          ),
          _Step(
            label: 'Connect your household',
            detail: 'Optional. Shares the library, not your diary.',
            onTap: () => context.push('/household'),
          ),
        ],
      ),
    );
  }
}

/// Whether the words have grown past what one row can hold.
bool _tight(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(14) > 21;

Widget _dismiss(WidgetRef ref) => IconButton(
  key: const ValueKey<String>('getting-started-dismiss'),
  icon: const Icon(Icons.close),
  tooltip: 'Hide getting started',
  onPressed: () => ref.read(gettingStartedProvider.notifier).dismiss(),
);

class _Step extends StatelessWidget {
  const _Step({required this.label, required this.detail, required this.onTap});

  final String label;
  final String detail;

  /// Null for the step that is done here rather than somewhere else.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final Widget contents = Padding(
      padding: const EdgeInsets.symmetric(vertical: HearthSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // Never a tick: nothing here is owed, so a box that starts
          // unchecked would make four suggestions look like four debts.
          Icon(
            onTap == null ? Icons.east : Icons.chevron_right,
            size: 18,
            color: colors.accent,
          ),
          const SizedBox(width: HearthSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(label, style: context.text.label),
                Text(
                  detail,
                  style: context.text.metadata.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return contents;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(HearthRadius.sm),
      child: contents,
    );
  }
}
