import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/centred_message.dart';
import '../../app/widgets/reflowing_row.dart';
import '../../data/adapters/ai_measure_source.dart';
import '../../data/local/measurement_store.dart';
import '../../domain/measurement/ai_measure_proposal.dart';
import '../../domain/measurement/measurement_choice.dart';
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
    if (candidates.isEmpty) {
      // Nothing published covers this line. Saying so is still the honest
      // answer, and inventing a figure to fill the row is still what this
      // whole change is against — but a snackbar left the cook with the
      // problem and no next step. Three next steps, one of which costs money
      // and says so.
      final PortionMeasure? supplied = await _unsupported(context, ref, row);
      if (supplied == null || !context.mounted) return;
      await _save(
        context,
        ref,
        row,
        _Decision(measure: supplied, remember: false),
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
    await _save(context, ref, row, picked);
  }

  Future<void> _save(
    BuildContext context,
    WidgetRef ref,
    MeasurementReviewRow row,
    _Decision picked,
  ) async {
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

/// What a cook can do about a line nothing published covers.
enum _Unsupported { askAi, enterWeight, skip }

extension on MeasurementReviewRoute {
  /// The fallback flow: offer, ask, review, accept or correct.
  ///
  /// Returns the measure to save, or null if the cook backed out at any
  /// point. Every step is theirs — nothing here runs without a press, and the
  /// AI step says on its face that it costs.
  Future<PortionMeasure?> _unsupported(
    BuildContext context,
    WidgetRef ref,
    MeasurementReviewRow row,
  ) async {
    final bool canAsk = ref.read(aiMeasureProvider) != null;
    final _Unsupported? next = await showModalBottomSheet<_Unsupported>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheet) =>
          _UnsupportedSheet(row: row, canAsk: canAsk),
    );
    if (next == null || !context.mounted) return null;

    switch (next) {
      case _Unsupported.skip:
        return null;
      case _Unsupported.enterWeight:
        return _enterWeight(context, row);
      case _Unsupported.askAi:
        return _askAi(context, ref, row);
    }
  }

  Future<PortionMeasure?> _askAi(
    BuildContext context,
    WidgetRef ref,
    MeasurementReviewRow row,
  ) async {
    final AiMeasureSource? ai = ref.read(aiMeasureProvider);
    final Quantity? quantity = row.ingredient.quantity;
    if (ai == null || quantity == null) return null;

    final AiMeasureCancellation token = AiMeasureCancellation();
    // The spinner is a route of its own so that dismissing it cancels: a
    // person who changes their mind mid-call must not have the answer applied
    // when it lands.
    final Future<AiMeasureOutcome> pending = ai.propose(
      AiMeasureRequest(
        ingredientText: row.ingredient.name,
        quantity: quantity,
        foodName: row.food!.name,
        foodBrand: row.food!.brand,
        // Empty by construction here — this path exists because nothing
        // published covers the line — but passed rather than assumed, so a
        // later change that offers the fallback elsewhere still scopes the
        // reply to real records.
        candidates: row.resolution.candidates,
      ),
      cancellation: token,
    );

    final AiMeasureOutcome? outcome =
        await showModalBottomSheet<AiMeasureOutcome>(
          context: context,
          isScrollControlled: true,
          isDismissible: true,
          showDragHandle: true,
          builder: (BuildContext sheet) =>
              _AskingSheet(pending: pending, onDismissed: token.cancel),
        );
    if (!context.mounted) return null;
    if (outcome == null) {
      token.cancel();
      return null;
    }

    switch (outcome) {
      case AiMeasureRefused(
        :final String message,
        :final AiMeasureFailure failure,
      ):
        if (failure == AiMeasureFailure.cancelled) return null;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
        // Refused is not the end of the line: the manual route is still there
        // and is offered again rather than making them start over.
        return _enterWeight(context, row);
      case AiMeasureAnswered(:final AiMeasureProposal proposal):
        switch (proposal) {
          case AiInsufficient():
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'The service could not say. You can weigh it instead.',
                ),
              ),
            );
            return _enterWeight(context, row);
          case AiChoseCandidate(:final PortionMeasure measure):
            // It picked one of ours, so this is a documented measure and not
            // an estimate at all.
            return measure;
          case AiEstimated():
            return _reviewEstimate(context, row, proposal, quantity);
        }
    }
  }

  /// The estimate, shown as an estimate, with the weight editable before it
  /// is accepted (packet §5).
  Future<PortionMeasure?> _reviewEstimate(
    BuildContext context,
    MeasurementReviewRow row,
    AiEstimated estimate,
    Quantity quantity,
  ) async {
    final double? grams = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheet) =>
          _EstimateSheet(row: row, estimate: estimate),
    );
    if (grams == null) return null;
    // Rebuilt from the accepted figure rather than passed through, so an
    // edited weight is still an AI estimate: correcting a guess by hand does
    // not make it a measurement, and the provenance has to survive into the
    // snapshot.
    return AiEstimated(
      grams: grams,
      assumptions: estimate.assumptions,
    ).asMeasure(quantity);
  }

  /// The route that always works, whatever the service did.
  Future<PortionMeasure?> _enterWeight(
    BuildContext context,
    MeasurementReviewRow row,
  ) async {
    final Quantity? quantity = row.ingredient.quantity;
    if (quantity == null) return null;

    final double? grams = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheet) => _WeightSheet(row: row),
    );
    if (grams == null) return null;

    return PortionMeasure(
      portion: quantity,
      grams: grams,
      source: const MeasureSource(
        kind: MeasureSourceKind.recipeMeasured,
        displayName: 'You weighed it',
      ),
    );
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
              Text(measure.label ?? 'As stated', style: context.text.body),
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

/// A sheet body with the height cap and scroll every sheet here needs.
///
/// Factored out after the preparation sheet overflowed by 174 pixels at
/// triple text size: a bottom sheet does not scroll its child, and three
/// sheets repeating the fix would be three chances to forget it.
class _SheetBody extends StatelessWidget {
  const _SheetBody({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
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
              Text(title, style: context.text.sectionHeader),
              const SizedBox(height: HearthSpacing.sm),
              ...children,
            ],
          ),
        ),
      ),
    ),
  );
}

/// What to do about a line nothing published covers.
class _UnsupportedSheet extends StatelessWidget {
  const _UnsupportedSheet({required this.row, required this.canAsk});

  final MeasurementReviewRow row;
  final bool canAsk;

  @override
  Widget build(BuildContext context) => _SheetBody(
    title: 'No published measure for ${row.ingredient.name}',
    children: <Widget>[
      Text(
        'Nothing in USDA or your library says what this amount weighs.',
        style: context.text.body,
      ),
      const SizedBox(height: HearthSpacing.md),
      _Choice(
        key: const Key('measurement-enter-weight'),
        label: 'Enter weight',
        detail: 'Put it on the scale. This is the one that is always right.',
        onTap: () => Navigator.of(context).pop(_Unsupported.enterWeight),
      ),
      if (canAsk)
        _Choice(
          key: const Key('measurement-ask-ai'),
          label: 'Ask AI for an estimate',
          // Said plainly, on the button, every time. This is the only thing
          // in Hearth that spends money on a tap, and a cost that is only
          // mentioned in a settings screen is a cost nobody was told about.
          detail:
              'Uses your monthly AI allowance. The answer is a guess and '
              'will be labeled as one.',
          onTap: () => Navigator.of(context).pop(_Unsupported.askAi),
        ),
      _Choice(
        key: const Key('measurement-skip'),
        label: 'Skip for now',
        detail: 'The line stays uncounted and keeps saying so.',
        onTap: () => Navigator.of(context).pop(_Unsupported.skip),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ),
    ],
  );
}

/// The wait. Dismissing it cancels, which is also what stops a late reply.
class _AskingSheet extends StatefulWidget {
  const _AskingSheet({required this.pending, required this.onDismissed});

  final Future<AiMeasureOutcome> pending;
  final VoidCallback onDismissed;

  @override
  State<_AskingSheet> createState() => _AskingSheetState();
}

class _AskingSheetState extends State<_AskingSheet> {
  @override
  void initState() {
    super.initState();
    widget.pending.then((AiMeasureOutcome outcome) {
      if (mounted) Navigator.of(context).pop(outcome);
    });
  }

  @override
  Widget build(BuildContext context) => _SheetBody(
    title: 'Asking…',
    children: <Widget>[
      Row(
        children: <Widget>[
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: HearthSpacing.md),
          Expanded(
            child: Text(
              'Working out a weight for this line.',
              style: context.text.body,
            ),
          ),
        ],
      ),
      const SizedBox(height: HearthSpacing.md),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton(
          key: const Key('measurement-ai-cancel'),
          onPressed: () {
            widget.onDismissed();
            Navigator.of(context).pop();
          },
          child: const Text('Cancel'),
        ),
      ),
    ],
  );
}

/// The estimate, labelled, with its weight editable before anything is saved.
class _EstimateSheet extends StatefulWidget {
  const _EstimateSheet({required this.row, required this.estimate});

  final MeasurementReviewRow row;
  final AiEstimated estimate;

  @override
  State<_EstimateSheet> createState() => _EstimateSheetState();
}

class _EstimateSheetState extends State<_EstimateSheet> {
  late final TextEditingController _grams = TextEditingController(
    text: '${(widget.estimate.grams * 10).round() / 10}',
  );

  @override
  void dispose() {
    _grams.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _SheetBody(
    title: 'AI estimate',
    children: <Widget>[
      // Never colour alone (spec §6.3): the label says "estimate", the icon
      // repeats it, and the text below says it is a guess.
      // A plain row, not a ReflowingRow: there is nothing on the right, and
      // giving the label an `Expanded` leading half wrapped it into a narrow
      // column while the rest of the sheet sat empty beside it.
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              Icons.auto_awesome_outlined,
              size: 18,
              color: context.colors.textSecondary,
            ),
          ),
          const SizedBox(width: HearthSpacing.xs),
          Flexible(
            child: Text(
              'A guess, not a measurement',
              style: context.text.metadata,
            ),
          ),
        ],
      ),
      const SizedBox(height: HearthSpacing.sm),
      for (final String assumption in widget.estimate.assumptions)
        Padding(
          padding: const EdgeInsets.only(bottom: HearthSpacing.xxs),
          child: Text('• $assumption', style: context.text.metadata),
        ),
      const SizedBox(height: HearthSpacing.md),
      TextField(
        key: const Key('measurement-estimate-grams'),
        controller: _grams,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(
          labelText: 'Weight in grams',
          helperText: 'Change it if you know better.',
        ),
      ),
      const SizedBox(height: HearthSpacing.md),
      // No "remember for my household" here, deliberately and permanently. A
      // guess must never become a kitchen rule, however confident it looked
      // (packet §5).
      _Choice(
        key: const Key('measurement-use-estimate'),
        label: 'Use estimate for this recipe',
        detail: 'Only this recipe. It stays labeled as an estimate.',
        onTap: () {
          final double? grams = double.tryParse(_grams.text.trim());
          if (grams == null || grams <= 0) return;
          Navigator.of(context).pop(grams);
        },
      ),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Skip'),
        ),
      ),
    ],
  );
}

/// The scale. Always available, whatever the service did.
class _WeightSheet extends StatefulWidget {
  const _WeightSheet({required this.row});

  final MeasurementReviewRow row;

  @override
  State<_WeightSheet> createState() => _WeightSheetState();
}

class _WeightSheetState extends State<_WeightSheet> {
  final TextEditingController _grams = TextEditingController();

  @override
  void dispose() {
    _grams.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _SheetBody(
    title: 'What did it weigh?',
    children: <Widget>[
      Text('For ${widget.row.ingredient.name}.', style: context.text.body),
      const SizedBox(height: HearthSpacing.md),
      TextField(
        key: const Key('measurement-weight-grams'),
        controller: _grams,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Weight in grams'),
      ),
      const SizedBox(height: HearthSpacing.md),
      _Choice(
        key: const Key('measurement-save-weight'),
        label: 'Save',
        detail: 'Recorded as something you measured.',
        onTap: () {
          final double? grams = double.tryParse(_grams.text.trim());
          if (grams == null || grams <= 0) return;
          Navigator.of(context).pop(grams);
        },
      ),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ),
    ],
  );
}

/// One tappable choice with a line of explanation under it.
class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.detail,
    required this.onTap,
    super.key,
  });

  final String label;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: HearthSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label, style: context.text.body),
          const SizedBox(height: HearthSpacing.xxs),
          Text(detail, style: context.text.metadata),
        ],
      ),
    ),
  );
}
