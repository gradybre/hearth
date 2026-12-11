import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../domain/models/food.dart';
import '../../domain/models/recipe.dart';
import '../../domain/parsing/amount_parser.dart';
import '../../domain/planning/day_format.dart';
import '../../domain/planning/meal_plan.dart';
import '../../domain/planning/week.dart';
import 'log_sheet.dart';
import 'meal_source_actions.dart';

/// A person's week of meals, as board C2 draws it.
///
/// Seven rows separated by rules, each one a date in its own gutter and
/// that day's dinner beside it — not seven bordered cards. Today's row
/// is the warm one, and says so in a word as well as in a colour (§6.3).
///
/// Dinner leads, because that is the meal a week is planned around.
/// "View other meals" at the foot opens the rest on every row at once:
/// it was a disclosure on each of the seven, which meant seven taps to
/// answer one question about the week.
///
/// These rows never change a meal's logged state or its saved portion.
class WeekMealsView extends StatefulWidget {
  const WeekMealsView({
    required this.days,
    required this.entries,
    required this.recipes,
    required this.foods,
    super.key,
  });

  final List<DateTime> days;
  final Map<DateTime, List<MealPlanEntry>> entries;
  final Map<String, Recipe> recipes;
  final Map<String, Food> foods;

  @override
  State<WeekMealsView> createState() => _WeekMealsViewState();
}

class _WeekMealsViewState extends State<WeekMealsView> {
  bool _otherMeals = false;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final int others = widget.entries.values
        .expand((List<MealPlanEntry> day) => day)
        .where((MealPlanEntry e) => e.slot != MealSlot.dinner)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final DateTime date in widget.days)
          _MealDay(
            key: ValueKey<String>('week-meals-day-${_dateKey(date)}'),
            date: date,
            entries: widget.entries[date] ?? const <MealPlanEntry>[],
            recipes: widget.recipes,
            foods: widget.foods,
            showOtherMeals: _otherMeals,
          ),
        // One link for the week, where C2 draws it. The count is on it
        // because "View other meals" over a week with none of them is a
        // door into an empty room.
        Align(
          alignment: Alignment.centerLeft,
          child: Semantics(
            expanded: _otherMeals,
            button: true,
            label: _otherMeals
                ? 'Dinners only'
                : 'View other meals, $others on this week',
            onTap: () => setState(() => _otherMeals = !_otherMeals),
            excludeSemantics: true,
            child: InkWell(
              key: const ValueKey<String>('week-other-meals'),
              onTap: () => setState(() => _otherMeals = !_otherMeals),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: HearthTouch.minTarget,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: HearthSpacing.sm,
                  ),
                  // A wrap, so the mark drops under the words rather
                  // than off the side of a 320-point phone at three
                  // times the text (§6.3).
                  child: Wrap(
                    spacing: HearthSpacing.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Text(
                        _otherMeals
                            ? 'Dinners only'
                            : 'View other meals ($others)',
                        style: context.text.body.copyWith(
                          color: colors.accent,
                          decoration: TextDecoration.underline,
                          decorationColor: colors.accent,
                        ),
                      ),
                      Icon(
                        _otherMeals ? Icons.expand_less : Icons.chevron_right,
                        size: 20,
                        color: colors.accent,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

String _dateKey(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

String _fullDate(DateTime date) =>
    '${weekdayName(date)}, ${monthName(date)} ${date.day}, ${date.year}';

class _MealDay extends ConsumerStatefulWidget {
  const _MealDay({
    required this.date,
    required this.entries,
    required this.recipes,
    required this.foods,
    required this.showOtherMeals,
    super.key,
  });

  final DateTime date;
  final List<MealPlanEntry> entries;
  final Map<String, Recipe> recipes;
  final Map<String, Food> foods;

  /// Set for the whole week at once, from the one link at its foot.
  final bool showOtherMeals;

  @override
  ConsumerState<_MealDay> createState() => _MealDayState();
}

class _MealDayState extends ConsumerState<_MealDay> {
  List<MealPlanEntry> _in(MealSlot slot) => widget.entries
      .where((MealPlanEntry entry) => entry.slot == slot)
      .toList();

  void _openDay() {
    ref.read(selectedDateProvider.notifier).select(widget.date);
    ref.read(planViewProvider.notifier).show(PlanView.day);
  }

  /// The way to put something in an empty slot.
  ///
  /// Outlined and named with the meal, which is how C2 draws the empty
  /// Saturday: "+ Plan dinner" rather than a line saying there is no
  /// dinner yet and a quieter button under it saying to add one.
  Widget _add(MealSlot slot) => Align(
    alignment: Alignment.centerLeft,
    child: OutlinedButton.icon(
      key: ValueKey<String>('week-add-${_dateKey(widget.date)}-${slot.name}'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, HearthTouch.androidTarget),
      ),
      onPressed: () => showLogSheet(context, date: widget.date, slot: slot),
      icon: const Icon(Icons.add, size: 20),
      label: Text(
        'Plan ${slot.label.toLowerCase()}',
        semanticsLabel:
            'Plan ${slot.label.toLowerCase()} on ${_fullDate(widget.date)}',
      ),
    ),
  );

  /// What a slot has, or the way to give it something.
  ///
  /// An empty slot is the add control itself, as C2 draws the empty
  /// Saturday. A slot that already has something keeps its add only
  /// while the week is opened up — C2's resting week is a column of
  /// dinners to read down, and a row of buttons under each of them is
  /// the thing that column is for not having. Adding a second dinner
  /// is still here, one tap behind "View other meals", and the row's
  /// own date opens the day where everything is editable.
  Widget _meals(MealSlot slot) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      if (_in(slot).isEmpty)
        _add(slot)
      else ...<Widget>[
        for (final MealPlanEntry entry in _in(slot))
          _Meal(
            entry: entry,
            recipe: widget.recipes[entry.refId],
            food: widget.foods[entry.refId],
          ),
        if (widget.showOtherMeals) _add(slot),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final DateTime today = dayKey(DateTime.now());
    final bool isToday = isSameDay(widget.date, today);
    // Past this the date cannot sit beside the food. "26" at C2's size
    // is 135 points at three times the setting, and a gutter that wide
    // left 165 points of dish hanging off the right of a 320-point
    // phone. Above it the date is a line of its own over the row
    // (§6.3: the layout gives way, the words do not).
    final bool stack =
        MediaQuery.textScalerOf(context).scale(16) > 20 ||
        MediaQuery.sizeOf(context).width < 372;
    final Widget food = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _meals(MealSlot.dinner),
        if (widget.showOtherMeals)
          // Derived, never listed. A literal here is how a slot goes missing
          // from the week while the count above still promises it — the
          // count is already "everything that is not dinner", and these two
          // have to mean the same thing.
          for (final MealSlot slot in MealSlot.values.where(
            (MealSlot slot) => slot != MealSlot.dinner,
          )) ...<Widget>[
            const SizedBox(height: HearthSpacing.sm),
            Text(
              slot.label,
              style: context.text.label.copyWith(color: colors.accent),
            ),
            _meals(slot),
          ],
      ],
    );
    return Container(
      decoration: BoxDecoration(
        // Today's row is the warm one. The word under the date says so
        // too, because a colour on its own is never the signal (§6.3).
        color: isToday ? colors.highlightSurface : null,
        border: Border(bottom: BorderSide(color: colors.outline)),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: HearthSpacing.sm,
        // Tighter once the date is a line of its own above the food
        // rather than a column beside it: the row is a line taller
        // there, and the week's first dinner has to stay above the
        // fold on a 320-point phone at three times the text.
        vertical: stack ? HearthSpacing.xs : HearthSpacing.md,
      ),
      child: stack
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _DateGutter(
                  date: widget.date,
                  isToday: isToday,
                  onTap: _openDay,
                  inline: true,
                ),
                const SizedBox(height: HearthSpacing.xs),
                food,
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _DateGutter(
                  date: widget.date,
                  isToday: isToday,
                  onTap: _openDay,
                ),
                // The hairline C2 draws between the date and the food.
                Container(
                  width: 1,
                  constraints: const BoxConstraints(minHeight: 56),
                  margin: const EdgeInsets.only(right: HearthSpacing.md),
                  color: colors.outline,
                ),
                Expanded(child: food),
              ],
            ),
    );
  }
}

/// The date, in its own column at the head of the row (board C2).
///
/// Three letters for the weekday and the day number under it, large
/// enough to read the week down at a glance. It opens the day, which is
/// the one thing a date in a list of days should do.
class _DateGutter extends StatelessWidget {
  const _DateGutter({
    required this.date,
    required this.isToday,
    required this.onTap,
    this.inline = false,
  });

  final DateTime date;
  final bool isToday;
  final VoidCallback onTap;

  /// One line above the food rather than a column beside it, for the
  /// widths and text sizes where C2's gutter does not fit.
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final Color tone = isToday ? colors.accent : colors.textSecondary;
    return Semantics(
      button: true,
      label: 'Open ${_fullDate(date)}${isToday ? ', today' : ''}',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey<String>('week-open-day-${_dateKey(date)}'),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: 64,
            minHeight: HearthTouch.minTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.only(right: HearthSpacing.sm),
            child: inline
                ? Wrap(
                    spacing: HearthSpacing.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Text(
                        '${shortWeekdayName(date).toUpperCase()} ${date.day}',
                        // The label size, not C2's day-number size:
                        // three times 23 wraps "MON 28" over two lines
                        // and takes the dinner under it off the screen.
                        style: context.text.label.copyWith(
                          color: tone,
                          letterSpacing: 0.8,
                        ),
                      ),
                      if (isToday)
                        Text(
                          'Today',
                          style: context.text.label.copyWith(
                            color: colors.accent,
                          ),
                        ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        shortWeekdayName(date).toUpperCase(),
                        style: context.text.label.copyWith(
                          color: tone,
                          letterSpacing: 0.8,
                        ),
                      ),
                      Text(
                        '${date.day}',
                        style: context.text.screenTitle.copyWith(color: tone),
                      ),
                      if (isToday)
                        Text(
                          'Today',
                          style: context.text.label.copyWith(
                            color: colors.accent,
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

class _Meal extends ConsumerWidget {
  const _Meal({required this.entry, this.recipe, this.food});

  final MealPlanEntry entry;
  final Recipe? recipe;
  final Food? food;

  bool get _available => entry.refType == PlanRefType.recipe
      ? recipe != null && !recipe!.isDeleted
      : food != null && !food!.isDeleted;

  String get _label {
    final String? saved = entry.macroSnapshot?.label;
    if (entry.isLogged && saved != null && saved.isNotEmpty) return saved;
    return entry.refType == PlanRefType.recipe
        ? recipe?.title ?? 'Unavailable recipe'
        : food?.name ?? 'Unavailable food';
  }

  String get _kind => entry.refType == PlanRefType.food
      ? 'Food'
      : recipe?.isEatenOut == true
      ? 'Restaurant meal'
      : 'Recipe';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool cook =
        !entry.isLogged &&
        entry.refType == PlanRefType.recipe &&
        _available &&
        !recipe!.isEatenOut &&
        recipe!.allSteps.isNotEmpty;
    final bool missingServing =
        entry.refType == PlanRefType.food &&
        _available &&
        entry.servingOptionId != null &&
        !food!.servingOptions.any(
          (ServingOption serving) => serving.id == entry.servingOptionId,
        );
    final bool missingSnapshot = entry.isLogged && entry.macroSnapshot == null;
    return Padding(
      padding: const EdgeInsets.only(bottom: HearthSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            button: _available,
            label:
                '${_available ? 'Open ${_kind.toLowerCase()} ' : ''}$_label. ${entry.slot.label}. ${entry.isLogged ? 'Logged' : 'Planned'}.'
                '${missingSnapshot ? ' Saved nutrition unavailable.' : ''}',
            hint: _available ? 'Shows current library details' : null,
            onTap: _available ? () => openMealSource(context, entry) : null,
            child: ExcludeSemantics(
              child: InkWell(
                key: ValueKey<String>('week-meal-open-${entry.id}'),
                onTap: _available ? () => openMealSource(context, entry) : null,
                borderRadius: BorderRadius.circular(HearthRadius.sm),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: HearthTouch.androidTarget,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: HearthSpacing.sm,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        // The dish in the serif, as C2 draws it: on
                        // this screen the meal is what the row is
                        // about and the date beside it is the index.
                        Text(_label, style: context.text.listTitle),
                        const SizedBox(height: HearthSpacing.xxs),
                        Text(
                          // "Dinner · Logged", C2's two words. The kind
                          // of source went with the card: a recipe and
                          // a food read the same here, and the row's
                          // spoken label still names it.
                          '${entry.slot.label} · '
                          '${entry.isLogged ? 'Logged' : 'Planned'}',
                          style: context.text.body.copyWith(
                            color: context.colors.textMuted,
                          ),
                        ),
                        if (missingSnapshot)
                          Text(
                            'Saved nutrition unavailable',
                            style: context.text.metadata.copyWith(
                              color: context.colors.textMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (!_available)
            Text(
              '${entry.refType == PlanRefType.recipe ? 'Recipe' : 'Food'} no longer available in the library.',
              style: context.text.metadata.copyWith(
                color: context.colors.textMuted,
              ),
            ),
          if (missingServing)
            Text(
              'The selected serving is no longer available. Open for current food details.',
              style: context.text.metadata.copyWith(
                color: context.colors.textMuted,
              ),
            ),
          if (cook)
            Wrap(
              spacing: HearthSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                TextButton.icon(
                  key: ValueKey<String>('week-meal-cook-${entry.id}'),
                  onPressed: () => cookMealSource(context, ref, entry),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(
                      HearthTouch.androidTarget,
                      HearthTouch.androidTarget,
                    ),
                  ),
                  icon: const Icon(Icons.soup_kitchen_outlined, size: 20),
                  label: Text(
                    'Cook',
                    semanticsLabel: 'Cook $_label, full recipe',
                  ),
                ),
                Text(
                  // One statement, not two joined by a dot: the yield is
                  // what "the full recipe" means here.
                  'The full recipe, ${writeAmount(recipe!.servings)} '
                  '${recipe!.servings == 1 ? 'serving' : 'servings'}',
                  style: context.text.metadata.copyWith(
                    color: context.colors.textMuted,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
