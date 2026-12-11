import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/a11y/accessibility.dart';
import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/theme/hearth_typography.dart';
import '../../app/widgets/figure_text.dart';
import '../../app/widgets/ink_card.dart';
import '../../app/widgets/macro_rings.dart';
import '../../app/widgets/minor_nutrient_bars.dart';
import '../../app/widgets/reading_column.dart';
import '../../app/widgets/swipe_to_delete.dart';
import '../../app/widgets/sync_trouble_notice.dart';
import '../../app/widgets/undo_snackbar.dart';
import '../../app/widgets/unreadable_notice.dart';
import '../../data/repositories/plan_repository.dart';
import '../../domain/format/figure_format.dart';
import '../../domain/models/food.dart';
import '../../domain/models/macros.dart';
import '../../domain/models/recipe.dart';
import '../../domain/planning/day_format.dart';
import '../../domain/planning/day_picker_range.dart';
import '../../domain/planning/day_progress.dart';
import '../../domain/planning/log_state_change.dart';
import '../../domain/planning/logged_portion.dart';
import '../../domain/planning/meal_plan.dart';
import '../../domain/planning/nutrient_contributors.dart';
import '../../domain/planning/nutrient_coverage.dart';
import '../../domain/planning/portion_unit.dart';
import '../../domain/planning/target_schedule.dart';
import '../../domain/planning/week.dart';
import '../../domain/recipes/macro_calculator.dart';
import '../account/report_problem_screen.dart';
import 'day_picker_sheet.dart';
import 'entry_resolver.dart';
import 'getting_started_card.dart';
import 'log_sheet.dart';
import 'log_slot_sheet.dart';
import 'log_state_feedback.dart';
import 'logged_details_sheet.dart';
import 'macro_targets_sheet.dart';
import 'meal_source_actions.dart';
import 'nutrient_contributors_flow.dart';
import 'plan_date_header.dart';
import 'plan_view_control.dart';

/// The day view: plan and track in one place (spec §5.6).
///
/// This is the screen the success bar is judged on, so the shape follows the
/// daily loop rather than the data model: what's left today at the top, then
/// the slots in the order they are eaten, then one tap to confirm anything
/// already planned.
class DayScreen extends ConsumerWidget {
  const DayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final DateTime date = ref.watch(selectedDateProvider);
    final AsyncValue<List<MealPlanEntry>> entries = ref.watch(
      dayEntriesProvider,
    );
    final ResolvedTargets? loadedTargets = ref
        .watch(dayTargetResolutionProvider)
        .value;
    final ResolvedTargets? targetResolution =
        loadedTargets?.userId == ref.watch(currentUserIdProvider) &&
            loadedTargets?.weekStart == startOfWeek(date)
        ? loadedTargets
        : null;
    final MacroTargets? targets = targetResolution?.targets;
    final Map<String, Recipe> recipes = <String, Recipe>{
      for (final Recipe r
          in ref.watch(recipeLibraryProvider).value ?? const <Recipe>[])
        if (!r.isDeleted) r.id: r,
    };
    final Map<String, Food> foods = <String, Food>{
      for (final Food f
          in ref.watch(foodLibraryProvider).value ?? const <Food>[])
        if (!f.isDeleted) f.id: f,
    };

    final double gutter = MediaQuery.sizeOf(context).width >= 840
        ? HearthSpacing.gutterExpanded
        : HearthSpacing.gutterCompact;
    final bool compact =
        MediaQuery.sizeOf(context).width < 372 ||
        MediaQuery.textScalerOf(context).scale(16) > 20;
    final bool actionLeads = A11y.scaleOf(context) >= A11y.reflowThreshold;

    return entries.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      // The day is the screen Hearth opens on, so this is the failure most
      // likely to be the first thing somebody sees. It said the exception
      // and offered nothing (review N07).
      error: (Object e, StackTrace s) => Center(
        child: Padding(
          padding: const EdgeInsets.all(HearthSpacing.lg),
          child: UnreadableNotice(
            what: 'This day could not be read.',
            reassurance:
                'Nothing has been lost — this is a read, not a write. '
                'Anything you logged is still here.',
            onRetry: () => ref.invalidate(dayEntriesProvider),
          ),
        ),
      ),
      data: (List<MealPlanEntry> raw) {
        final List<ResolvedEntry> resolved = EntryResolver.resolveAll(
          raw,
          recipes: recipes,
          foods: foods,
        );

        // Bounded like the other section screens (review §6.2.7). Plan is the
        // one #61 missed, and it shows worst on the week — a row of a day's
        // figures laid across a metre of desk is not a row anybody reads
        // across. Both halves of the Day/Week toggle, so switching does not
        // change the width of the page under it.
        return ReadingColumn(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              gutter,
              compact ? HearthSpacing.sm : HearthSpacing.lg,
              gutter,
              gutter * 3,
            ),
            children: <Widget>[
              // What this device has not managed to send (review N17).
              // Above the day rather than in Settings: this is the screen
              // the logging happens on, and a log the other phone has not
              // got looks exactly like one it has.
              SyncTroubleNotice(
                onOpenDetails: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => const ReportProblemScreen(),
                  ),
                ),
              ),
              _DayHeader(date: date),
              SizedBox(height: compact ? HearthSpacing.sm : HearthSpacing.lg),
              // The summary and the action, in the order the room allows.
              //
              // Ordinarily the action goes directly under the figure it
              // changes: logging used to be a 24pt `+` at the end of a
              // meal's heading — one per slot, each the smallest control on
              // the screen, on the screen the success bar is measured on.
              // The `+`s are still there for somebody who has already
              // scrolled to the meal they mean; this is the way in for
              // somebody who has just eaten.
              //
              // Above [A11y.reflowThreshold] they swap. The summary is five
              // or six lines of large type by then and it pushed Log food
              // clean off the bottom of the screen — at three times the text
              // on a small phone the action was some two hundred points
              // below the fold, on the one screen the app is judged on
              // (review N09). Nothing is hidden and nothing shrinks: the
              // order simply puts the thing you came to do first, at exactly
              // the sizes where there is no room for both.
              ...<Widget>[
                if (actionLeads) ...<Widget>[
                  _LogFoodButton(date: date),
                  const SizedBox(height: HearthSpacing.lg),
                  _RemainingCard(
                    date: date,
                    rawEntries: raw,
                    entries: resolved,
                    targets: targets,
                    targetResolution: targetResolution,
                  ),
                ] else ...<Widget>[
                  _RemainingCard(
                    date: date,
                    rawEntries: raw,
                    entries: resolved,
                    targets: targets,
                    targetResolution: targetResolution,
                  ),
                  const SizedBox(height: HearthSpacing.lg),
                  _LogFoodButton(date: date),
                ],
              ],
              const SizedBox(height: HearthSpacing.lg),
              // "Meals", which the templates have always drawn and this
              // screen could not afford. It cost a line on the one
              // screen where the fold is the binding constraint —
              // U01's promise is that you can see what you ate for
              // breakfast without scrolling past a summary of it.
              //
              // The card pays for it now: collapsed to a figure, a bar
              // and a disclosure, it is a hundred points shorter than
              // the card that made the heading unaffordable.
              Text('Meals', style: context.text.screenSection),
              const SizedBox(height: HearthSpacing.sm),
              for (final MealSlot slot in MealSlot.values) ...<Widget>[
                _SlotSection(
                  slot: slot,
                  entries: EntryResolver.inSlot(resolved, slot),
                  date: date,
                  recipes: recipes,
                  foods: foods,
                  isLastSlot: slot == MealSlot.values.last,
                ),
                const SizedBox(height: HearthSpacing.lg),
              ],
              // A short way in for an empty library (review N19). Hides
              // itself once there is one, and on a dismissal.
              //
              // **At the end**, below the meals. It went above the header
              // first and pushed Log food off a 320-point phone at ordinary
              // text; below the summary it pushed the "Meals" heading off
              // instead. Both break N09's promise about what this screen
              // shows without scrolling, and a card explaining how to log a
              // meal, in the way of logging a meal, is a joke the review
              // did not make.
              //
              // Its first step reads "any meal above", which is now
              // literally true: on a first use the five slots above it are
              // compact "Nothing yet" rows, so the card is a short scroll
              // down from a day with nothing in it and absent from a day
              // with anything.
              const GettingStartedCard(),
            ],
          ),
        );
      },
    );
  }
}

/// The day's primary action (spec §5.6, and the November 2026 templates).
///
/// Full width and filled, because logging is what this screen is for and
/// "every extra tap is a tax you pay three times a day" (§5.6). It asks
/// which meal before it opens the log sheet — see [showLogSlotSheet] for
/// why that is asked rather than guessed.
class _LogFoodButton extends StatelessWidget {
  const _LogFoodButton({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FilledButton.icon(
      // Sized for a kitchen rather than to the 48pt floor: this is pressed
      // with the hand that just put the pan down (spec §5.6, §6.3).
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(HearthTouch.kitchenTarget),
      ),
      onPressed: () => showLogSlotSheet(context, date: date),
      icon: const Icon(Icons.add),
      label: Text('Log food', style: context.text.label),
    ),
  );
}

class _DayHeader extends ConsumerWidget {
  const _DayHeader({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PlanDateHeader.day(
    date: date,
    onPrevious: () => ref.read(selectedDateProvider.notifier).shiftDays(-1),
    onToday: () => ref.read(selectedDateProvider.notifier).today(),
    onNext: () => ref.read(selectedDateProvider.notifier).shiftDays(1),
    onCopy: () => _copyDay(context, ref, date),
    // Beside the title rather than in a band above the screen, which is
    // where [PlanScreen] used to draw it (the November 2026 templates).
    viewControl: PlanViewControl(
      value: PlanView.day,
      onChanged: (PlanView selection) =>
          ref.read(planViewProvider.notifier).show(selection),
    ),
  );

  /// Copies this day onto any number of others (spec §5.6).
  ///
  /// Single day, several days, and a repeating pattern are all the same
  /// gesture here: choose the days you mean.
  static Future<void> _copyDay(
    BuildContext context,
    WidgetRef ref,
    DateTime from,
  ) async {
    final List<DateTime>? targets = await showDayPicker(
      context,
      title: 'Copy this day to',
      actionLabel: 'Copy',
      intent: DayPickerIntent.copyDay,
      // The day being copied, not the day on screen: the range begins the
      // day after it, and it cannot be one of its own destinations. Passed
      // rather than read inside, so navigating behind the sheet cannot
      // redirect the write (review N21).
      source: from,
      note:
          'Copies arrive planned, not logged. Anything already on those '
          'days stays.',
    );
    if (targets == null || targets.isEmpty) return;

    final PlanRepository repository = ref.read(planRepositoryProvider);
    final List<MealPlanEntry> copied = await repository.copyDay(
      from: from,
      to: targets,
    );
    ref.invalidate(dayEntriesProvider);

    if (!context.mounted) return;
    if (copied.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nothing on this day to copy.')),
      );
      return;
    }

    // Undo of this operation, not of those days. A copy can land on four
    // days at once, and putting them back by hand is four navigations and
    // however many swipes — while the entries the destination already had
    // must survive it untouched (review N05).
    final int days = targets.length;
    showUndoSnackBar(
      ScaffoldMessenger.of(context),
      message:
          'Copied ${copied.length} '
          '${copied.length == 1 ? 'item' : 'items'} to '
          '$days ${days == 1 ? 'day' : 'days'}.',
      stackedAction: true,
      onUndo: () async {
        for (final MealPlanEntry entry in copied) {
          await repository.removeEntry(entry.id);
        }
        ref.invalidate(dayEntriesProvider);
      },
    );
  }
}

/// Remaining for the day (spec §5.6).
///
/// Calories lead and the three macros follow. Over/under is carried by an icon
/// and a word as well as colour — never colour alone (spec §6.3).
class _RemainingCard extends ConsumerStatefulWidget {
  const _RemainingCard({
    required this.date,
    required this.rawEntries,
    required this.entries,
    required this.targets,
    required this.targetResolution,
  });

  final DateTime date;
  final List<MealPlanEntry> rawEntries;
  final List<ResolvedEntry> entries;
  final MacroTargets? targets;
  final ResolvedTargets? targetResolution;

  @override
  ConsumerState<_RemainingCard> createState() => _RemainingCardState();
}

class _RemainingCardState extends ConsumerState<_RemainingCard> {
  NutrientContributorsEntryGuard? _entryGuard;

  @override
  void dispose() {
    _entryGuard?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // These watches refresh the action when a lifetime changes. The guard's
    // subscriptions also invalidate the old callback before that next frame.
    ref.watch(currentUserIdProvider);
    ref.watch(currentHouseholdIdProvider);
    ref.watch(planRepositoryProvider);
    _entryGuard?.close();
    final NutrientContributorsEntryGuard guard = _entryGuard =
        NutrientContributorsEntryGuard(
          ProviderScope.containerOf(context, listen: false),
        );
    // Capture this widget, not the State's later widget or replacement guard.
    final _RemainingCard rendered = widget;
    final List<ResolvedEntry> entries = rendered.entries;
    final MacroTargets? targets = rendered.targets;
    // Ink, not `context.colors`, because everything this method builds is
    // drawn inside the [InkCard] below — and `context` here is *above* the
    // theme that card installs. Reading the ambient palette would hand
    // paper-cream tokens to text on a cocoa ground, which is not a subtle
    // failure: the §6.3 contrast sweep caught "Nothing logged yet" at
    // #6b5849 on #332a22, 2.09:1. Widgets built further down (the hero, the
    // compact summary, the rings) sit below the swap and read it correctly.
    final HearthColors colors = HearthColors.ink();
    final Macros planned = EntryResolver.stillPlanned(entries);

    final DayProgress progress = DayProgress.fromParts(
      parts: EntryResolver.eatenParts(entries),
      coverage: EntryResolver.eatenCoverage(entries),
      missingSnapshotCount: EntryResolver.missingSnapshotCount(entries),
      targets: targets,
    );

    final String? totalsLine = _kcalTotalsLine(
      progress.forKind(MacroKind.calories),
    );
    final bool expanded = ref.watch(daySummaryExpandedProvider).value ?? false;
    final bool compact =
        MediaQuery.sizeOf(context).width < 372 ||
        MediaQuery.textScalerOf(context).scale(16) > 20;
    final Widget plannedLabel = Text(
      '${groupedFigure(planned.kcal.round())} kcal still planned',
      style: context.text.metadata.copyWith(color: colors.textMuted),
    );

    Future<void> showContributors(SupportedNutrient nutrient) => guard.open(
      context,
      date: rendered.date,
      nutrient: nutrient,
      entries: rendered.rawEntries,
    );

    return InkCard(
      padding: !expanded && !compact
          ? const EdgeInsets.symmetric(
              horizontal: HearthSpacing.lg,
              vertical: HearthSpacing.sm,
            )
          : null,
      child: Semantics(
        label: compact ? 'Daily totals' : null,
        container: compact,
        explicitChildNodes: compact,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // No "Daily totals" heading. Board A2 opens the card on the
            // figure itself, and a heading above "850 kcal left" labels
            // a sentence that is already its own label — it cost a line
            // at the top of the screen the app is judged on.
            //
            // The compact card never drew one either: it carries the
            // words as a semantics label instead (see the `Semantics`
            // above), because there the figures are a row of numbers
            // with nothing naming them out loud.
            // What is still to come, which board A2's card does not
            // draw. Behind the disclosure rather than gone: the same
            // place the target's provenance already sits, and for the
            // same reason — a collapsed card is the one figure the
            // screen is opened for, and this is a second one.
            if (expanded && !planned.isZero) ...<Widget>[
              plannedLabel,
              const SizedBox(height: HearthSpacing.xs),
            ],
            // The headline, above everything including the "nothing logged"
            // and "incomplete" notes below it. Calories are what the screen
            // is opened to find out, and in the templates they are the one
            // thing readable from across a kitchen.
            //
            // **Collapsed only, and that is not a compromise.** Expanded is
            // §5.6's approved rings, and the calories ring is one of them —
            // so a headline above it would be the same figure twice, by two
            // controls, both answering to `macro-total-calories`. Collapsed
            // is also the default and the state the templates draw, so the
            // hero is what the day screen opens on.
            if (!expanded)
              _DayHero(
                progress: progress,
                compact: compact,
                onSelect: showContributors,
              ),
            if (progress.countedParts == 0) ...<Widget>[
              const SizedBox(height: HearthSpacing.xs),
              Text(
                'Nothing logged yet',
                style: context.text.metadata.copyWith(color: colors.textMuted),
              ),
            ],
            if (progress.missingSnapshotCount > 0) ...<Widget>[
              const SizedBox(height: HearthSpacing.xs),
              Text(
                progress.availability == SavedNutritionAvailability.unavailable
                    ? 'Saved nutrition unavailable'
                    : 'Known subtotal · incomplete',
                style: context.text.body,
              ),
              Text(
                '${progress.missingSnapshotCount} logged '
                '${progress.missingSnapshotCount == 1 ? 'meal has' : 'meals have'} '
                'no saved nutrition. Target comparisons are unavailable.',
                style: context.text.metadata.copyWith(color: colors.textMuted),
              ),
            ],
            // Nothing under the collapsed hero. The row below it is a
            // line of text inside a button, and a button brings its own
            // padding — A2 leaves 13 points between the bar and the
            // line under it, which that padding already is. Twelve more
            // put the card's last line a third of an inch low.
            if (expanded)
              const SizedBox(height: HearthSpacing.md)
            else if (compact && progress.countedParts == 0)
              const SizedBox(height: HearthSpacing.xs),
            if (expanded) ...<Widget>[
              // All four rings, calories included, although the headline
              // above has already said the calories. The rings are §5.6's
              // approved expanded presentation and dropping one of them is
              // a decision about that presentation rather than about this
              // card's ground — Brendan's call, not a side effect.
              MacroRings(
                progress: progress,
                onSelect: (MacroKind kind) =>
                    showContributors(_supportedMacro(kind)),
              ),
              // Below the rings and quieter than them: these have targets now,
              // but calories are still meant to be the loudest thing here and a
              // ring would put the three on a level with the four (spec §5.6).
              //
              // Shown whether or not anything has stated a value; the bars say
              // so themselves. Hiding them was the first design and it made the
              // feature invisible — most foods in an established library
              // predate these columns, so "nothing has said" is the ordinary
              // answer, and an absent row reads as a feature that was never
              // built.
              const SizedBox(height: HearthSpacing.lg),
              MinorNutrientBars(
                progress: progress,
                onSelect: (MinorNutrient kind) =>
                    showContributors(_supportedMinor(kind)),
              ),
            ] else if (compact)
              _CompactSummary(progress: progress, onSelect: showContributors),
            if (!expanded && compact && !planned.isZero) ...<Widget>[
              const SizedBox(height: HearthSpacing.sm),
              plannedLabel,
            ],
            if (expanded || compact) const SizedBox(height: HearthSpacing.sm),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: HearthSpacing.sm,
              runSpacing: HearthSpacing.xs,
              children: <Widget>[
                // Where the targets came from, and how to change them.
                // Beside the figures when they are showing; behind the
                // disclosure when they are not, because a collapsed card
                // that still explains its targets is explaining numbers
                // it is not displaying.
                //
                // **Unless there are none**, and then it says so whatever
                // state the card is in. With no targets the headline is a
                // bare "400 kcal" and the bar is gone, and that is the same
                // card a day with targets draws minus two things — so a
                // household whose targets stopped resolving got no bar, no
                // comparison and nothing saying why, on the one screen the
                // app is judged on. The rule above is about not explaining
                // numbers that are not on screen; "Set targets" explains
                // nothing, it is the missing door.
                if (expanded || compact || targets == null)
                  TargetSourceAction(
                    resolution: rendered.targetResolution,
                    hasTargets: targets != null,
                  ),
                // The pair of numbers the headline was worked out from,
                // on the same line as the way to the rest of them —
                // which is how A2 ends the card. It had a line of its
                // own under the bar, and the card was four lines deep
                // before the day's first meal.
                //
                // Not when the rings are showing: they carry their own
                // figures, and this would be the calories twice.
                if (!expanded && totalsLine != null)
                  Text(
                    totalsLine,
                    style: context.text.body.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                TextButton(
                  onPressed: () => ref
                      .read(daySummaryExpandedProvider.notifier)
                      .set(expanded: !expanded),
                  // The words board A2 prints, and a mark that says
                  // which way it goes. Flexible, because at three times
                  // the text "Nutrition details" is wider than a phone
                  // and a Row inside a Wrap cannot give way on its own.
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Flexible(
                        child: Text(expanded ? 'Less' : 'Nutrition details'),
                      ),
                      Icon(
                        expanded
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_right,
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (!expanded && !compact)
              _DailyMacroColumns(
                progress: progress,
                onSelect: showContributors,
              ),
          ],
        ),
      ),
    );
  }
}

/// "1,350 of 2,200 kcal logged", or nothing at all.
///
/// Null wherever that pair of numbers would be a lie: nothing counted,
/// a day whose saved nutrition is incomplete, or no target to compare
/// against. [_DayHero] gates its bar on the same answer, because the bar
/// is a drawing of this line and the two must not disagree.
String? _kcalTotalsLine(MacroProgress kcal) {
  if (!kcal.hasKnownIntake) return null;
  if (kcal.availability == SavedNutritionAvailability.partial) return null;
  if (!kcal.canCompare) return null;
  return '${groupedFigure(kcal.consumed.round())} of '
      '${groupedFigure(kcal.target.round())} kcal logged';
}

/// The one figure the day screen is opened to find out (spec §5.6, and the
/// November 2026 templates).
///
/// Calories, as a sentence rather than a column: "1600 kcal left" in the
/// serif headline, a bar under it, and the totals it was worked out from
/// below that. It is the loudest thing on the loudest card because logging
/// speed is what Hearth is judged on, and the question people open this
/// screen with is how much is left.
///
/// **The word is the signal and the colour is the decoration** (spec §6.3).
/// "left", "over" and "on target" are in the headline itself, the arrow or
/// check repeats them, and the bar's colour is the third thing to say it
/// rather than the first.
///
/// It takes the calorie readout's judgement from [MacroProgress.tone] rather
/// than forming its own. Mapping "met" onto "under" is how a day landing
/// exactly on target came to read "0 left" with a down arrow beside a ring
/// that said "on target" — one day, contradicted by two views of itself.
class _DayHero extends StatelessWidget {
  const _DayHero({
    required this.progress,
    required this.compact,
    required this.onSelect,
  });

  final DayProgress progress;

  /// The card's own narrow-or-enlarged rule, not a second one.
  ///
  /// Past it the headline is not shrunk, it is **abandoned**: the card goes
  /// back to the one-line readout §5.6 approved, and the bar goes away with
  /// it. A 34pt headline is 102pt at three times the text, and the gentler
  /// fix of dropping it to the section-header role still left 60pt of
  /// "1400 kcal left" above a bar above the figures — which put the day's
  /// actual numbers off the bottom of a 320x568 phone. The integration
  /// sweep says so in as many words: a nutrition fact has to be above the
  /// initial fold.
  ///
  /// So the template's hero is the design for ordinary text, and this is
  /// what the same card does when the room runs out. Neither caps anything:
  /// both reflow, and both scale with the setting (spec §6.3).
  final bool compact;

  final ValueChanged<SupportedNutrient> onSelect;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final MacroProgress kcal = progress.forKind(MacroKind.calories);
    final int eaten = kcal.consumed.round();

    final TargetIndicator? indicator = !kcal.canCompare
        ? null
        : switch (kcal.tone) {
            MacroTone.over => TargetIndicator.forState(
              TargetState.over,
              amount: groupedFigure(kcal.remaining!.abs().round()),
            ),
            MacroTone.good when kcal.state == MacroProgressState.met =>
              TargetIndicator.forState(TargetState.met),
            MacroTone.good || MacroTone.neutral => TargetIndicator.forState(
              TargetState.under,
              amount: groupedFigure(kcal.remaining!.round()),
            ),
          };

    final String spoken = !kcal.hasKnownIntake
        ? 'Calories, saved nutrition unavailable.'
        : kcal.availability == SavedNutritionAvailability.partial
        ? '$eaten calories known subtotal. Incomplete saved nutrition.'
        : kcal.canCompare
        ? '$eaten of ${kcal.target.round()} calories. '
              '${indicator!.semanticLabel}'
        : '$eaten calories consumed.';

    if (compact) {
      // The readout as it was before the headline existed, word for word:
      // the amount and its unit together, the target wrapping to its own
      // line, and the state as an icon and a word under them.
      return _TotalAction(
        nutrient: SupportedNutrient.calories,
        onSelect: onSelect,
        label: spoken,
        child: Wrap(
          spacing: HearthSpacing.md,
          runSpacing: HearthSpacing.xxs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text(
              !kcal.hasKnownIntake
                  ? 'Calories —'
                  : kcal.availability == SavedNutritionAvailability.partial
                  ? '${groupedFigure(eaten)} kcal known'
                  : '${groupedFigure(eaten)} kcal',
              style: context.text.body.copyWith(
                decoration: TextDecoration.underline,
              ),
            ),
            if (kcal.canCompare)
              Text(
                'of ${groupedFigure(kcal.target.round())} kcal',
                style: context.text.body,
              ),
            if (indicator != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    indicator.icon,
                    size: 16,
                    color: kcal.isOver ? colors.overAccent : colors.textMuted,
                  ),
                  const SizedBox(width: HearthSpacing.xxs),
                  Text(
                    indicator.shortLabel,
                    style: context.text.metadata.copyWith(
                      color: kcal.isOver ? colors.overAccent : colors.textMuted,
                    ),
                  ),
                ],
              ),
          ],
        ),
      );
    }

    // The headline, and whether there is anything to put under it. Only a day
    // with a target has a state to report; the other three cases are the
    // total itself, and a bar with nothing to fill against would be a
    // drawing of a number we do not have.
    final String headline;
    if (!kcal.hasKnownIntake) {
      headline = 'Calories —';
    } else if (kcal.availability == SavedNutritionAvailability.partial) {
      headline = '${groupedFigure(eaten)} kcal known';
    } else if (indicator == null) {
      headline = '${groupedFigure(eaten)} kcal';
    } else {
      headline = switch (kcal.tone) {
        MacroTone.over =>
          '${groupedFigure(kcal.remaining!.abs().round())} kcal over',
        MacroTone.good when kcal.state == MacroProgressState.met => 'On target',
        // Neutral is the untouched day: still "left", and the honest amount.
        MacroTone.good || MacroTone.neutral =>
          '${groupedFigure(kcal.remaining!.round())} kcal left',
      };
    }
    // The line the bar draws. It is printed by the card rather than here,
    // on the same row as the disclosure — board A2 ends the card with one
    // line, not two.
    final String? totals = _kcalTotalsLine(kcal);

    final Color tone = kcal.isOver ? colors.overAccent : colors.accent;

    return Semantics(
      key: const ValueKey<String>('macro-total-calories'),
      label: spoken,
      hint: 'Show logged meals contributing to this total',
      button: true,
      onTap: () => onSelect(SupportedNutrient.calories),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => onSelect(SupportedNutrient.calories),
        excludeFromSemantics: true,
        borderRadius: BorderRadius.circular(HearthRadius.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: HearthTouch.androidTarget,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              // Wrap rather than Row: at three times the text "1600 kcal
              // left" is wider than a 320pt phone on its own, and the arrow
              // beside it has to drop to the next line rather than squeeze
              // the words it is repeating.
              Wrap(
                spacing: HearthSpacing.sm,
                runSpacing: HearthSpacing.xxs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  FigureText(headline, style: context.text.heroReadout),
                  if (indicator != null)
                    Icon(indicator.icon, size: 20, color: tone),
                ],
              ),
              if (totals != null) ...<Widget>[
                const SizedBox(height: HearthSpacing.sm),
                ClipRRect(
                  borderRadius: BorderRadius.circular(HearthRadius.sm),
                  child: LinearProgressIndicator(
                    value: kcal.barFill,
                    minHeight: 10,
                    backgroundColor: colors.progressTrack,
                    valueColor: AlwaysStoppedAnimation<Color>(tone),
                    // The headline above already says the number and the
                    // state; a bar repeating it is the same fact a third
                    // time, in a voice that cannot say "left".
                    semanticsLabel: null,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The rest of the day in two lines, under the calorie headline
/// (spec §5.6).
///
/// Same numbers, same words, same three minor nutrients — including the ones
/// nothing has stated, which read as a dash. What it drops is the drawing:
/// the rings are the better picture of a day and the worse first screen,
/// because at ordinary text they push the first meal below the fold.
///
/// Calories are not here. They are [_DayHero], above this and above the
/// rings both, so that the figure the screen is read for is in one place
/// whichever view is open.
class _CompactSummary extends StatelessWidget {
  const _CompactSummary({required this.progress, required this.onSelect});

  final DayProgress progress;
  final ValueChanged<SupportedNutrient> onSelect;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _CompactRow(
          onSelect: onSelect,
          readouts: <_Readout>[
            for (final MacroKind kind in <MacroKind>[
              MacroKind.protein,
              MacroKind.carbs,
              MacroKind.fat,
            ])
              _macro(progress.forKind(kind)),
          ],
          style: context.text.metadata.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: HearthSpacing.xxs),
        _CompactRow(
          onSelect: onSelect,
          readouts: <_Readout>[
            for (final MinorNutrient nutrient in MinorNutrient.values)
              _minor(progress.minor(nutrient)),
          ],
          style: context.text.metadata.copyWith(color: colors.textMuted),
        ),
      ],
    );
  }

  static _Readout _macro(MacroProgress macro, {bool includeLabel = true}) {
    final String label = MacroRings.labelFor(macro.kind);
    final String prefix = includeLabel ? '$label ' : '';
    final String unit = MacroRings.unitFor(macro.kind);
    if (macro.availability != SavedNutritionAvailability.complete) {
      return _Readout(
        nutrient: _supportedMacro(macro.kind),
        text: macro.hasKnownIntake
            ? '$prefix${macro.consumed.round()}$unit known'
            : '$prefix—',
        spoken: macro.hasKnownIntake
            ? '$label, ${macro.consumed.round()} $unit known subtotal. Incomplete saved nutrition.'
            : '$label, saved nutrition unavailable.',
      );
    }
    return _Readout(
      nutrient: _supportedMacro(macro.kind),
      text: macro.hasTarget
          ? '$prefix${macro.consumed.round()}/${macro.target.round()}$unit'
          : '$prefix${macro.consumed.round()}$unit',
      // Spoken in words. A slash is punctuation and an unspaced unit is not a
      // word — the rings say "Protein: 20 of 150 g" and this has to say the
      // same thing, or the compact view is a downgrade for anyone listening
      // to it rather than looking at it (spec §6.3).
      spoken: macro.hasTarget
          ? '$label, ${macro.consumed.round()} of ${macro.target.round()} $unit.'
          : '$label, ${macro.consumed.round()} $unit consumed.',
    );
  }

  /// A dash, never a zero, and a floor marked as one (spec §5.6).
  ///
  /// "0" would claim the day had none of it, when the truth is that nothing
  /// eaten was ever asked. And a total that does not account for everything
  /// eaten is a floor rather than a figure — printed bare it reads exactly
  /// like a complete one, which is the whole defect this column exists to
  /// avoid. The compact view marks it and says so out loud.
  static _Readout _minor(MinorProgress nutrient) {
    final MinorNutrient kind = nutrient.nutrient;
    final String target = '${nutrient.target.round()}${kind.unit}';

    if (nutrient.availability == SavedNutritionAvailability.unavailable) {
      return _Readout(
        nutrient: _supportedMinor(kind),
        text: '${kind.label} —',
        spoken: '${kind.label}, saved nutrition unavailable.',
      );
    }

    if (!nutrient.isKnown) {
      return _Readout(
        nutrient: _supportedMinor(kind),
        text: nutrient.canCompare
            ? '${kind.label} —/$target'
            : '${kind.label} —',
        // The word, not the dash: most screen readers pass over punctuation
        // at default verbosity, so "Fiber, of 28 g" would be both
        // ungrammatical and silent about the thing that matters.
        spoken:
            '${kind.label}, not stated${nutrient.canCompare ? ', of ${nutrient.target.round()} ${kind.unit}' : ''}.'
            '${nutrient.countedParts == 0 ? ' Nothing logged yet.' : ''}',
      );
    }

    final String amount = nutrient.consumed!.round().toString();
    final bool floor = nutrient.coverage != MinorCoverage.complete;
    return _Readout(
      nutrient: _supportedMinor(kind),
      // "≥" rather than a bare number: at a glance it is the difference
      // between "you have had 14 g of fiber" and "you have had at least 14 g,
      // and something you ate never said".
      text:
          '${kind.label} ${floor ? '≥' : ''}$amount${nutrient.canCompare ? '/$target' : kind.unit}',
      spoken:
          '${kind.label}, ${floor ? 'at least ' : ''}$amount${nutrient.canCompare ? ' of ${nutrient.target.round()}' : ''} ${kind.unit}.'
          '${floor ? ' Not a full count.' : ''}',
    );
  }
}

/// Everyday macro totals beneath the daily calorie headline.
class _DailyMacroColumns extends StatelessWidget {
  const _DailyMacroColumns({required this.progress, required this.onSelect});

  final DayProgress progress;
  final ValueChanged<SupportedNutrient> onSelect;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final kind in [MacroKind.protein, MacroKind.carbs, MacroKind.fat])
        Expanded(child: _cell(context, progress.forKind(kind))),
    ],
  );

  Widget _cell(BuildContext context, MacroProgress macro) {
    final readout = _CompactSummary._macro(macro, includeLabel: false);
    return _TotalAction(
      nutrient: readout.nutrient,
      onSelect: onSelect,
      label: readout.spoken,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(MacroRings.labelFor(macro.kind), style: context.text.metadata),
          Text(readout.text, style: context.text.label),
        ],
      ),
    );
  }
}

/// One short readout: what it looks like, and what it says.
class _Readout {
  const _Readout({
    required this.nutrient,
    required this.text,
    required this.spoken,
  });

  final SupportedNutrient nutrient;
  final String text;
  final String spoken;
}

/// Several short readouts on one line, wrapping rather than overflowing.
class _CompactRow extends StatelessWidget {
  const _CompactRow({
    required this.readouts,
    required this.style,
    required this.onSelect,
  });

  final List<_Readout> readouts;
  final TextStyle style;
  final ValueChanged<SupportedNutrient> onSelect;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: HearthSpacing.md,
    runSpacing: HearthSpacing.xxs,
    children: <Widget>[
      for (final _Readout readout in readouts)
        _TotalAction(
          nutrient: readout.nutrient,
          onSelect: onSelect,
          label: readout.spoken,
          child: Text(
            readout.text,
            style: style.copyWith(decoration: TextDecoration.underline),
          ),
        ),
    ],
  );
}

/// Compact totals keep their existing reading order, with independent full-size
/// touch targets. The summary's explicit target action remains a separate path.
class _TotalAction extends StatelessWidget {
  const _TotalAction({
    required this.nutrient,
    required this.onSelect,
    required this.label,
    required this.child,
  });

  final SupportedNutrient nutrient;
  final ValueChanged<SupportedNutrient> onSelect;
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    key: ValueKey<String>(
      '${nutrient.minor == null ? 'macro' : 'minor'}-total-${nutrient.name}',
    ),
    label: label,
    hint: 'Show logged meals contributing to this total',
    button: true,
    onTap: () => onSelect(nutrient),
    excludeSemantics: true,
    child: InkWell(
      onTap: () => onSelect(nutrient),
      excludeFromSemantics: true,
      borderRadius: BorderRadius.circular(HearthRadius.sm),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: HearthTouch.androidTarget,
          minHeight: HearthTouch.androidTarget,
        ),
        child: Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1,
          heightFactor: 1,
          child: child,
        ),
      ),
    ),
  );
}

SupportedNutrient _supportedMacro(MacroKind kind) => switch (kind) {
  MacroKind.calories => SupportedNutrient.calories,
  MacroKind.protein => SupportedNutrient.protein,
  MacroKind.carbs => SupportedNutrient.carbs,
  MacroKind.fat => SupportedNutrient.fat,
};

SupportedNutrient _supportedMinor(MinorNutrient kind) => switch (kind) {
  MinorNutrient.fiber => SupportedNutrient.fiber,
  MinorNutrient.sodium => SupportedNutrient.sodium,
  MinorNutrient.cholesterol => SupportedNutrient.cholesterol,
};

/// Repeated labels keep the columns readable even after earlier meals scroll away.
class _MealColumns extends StatelessWidget {
  const _MealColumns({
    required this.slot,
    required this.total,
    required this.add,
    super.key,
  });
  final MealSlot slot;
  final Macros? total;
  final Widget add;

  static const labels = ['kcal', 'Protein', 'Carbs', 'Fat'];

  @override
  Widget build(BuildContext context) {
    final macros = total;
    final values = macros == null
        ? const ['—', '—', '—', '—']
        : [
            groupedFigure(macros.kcal.round()),
            '${macros.proteinG.round()} g',
            '${macros.carbG.round()} g',
            '${macros.fatG.round()} g',
          ];
    final title = Text(
      slot.label,
      style: context.text.label.copyWith(color: context.colors.accent),
    );
    final style = context.text.body.copyWith(
      fontWeight: FontWeight.w600,
      fontFeatures: [const FontFeature.tabularFigures()],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth <
            20 * MediaQuery.textScalerOf(context).scale(16)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: title),
                  add,
                ],
              ),
              Wrap(
                spacing: HearthSpacing.md,
                children: [
                  for (int i = 0; i < labels.length; i++)
                    Text(
                      i == 0
                          ? '${values[i]} kcal'
                          : '${labels[i]} ${values[i]}',
                      style: style,
                    ),
                ],
              ),
            ],
          );
        }
        return Row(
          children: [
            Expanded(flex: 2, child: title),
            for (int i = 0; i < labels.length; i++)
              Expanded(
                child: Semantics(
                  label:
                      '${labels[i]}, ${macros == null ? 'unavailable' : values[i]}',
                  excludeSemantics: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        labels[i],
                        textAlign: TextAlign.end,
                        style: context.text.metadata.copyWith(
                          color: context.colors.textSecondary,
                        ),
                      ),
                      Text(values[i], textAlign: TextAlign.end, style: style),
                    ],
                  ),
                ),
              ),
            SizedBox(width: HearthTouch.minTarget, child: add),
          ],
        );
      },
    );
  }
}

class _SlotSection extends ConsumerWidget {
  const _SlotSection({
    required this.slot,
    required this.entries,
    required this.date,
    required this.recipes,
    required this.foods,
    required this.isLastSlot,
  });

  final MealSlot slot;
  final List<ResolvedEntry> entries;
  final DateTime date;
  final Map<String, Recipe> recipes;
  final Map<String, Food> foods;

  /// The last section draws no closing rule: there is nothing under it to be
  /// separated from, and a line across the foot of the day reads as a cut-off
  /// list rather than as a boundary.
  final bool isLastSlot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final HearthColors colors = context.colors;
    final known = entries.where((e) => e.hasKnownNutrition);
    final incomplete = entries.any((e) => e.hasNutritionGap);
    final total = known.isEmpty
        ? null
        : Macros.sum(known.map((e) => e.contribution));
    final mixed =
        entries.any((e) => e.isPending) && entries.any((e) => !e.isPending);
    final add = IconButton(
      onPressed: () => showLogSheet(context, date: date, slot: slot),
      tooltip: 'Add to ${slot.label.toLowerCase()}',
      icon: Icon(Icons.add, color: colors.accent),
      constraints: const BoxConstraints(
        minWidth: HearthTouch.minTarget,
        minHeight: HearthTouch.minTarget,
      ),
      padding: EdgeInsets.zero,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (entries.isEmpty)
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: HearthSpacing.md,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      slot.label,
                      style: context.text.label.copyWith(color: colors.accent),
                    ),
                    Text(
                      'Nothing yet',
                      style: context.text.metadata.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              add,
            ],
          )
        else ...[
          _MealColumns(
            key: ValueKey('meal-totals-${slot.name}'),
            slot: slot,
            total: total,
            add: add,
          ),
          if (mixed || incomplete)
            Text(
              [
                if (mixed) 'Logged + planned',
                if (incomplete)
                  total == null
                      ? 'Meal totals unavailable'
                      : 'Known meal subtotal · incomplete',
              ].join(' · '),
              style: context.text.metadata.copyWith(color: colors.textMuted),
            ),
        ],
        for (final (int index, ResolvedEntry entry) in entries.indexed)
          _EntryRow(
            entry: entry,
            date: date,
            recipe: recipes[entry.entry.refId],
            food: foods[entry.entry.refId],
            // The rules between the rows belong to the meal. The one after
            // its last row would sit exactly where the section's own
            // boundary goes, and two hairlines a few points apart read as a
            // mistake rather than as emphasis — so the last row gives its
            // border up and the section draws the boundary (review N23).
            isLastInSection: index == entries.length - 1,
          ),
        if (!isLastSlot) ...<Widget>[
          // An empty meal has no row to leave the gap its rows leave.
          if (entries.isEmpty) const SizedBox(height: HearthSpacing.sm),
          // One boundary between every pair of meals, whether or not either
          // has anything in it. The day used to draw no section rule at all:
          // what read as one was each entry row's own bottom border, so a
          // meal with food in it ended in a line and an empty meal ended in
          // nothing, and empty Breakfast ran straight into Lunch (N23).
          //
          // The same token, thickness and full width as those row borders,
          // because it is the same line — it has simply stopped depending on
          // whether anybody ate.
          Container(
            key: ValueKey<String>('meal-section-rule-${slot.name}'),
            height: 1,
            color: colors.outline,
          ),
        ],
      ],
    );
  }
}

/// Opening a meal and recording eating are separate actions (UX-051).
///
/// The leading check keeps logging one tap. The body opens the current
/// source, while Cook starts the full saved recipe, never the personal
/// portion on this row. Swipe and the visible options keep their own jobs.
class _EntryRow extends ConsumerWidget {
  const _EntryRow({
    required this.entry,
    required this.date,
    required this.recipe,
    required this.food,
    this.isLastInSection = false,
  });

  final ResolvedEntry entry;
  final DateTime date;
  final Recipe? recipe;
  final Food? food;

  /// Whether the meal's own boundary follows this row, in which case the row
  /// draws no border of its own (review N23).
  final bool isLastInSection;

  bool get _sourceAvailable => switch (entry.entry.refType) {
    PlanRefType.recipe => recipe != null && !recipe!.isDeleted,
    PlanRefType.food => food != null && !food!.isDeleted,
  };

  /// A missing serving makes nutrition uncostable, not the food unavailable.
  /// Logged names still belong to the snapshot, even when its source changed.
  String get _label {
    final String? frozen = entry.entry.macroSnapshot?.label;
    if (entry.entry.isLogged && frozen != null && frozen.isNotEmpty) {
      return frozen;
    }
    return switch (entry.entry.refType) {
      PlanRefType.recipe => recipe?.title ?? entry.label,
      PlanRefType.food => food?.name ?? entry.label,
    };
  }

  String get _sourceKind => switch (entry.entry.refType) {
    PlanRefType.recipe =>
      recipe?.isEatenOut ?? false ? 'Restaurant meal' : 'Recipe',
    PlanRefType.food => 'Food',
  };

  void _openSource(BuildContext context) {
    openMealSource(context, entry.entry);
  }

  void _cook(BuildContext context, WidgetRef ref) {
    cookMealSource(context, ref, entry.entry);
  }

  /// Confirms this entry as eaten, or puts it back to planned.
  ///
  /// Logging recomputes from the library rather than trusting anything stored
  /// on the row: repeating a meal should record what that food is now, and
  /// the snapshot is taken at this moment (§4).
  Future<LogStateChange?> _toggleLogged(LogStateFeedback feedback) async {
    // A row callback can outlive the frame that supplied its label and
    // nutrition. Resolve from the current library before creating history.
    final Map<String, Recipe> recipes = <String, Recipe>{
      for (final Recipe current
          in feedback.container.read(recipeLibraryProvider).value ??
              const <Recipe>[])
        if (!current.isDeleted) current.id: current,
    };
    final Map<String, Food> foods = <String, Food>{
      for (final Food current
          in feedback.container.read(foodLibraryProvider).value ??
              const <Food>[])
        if (!current.isDeleted) current.id: current,
    };
    final ResolvedEntry current = EntryResolver.resolve(
      entry.entry,
      recipes: recipes,
      foods: foods,
    );
    final bool available = switch (entry.entry.refType) {
      PlanRefType.recipe => recipes.containsKey(entry.entry.refId),
      PlanRefType.food => foods.containsKey(entry.entry.refId),
    };
    if (!entry.entry.isLogged && (current.isUncostable || !available)) {
      throw LogStateUnavailable(
        available
            ? 'This planned serving is no longer available. Open the food '
                  'to see its current servings.'
            : 'This ${entry.entry.refType.name} is no longer in your library '
                  'and cannot be logged.',
      );
    }
    final PlanRepository plans = feedback.repository;
    if (entry.entry.isLogged) {
      return plans.changeLogState(
        expected: entry.entry,
        logged: false,
        scope: feedback.scope,
      );
    } else {
      final Food? currentFood = entry.entry.refType == PlanRefType.food
          ? foods[entry.entry.refId]
          : null;
      final Recipe? currentRecipe = entry.entry.refType == PlanRefType.recipe
          ? recipes[entry.entry.refId]
          : null;
      final ServingOption? serving = currentFood == null
          ? null
          : EntryResolver.servingForEntry(
              currentFood,
              entry.entry.servingOptionId,
            );
      // Plan-only entries retain a serving count, not the raw input from
      // their earlier review. Record what this tap can establish now.
      final LoggedPortion? portion = LoggedPortion.tryCapture(
        amount: entry.entry.servings,
        unit: serving == null ? null : PortionUnit.serving(serving),
        servings: entry.entry.servings,
        standard: serving,
      );
      final bool approximate = currentRecipe != null
          ? MacroCalculator.forRecipe(
              currentRecipe,
              foods: foods,
            ).usesApproximatePackageNutrition
          : entry.entry.servingOptionId != null &&
                currentFood?.activePackageServing?.id ==
                    entry.entry.servingOptionId &&
                (currentFood?.packageNutrition?.isApproximate ?? false);
      return plans.changeLogState(
        expected: entry.entry,
        logged: true,
        scope: feedback.scope,
        liveMacros: current.perServing,
        // Beside the macros, from the same resolve. Reading coverage back off
        // `perServing` answers "complete" for a partial recipe, because a
        // total is non-null the moment *any* ingredient states the nutrient —
        // and this is the commonest gesture in the app to freeze that on
        // (spec §5.6).
        liveCoverage: current.liveCoverage,
        label: current.label,
        loggedPortion: portion,
        usesApproximatePackage: approximate,
      );
    }
  }

  Future<void> _remove(WidgetRef ref) async {
    await ref.read(planRepositoryProvider).removeEntry(entry.entry.id);
    ref.invalidate(dayEntriesProvider);
  }

  /// The menu's Remove, with the same Undo the swipe has (review N04).
  ///
  /// There are three ways to take a meal off a day — swipe it, this menu,
  /// and Remove inside the portion editor — and only the swipe could be
  /// taken back. Which route somebody happened to use is not a decision
  /// about how much they meant it.
  Future<void> _removeWithUndo(BuildContext context, WidgetRef ref) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    await _remove(ref);
    showUndoSnackBar(
      messenger,
      message: 'Removed $_label.',
      onUndo: () => _restore(ref),
    );
  }

  /// Puts back what a swipe took away — the same row, not a copy of it.
  ///
  /// The delete is real rather than a flag, but the entry keeps its identity
  /// through it: the same id, portion, slot, frozen numbers, and the moment it
  /// was actually eaten. Undo has to give back what was there, and a fresh
  /// planned copy is not that.
  Future<void> _restore(WidgetRef ref) async {
    // `restore`, not `add`. A logged entry's snapshot is already multiplied by
    // the portion, and `add` takes a per-serving figure and scales it — so
    // this route put back two servings of a 100 kcal meal as 400 kcal, and
    // half a serving as 25 (spec §4).
    await ref.read(planRepositoryProvider).restore(entry.entry);
    ref.invalidate(dayEntriesProvider);
  }

  Future<void> _showOptions(BuildContext context, WidgetRef ref) async {
    final _EntryAction? choice = await showModalBottomSheet<_EntryAction>(
      context: context,
      backgroundColor: context.colors.surface,
      // Scrollable, and constrained to most of the screen rather than all of
      // it. At three times the text on a small phone this sheet is 545 points
      // taller than the screen, and both of the things it exists to offer are
      // off the bottom — so a long-pressed meal cannot be edited or removed
      // at all (spec §6.3).
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      ),
      builder: (BuildContext context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(HearthSpacing.lg),
              child: Text(_label, style: context.text.sectionHeader),
            ),
            if (entry.entry.isLogged)
              ListTile(
                leading: Icon(
                  Icons.receipt_long_outlined,
                  color: context.colors.textSecondary,
                ),
                title: Text('View logged details', style: context.text.body),
                onTap: () =>
                    Navigator.of(context).pop(_EntryAction.loggedDetails),
              ),
            ListTile(
              leading: Icon(Icons.tune, color: context.colors.textSecondary),
              title: Text('Edit portion', style: context.text.body),
              onTap: () => Navigator.of(context).pop(_EntryAction.editPortion),
            ),
            // Correcting the day a meal is filed under used to mean deleting
            // it and logging it again — which freezes today's definition of
            // the food over what was actually eaten (review N02).
            ListTile(
              leading: Icon(
                Icons.swap_horiz,
                color: context.colors.textSecondary,
              ),
              title: Text(
                'Move to another day or meal…',
                style: context.text.body,
              ),
              subtitle: entry.entry.isLogged
                  ? Text(
                      'Keeps what it was worth when you ate it',
                      style: context.text.metadata.copyWith(
                        color: context.colors.textMuted,
                      ),
                    )
                  : null,
              onTap: () => Navigator.of(context).pop(_EntryAction.move),
            ),
            // Named for what it does. "Copy" would leave open whether the
            // second one has been eaten, and it has not: a snapshot freezes
            // when a meal is logged and at no other time, so this plans one.
            ListTile(
              leading: Icon(
                Icons.event_repeat,
                color: context.colors.textSecondary,
              ),
              title: Text('Plan this again…', style: context.text.body),
              subtitle: Text(
                "Uses the food's nutrition as it stands then",
                style: context.text.metadata.copyWith(
                  color: context.colors.textMuted,
                ),
              ),
              onTap: () => Navigator.of(context).pop(_EntryAction.planAgain),
            ),
            ListTile(
              leading: Icon(Icons.delete_outline, color: context.colors.error),
              title: Text('Remove from this day', style: context.text.body),
              onTap: () => Navigator.of(context).pop(_EntryAction.remove),
            ),
            const SizedBox(height: HearthSpacing.sm),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;

    switch (choice) {
      case _EntryAction.loggedDetails:
        await _showLoggedDetails(context);
      case _EntryAction.editPortion:
        await showLogSheet(
          context,
          date: date,
          slot: entry.entry.slot,
          existing: entry,
        );
      case _EntryAction.move:
        await _move(context, ref);
      case _EntryAction.planAgain:
        await _planAgain(context, ref);
      case _EntryAction.remove:
        await _removeWithUndo(context, ref);
    }
  }

  Future<void> _showLoggedDetails(BuildContext context) async {
    final LoggedDetailsAction? action = await showLoggedDetailsSheet(
      context,
      entry: entry.entry,
      sourceAvailable: _sourceAvailable,
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case LoggedDetailsAction.editPortion:
        await showLogSheet(
          context,
          date: date,
          slot: entry.entry.slot,
          existing: entry,
        );
      case LoggedDetailsAction.viewCurrent:
        _openSource(context);
    }
  }

  /// Files this meal under another day or slot, as the same record.
  Future<void> _move(BuildContext context, WidgetRef ref) async {
    final MealDestination? to = await showMealDestination(
      context,
      title: 'Move $_label',
      actionLabel: 'Move it',
      slot: entry.entry.slot,
    );
    if (to == null) return;
    await ref
        .read(planRepositoryProvider)
        .move(entry.entry, date: to.date, slot: to.slot);
    ref.invalidate(dayEntriesProvider);
    if (!context.mounted) return;
    _say(context, 'Moved to ${_whenAndWhere(to)}.');
  }

  /// Plans the same food or recipe, at the same portion, for another day.
  Future<void> _planAgain(BuildContext context, WidgetRef ref) async {
    final MealDestination? to = await showMealDestination(
      context,
      title: 'Plan $_label again',
      actionLabel: 'Plan it',
      slot: entry.entry.slot,
    );
    if (to == null) return;
    await ref
        .read(planRepositoryProvider)
        .copyAsPlanned(entry.entry, date: to.date, slot: to.slot);
    ref.invalidate(dayEntriesProvider);
    if (!context.mounted) return;
    _say(context, 'Planned for ${_whenAndWhere(to)}.');
  }

  /// Says what happened, because it happened somewhere else.
  ///
  /// Both of these put their result on a *different* day, so the screen the
  /// user is looking at is either unchanged — the copy — or has quietly lost
  /// a row, with no statement of where it went. `_copyDay` already answers
  /// the same question the same way.
  void _say(BuildContext context, String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  String _whenAndWhere(MealDestination to) =>
      '${to.slot.label.toLowerCase()} on ${shortDate(to.date)}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final HearthColors colors = context.colors;
    final HearthTextStyles text = context.text;
    final bool logged = entry.entry.isLogged;
    final LogStateFeedback feedback = LogStateFeedback(
      context,
      entryId: entry.entry.id,
    );
    final bool reflow = A11y.scaleOf(context) > A11y.reflowThreshold;
    final bool showCook =
        !logged &&
        entry.entry.refType == PlanRefType.recipe &&
        _sourceAvailable &&
        !recipe!.isEatenOut;
    final String calories = entry.isSavedNutritionMissing
        ? 'Saved nutrition unavailable'
        : !entry.hasKnownNutrition
        ? 'Nutrition unavailable'
        : entry.hasNutritionGap
        ? '${entry.contribution.kcal.round()} kcal known'
        : '${entry.contribution.kcal.round()} kcal';

    // The one-tap log on a planned meal, which is the control board
    // A2 puts on the dinner row. Outlined rather than filled: the
    // filled thing on this screen is "+ Log food", and two clay
    // buttons would be two primaries.
    //
    // Built once because it is drawn in two places — beside the meal
    // where there is room, and in the wrapped row below it where there
    // is not. Conditioning it on the row alone left a reflowed planned
    // meal with no way to log it at all.
    //
    // The name lives on the button's own node, via semanticsLabel, and
    // not on a MergeSemantics above it: merging moves the label to the
    // wrapper and leaves the control itself unnamed to anything that
    // asks the button for its semantics.
    final Widget logButton = Tooltip(
      message: 'Log $_label',
      child: OutlinedButton(
        key: ValueKey<String>('meal-log-${entry.entry.id}'),
        onPressed: () => feedback.run(() => _toggleLogged(feedback)),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, HearthTouch.androidTarget),
        ),
        child: Text('Log', semanticsLabel: 'Log $_label'),
      ),
    );

    Widget options() => IconButton(
      icon: const Icon(Icons.more_vert, size: 20),
      // Keep the established tooltip, with its own semantics outside Open.
      tooltip: 'Edit $_label',
      constraints: const BoxConstraints(
        minWidth: HearthTouch.minTarget,
        minHeight: HearthTouch.minTarget,
      ),
      onPressed: () => _showOptions(context, ref),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: HearthSpacing.sm),
      child: SwipeToDelete(
        name: _label,
        onDelete: () => _remove(ref),
        onRestore: () => _restore(ref),
        // A row on the page, not a card on it. Board A2 draws the
        // meals as flat lines separated by rules; four bordered cards
        // one under another were four boxes to look past on the screen
        // whose job is to show what you ate.
        child: Material(
          color: colors.background,
          child: Container(
            decoration: BoxDecoration(
              border: isLastInSection
                  ? null
                  : Border(bottom: BorderSide(color: colors.outline)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Semantics(
                        key: ValueKey<String>('meal-open-${entry.entry.id}'),
                        container: true,
                        button: true,
                        label:
                            'Open ${_sourceKind.toLowerCase()} $_label. '
                            '$_detail. $calories.$_spokenWarning',
                        hint: 'Shows current library details',
                        onTap: () => _openSource(context),
                        onLongPress: () => _showOptions(context, ref),
                        excludeSemantics: true,
                        child: InkWell(
                          onTap: () => _openSource(context),
                          onLongPress: () => _showOptions(context, ref),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: HearthTouch.kitchenTarget,
                            ),
                            child: Padding(
                              // Off A2's rules: 12 from the rule above to
                              // the dish, 16 from the state line to the
                              // rule below, and the text 8 inside the page
                              // gutter the rule itself spans.
                              padding: const EdgeInsets.only(
                                left: HearthSpacing.sm,
                                right: HearthSpacing.sm,
                                top: HearthSpacing.md,
                                bottom: HearthSpacing.lg,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  // The dish in the serif, as A2 draws
                                  // it: on this screen the meal is the
                                  // subject of its row.
                                  // Two lines of the dish, and an
                                  // ellipsis after that. A packaged
                                  // food's full name — "Kirkland
                                  // Signature Organic Roasted Chicken
                                  // Breast Strips" — runs to three
                                  // lines of serif at 390 points, which
                                  // made its row 173 points against a
                                  // short name's 121, and four of those
                                  // in one slot is more than a screen
                                  // for one meal.
                                  //
                                  // Nothing is actually lost: the whole
                                  // name is in this row's spoken label
                                  // a few lines above, and behind Open.
                                  // And the cap grows with the text
                                  // rather than staying put, because
                                  // §6.3 asks for dynamic type honoured
                                  // — at the reflow size the name gets
                                  // four lines, not the same two.
                                  Text(
                                    _label,
                                    style: text.listTitle,
                                    maxLines: reflow ? 4 : 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: HearthSpacing.xs),
                                  // The state and the calories on one
                                  // line — "Logged · 240 kcal".
                                  //
                                  // They had a line each, which cost
                                  // every row a line whether or not its
                                  // name was long. A `Wrap` and not a
                                  // `Row`: at enlarged text the figure
                                  // drops under the word instead of
                                  // overflowing, so the line back is
                                  // paid only where the width genuinely
                                  // demands it.
                                  Wrap(
                                    spacing: HearthSpacing.sm,
                                    runSpacing: HearthSpacing.xxs,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: <Widget>[
                                      // What state the meal is in, in a
                                      // word. Board A2 prints "Logged"
                                      // with a check and "Planned"
                                      // plain, under the dish — the
                                      // circle this replaced was a 60pt
                                      // target on the left of every row
                                      // saying the same thing in a
                                      // shape.
                                      //
                                      // Logged is pressable, and that
                                      // is not decoration: unlogging
                                      // has no other door. It keeps its
                                      // own button node and its own
                                      // target here; sharing a line
                                      // changes where it sits and
                                      // nothing else about it.
                                      if (logged)
                                        _LoggedMark(
                                          buttonKey: ValueKey<String>(
                                            'meal-log-${entry.entry.id}',
                                          ),
                                          label: _label,
                                          onPressed: () => feedback.run(
                                            () => _toggleLogged(feedback),
                                          ),
                                        )
                                      else
                                        Text(
                                          'Planned',
                                          // Italic, as A2 draws it: the
                                          // one word on this screen
                                          // describing a meal that has
                                          // not happened yet.
                                          style: text.label.copyWith(
                                            color: colors.textMuted,
                                            fontStyle: FontStyle.italic,
                                            fontWeight: FontWeight.w400,
                                          ),
                                        ),
                                      // The calories, and not the
                                      // portion. A2 draws neither, but
                                      // a slot holds more than one
                                      // thing — oatmeal and a banana,
                                      // each logged on its own row —
                                      // and the figure that decides
                                      // whether this app replaces
                                      // MacrosFirst has to be readable
                                      // per row, not only summed at the
                                      // top. The portion is in the
                                      // row's spoken label and behind
                                      // Open.
                                      Text(
                                        calories,
                                        style: text.metadata.copyWith(
                                          color: colors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  // What the portion line used to carry
                                  // besides the portion. A2 has no line
                                  // here and neither has this row now,
                                  // until the row has something wrong
                                  // with it — a food that left the
                                  // library, a serving that no longer
                                  // exists — and then it says so where
                                  // it can be read, not only where it
                                  // can be heard.
                                  if (_warning != null) ...<Widget>[
                                    const SizedBox(height: HearthSpacing.xxs),
                                    Text(
                                      _warning!,
                                      style: text.metadata.copyWith(
                                        color: colors.textMuted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // The one-tap log on a planned meal, which is the
                    // control board A2 puts on the dinner row.
                    // Outlined rather than filled: the filled thing on
                    // this screen is "+ Log food", and two clay
                    // buttons would be two primaries.
                    // The same widget the reflowed row below draws, so
                    // the two layouts cannot drift apart: one control
                    // in two places, never two controls.
                    if (!logged && !reflow)
                      Padding(
                        padding: const EdgeInsets.only(top: HearthSpacing.md),
                        child: logButton,
                      ),
                    if (!reflow)
                      Padding(
                        padding: const EdgeInsets.only(
                          top: HearthSpacing.sm,
                          right: HearthSpacing.xs,
                        ),
                        child: options(),
                      ),
                  ],
                ),
                // Cook is below the meal, so enlarged text never has to fit
                // four actions across one row. Options reflows here too.
                if (showCook || reflow)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      HearthSpacing.md,
                      0,
                      HearthSpacing.md,
                      HearthSpacing.xs,
                    ),
                    child: Wrap(
                      spacing: HearthSpacing.md,
                      runSpacing: HearthSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        // Only where the row above could not hold it,
                        // or it would be drawn twice.
                        if (!logged && reflow) logButton,
                        if (showCook) ...<Widget>[
                          TextButton.icon(
                            key: ValueKey<String>(
                              'meal-cook-${entry.entry.id}',
                            ),
                            onPressed: () => _cook(context, ref),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(
                                HearthTouch.minTarget,
                                HearthTouch.minTarget,
                              ),
                            ),
                            icon: const Icon(Icons.soup_kitchen_outlined),
                            label: Text(
                              'Cook',
                              semanticsLabel: 'Cook $_label, full recipe',
                            ),
                          ),
                          Text(
                            // "The full recipe, 6 servings" — the yield is
                            // what "full recipe" *means* here, so it reads
                            // as one statement rather than two items the
                            // dot joined.
                            'The full recipe, ${_portion(recipe!.servings)}',
                            style: text.metadata.copyWith(
                              color: colors.textMuted,
                            ),
                          ),
                        ],
                        if (reflow) options(),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// What is wrong with this row, if anything.
  ///
  /// Both of these are states the user has to be able to see: a logged
  /// meal keeps its frozen numbers for ever, so nothing about the row
  /// itself reveals that the thing it points at has gone.
  String? get _warning {
    if (!_sourceAvailable) return 'Source no longer in your library';
    if (entry.isUncostable) return 'Serving no longer available';
    return null;
  }

  /// What this row is, as a sentence, for the row's spoken label.
  ///
  /// This was `'$_sourceKind · $status · $portion'` with a warning dotted
  /// on the end — up to five parts joined by centred dots (review N10).
  /// On screen the row never showed that: the portion, the calories and
  /// [_warning] are separate lines. The chain only ever existed in the
  /// semantics label, where a centred dot is read as nothing at all, so
  /// a screen-reader user heard "Recipe planned 2 servings serving no
  /// longer available" — a run-on, while a sighted reader got structure.
  /// The same asymmetry N03 found between `≈` and "about".
  ///
  /// So: English. The warning is a sentence of its own, because on screen
  /// it is a line of its own, and [_spokenWarning] is where the label
  /// adds it.
  String get _detail {
    final MacroSnapshot? snapshot = entry.entry.isLogged
        ? entry.entry.macroSnapshot
        : null;
    final String portion = snapshot == null
        ? _portion(entry.entry.servings)
        : loggedPortionLabel(snapshot);
    final String status = entry.entry.isLogged ? 'Logged' : 'Planned';
    return '$status ${_sourceKind.toLowerCase()}, $portion';
  }

  /// [_warning] as its own sentence, or nothing. Empty rather than null so
  /// a label can interpolate it without a conditional.
  String get _spokenWarning => _warning == null ? '' : ' $_warning!.';

  static String _portion(double servings) {
    final String amount = servings == servings.roundToDouble()
        ? servings.round().toString()
        : servings.toString();
    return servings == 1 ? '1 serving' : '$amount servings';
  }
}

/// What a long press offers.
enum _EntryAction { loggedDetails, editPortion, move, planAgain, remove }

/// "Logged", with the check board A2 draws beside it.
///
/// A button, because unlogging has nowhere else to go: the circle this
/// replaced was the only control that could undo a log, and A2's own
/// rows never need to. The word carries the state and the check
/// repeats it, so the meaning is never in the colour alone (§6.3).
class _LoggedMark extends StatelessWidget {
  const _LoggedMark({
    required this.label,
    required this.onPressed,
    required this.buttonKey,
  });

  final String label;
  final VoidCallback onPressed;

  /// On the button itself, not on this wrapper: everything that
  /// reaches for the toggle wants the control, not the box round it.
  final Key buttonKey;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Semantics(
      button: true,
      label: 'Unlog $label',
      onTap: onPressed,
      excludeSemantics: true,
      // A button of the same kind as the "Log" on a planned meal,
      // because it is the same control: everything that reaches for
      // the toggle asks one widget for one callback, whichever state
      // the meal is in.
      child: Tooltip(
        message: 'Unlog $label',
        child: TextButton.icon(
          key: buttonKey,
          onPressed: onPressed,
          style: TextButton.styleFrom(
            foregroundColor: colors.accent,
            minimumSize: const Size(0, HearthTouch.minTarget),
            // No left inset: A2 lines the check up with the dish's own
            // left edge, and a button's default padding set it in.
            padding: const EdgeInsets.only(right: HearthSpacing.xs),
            alignment: Alignment.centerLeft,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          // 15 and a 19pt check, off A2: the state of the meal reads
          // at the same weight as the slot above it, not as a caption.
          icon: const Icon(Icons.check, size: 19),
          label: Text('Logged', style: context.text.label),
        ),
      ),
    );
  }
}
