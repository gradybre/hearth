import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/centred_message.dart';
import '../../app/widgets/reflowing_row.dart';
import '../../data/local/measurement_store.dart';
import '../../domain/measurement/measurement_choice.dart';
import '../../domain/measurement/measurement_resolution.dart';
import '../../domain/measurement/measurement_review.dart';
import '../../domain/units/portion_measure.dart';
import '../../domain/units/quantity.dart';
import 'measurement_review_screen.dart';

/// Loads one recipe's review and records what the cook decides.
///
/// The screen itself takes plain data and callbacks, so it can be tested and
/// photographed without a database. This is the half that knows where the
/// answers come from and where they go.
class MeasurementReviewRoute extends ConsumerWidget {
  const MeasurementReviewRoute({required this.recipeId, super.key});

  final String recipeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<MeasurementReview> review = ref.watch(
      measurementReviewProvider(recipeId),
    );
    final String? title = ref.watch(recipeByIdProvider(recipeId)).value?.title;

    return review.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      // Words rather than a spinner that never stops. A store that threw is
      // not "still loading", and the screen that spun for ever saying
      // nothing is the failure this project has already shipped once.
      error: (Object error, StackTrace _) => Scaffold(
        appBar: AppBar(title: const Text('Recipe review')),
        body: CentredMessage(
          children: <Widget>[
            Text(
              'These measurements could not be read.',
              style: context.text.sectionHeader,
            ),
            const SizedBox(height: HearthSpacing.sm),
            Text('$error', style: context.text.metadata),
          ],
        ),
      ),
      data: (MeasurementReview data) => MeasurementReviewScreen(
        review: data,
        recipeTitle: title,
        onSkip: () => context.pop(),
        onChoose: (MeasurementReviewRow row) => _decide(context, ref, row),
      ),
    );
  }

  Future<void> _decide(
    BuildContext context,
    WidgetRef ref,
    MeasurementReviewRow row,
  ) async {
    final List<PortionMeasure> candidates = row.resolution.candidates;
    if (candidates.isEmpty || row.food == null) {
      // Nothing to choose between. Saying so is the honest answer; inventing
      // a figure to fill the row is what this whole change is against.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            row.resolution.outcome == MeasurementOutcome.noFood
                ? 'Match this line to a food first.'
                : 'No published measure covers this line yet. '
                      'Weigh it, or give the food a serving in this unit.',
          ),
        ),
      );
      return;
    }

    final _Decision? picked = await showModalBottomSheet<_Decision>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheet) =>
          _PreparationSheet(row: row, candidates: candidates),
    );
    if (picked == null || !context.mounted) return;

    final MeasurementStore store = ref.read(measurementStoreProvider);
    final String householdId = ref.read(currentHouseholdIdProvider);
    final DateTime now = DateTime.now().toUtc();
    final MeasurementChoice choice = MeasurementChoice(
      ingredientId: row.ingredient.id,
      foodId: row.food!.id,
      measure: picked.measure,
      reviewedAt: now,
      againstPreparation: row.ingredient.prepNote,
      scope: picked.remember
          ? MeasurementScope.household
          : MeasurementScope.thisRecipe,
    );

    await store.saveForLine(
      householdId: householdId,
      recipeId: recipeId,
      choice: choice,
      updatedAt: now,
    );
    // Two writes rather than a flag, so cancelling a review can never leave
    // a household rule behind.
    if (picked.remember) {
      await store.rememberForHousehold(
        householdId: householdId,
        choice: choice,
        updatedAt: now,
      );
    }
    ref.invalidate(measurementReviewProvider(recipeId));
  }
}

class _Decision {
  const _Decision({required this.measure, required this.remember});

  final PortionMeasure measure;
  final bool remember;
}

/// Which form the line meant, with what each one weighs.
///
/// The figures are the point. "Chopped or torn" is not a question anybody can
/// answer in the abstract — shown as 57 g against 72 g for the same two cups,
/// it is obvious which one the cook meant.
class _PreparationSheet extends StatefulWidget {
  const _PreparationSheet({required this.row, required this.candidates});

  final MeasurementReviewRow row;
  final List<PortionMeasure> candidates;

  @override
  State<_PreparationSheet> createState() => _PreparationSheetState();
}

class _PreparationSheetState extends State<_PreparationSheet> {
  bool _remember = false;

  @override
  Widget build(BuildContext context) {
    final String name = widget.row.ingredient.name;
    return SafeArea(
      // Scrollable and height-capped, because at triple text size the three
      // options and their weights are 174 pixels taller than the sheet. A
      // bottom sheet does not scroll its child for you, so without this the
      // cook reaching for large text loses the Cancel button and the last
      // option — the two things most worth reaching.
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              HearthSpacing.lg,
              0,
              HearthSpacing.lg,
              HearthSpacing.lg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('How was the $name?', style: context.text.sectionHeader),
                const SizedBox(height: HearthSpacing.sm),
                for (final PortionMeasure measure in widget.candidates)
                  _Option(
                    measure: measure,
                    amount: widget.row.ingredient.quantity,
                    onTap: () => Navigator.of(context)
                        .pop(_Decision(measure: measure, remember: _remember)),
                  ),
                const SizedBox(height: HearthSpacing.sm),
                // Unticked by default: a decision for one salad is not a rule
                // for the kitchen until somebody says it is.
                CheckboxListTile(
                  key: const Key('measurement-remember'),
                  value: _remember,
                  onChanged: (bool? on) =>
                      setState(() => _remember = on ?? false),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    'Remember this for my household',
                    style: context.text.body,
                  ),
                  subtitle: Text(
                    'Use it for this food in other recipes too.',
                    style: context.text.metadata,
                  ),
                ),
                // A visible way out, not just the drag handle: a sheet whose
                // only dismissal is a gesture is a sheet somebody using a
                // screen reader or a keyboard cannot leave.
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    required this.measure,
    required this.amount,
    required this.onTap,
  });

  final PortionMeasure measure;
  final Quantity? amount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final double? grams = amount == null ? null : measure.gramsFor(amount!);
    final String weight = grams == null ? '' : '${(grams * 10).round() / 10} g';
    return InkWell(
      key: Key(
        'measurement-option-${measure.preparation ?? measure.basis.name}',
      ),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: HearthSpacing.md),
        child: ReflowingRow(
          leading: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                measure.preparation ?? 'As stated',
                style: context.text.body,
              ),
              if (measure.source.displayName != null)
                Text(measure.source.displayName!, style: context.text.metadata),
            ],
          ),
          trailing: Text(weight, style: context.text.label),
        ),
      ),
    );
  }
}
