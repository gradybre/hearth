import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/theme/hearth_typography.dart';
import '../../app/widgets/fact_pair.dart';
import '../../app/widgets/identity_line.dart';
import '../../app/widgets/undo_snackbar.dart';
import '../../data/local/pinned_food_store.dart';
import '../../data/local/preference_store.dart';
import '../../data/repositories/plan_repository.dart';
import '../../domain/foods/eatable_foods.dart';
import '../../domain/foods/food_query.dart';
import '../../domain/foods/usual_order_projection.dart';
import '../../domain/format/nutrition_qualification.dart';
import '../../domain/models/food.dart';
import '../../domain/models/macros.dart';
import '../../domain/models/recipe.dart';
import '../../domain/parsing/amount_parser.dart';
import '../../domain/planning/cooked_batch.dart';
import '../../domain/planning/day_format.dart';
import '../../domain/planning/day_picker_range.dart';
import '../../domain/planning/logged_portion.dart';
import '../../domain/planning/meal_plan.dart';
import '../../domain/planning/nutrient_coverage.dart';
import '../../domain/planning/portion_unit.dart';
import '../../domain/planning/recent_log.dart';
import '../../domain/planning/week.dart';
import '../../domain/recipes/macro_calculator.dart';
import '../foods/add_food_sheet.dart';
import '../foods/external_food_results.dart';
import '../foods/food_search_controller.dart';
import 'day_picker_sheet.dart';
import 'entry_resolver.dart';
import 'logging_intent.dart';

/// The macro summary under a portion.
///
/// `known` and `approximate` used to put `' (known)'` and `'about '` into
/// this string by hand — two facts this file spelled its own way, and three
/// other files spelled differently again (review N03). Both are caveats
/// now, and [Qualify] writes them.
String _nutritionBasis(
  String basis,
  Macros macros, {
  bool known = false,
  bool approximate = false,
}) {
  final Set<NutritionCaveat> caveats = <NutritionCaveat>{
    if (approximate) NutritionCaveat.approximatePackage,
    if (known) NutritionCaveat.partial,
  };
  // Each fact once. The caveats ride on the calorie figure, which is what
  // the macros are a breakdown of — saying "or more" four times would be
  // true and unreadable, which is the trap of moving a per-sentence
  // qualifier onto per-figure data.
  final String kcal = Qualify.phrase(
    QualifiedFigure(macros.kcal, caveats: caveats),
    digits: '${macros.kcal.round()}',
    unit: 'kcal',
  );
  return '$basis · $kcal '
      '· P ${macros.proteinG.round()} g · C ${macros.carbG.round()} g '
      '· F ${macros.fatG.round()} g';
}

/// Adds something to a slot, or confirms something already planned.
///
/// Logging speed is the success bar, so the default path is deliberately
/// short: pick a thing, tap Log. The portion stepper is right there for the
/// half-servings that come up in real life, but nothing has to be adjusted to
/// finish (spec §5.6).
///
/// [clock] makes the boundary between calendar days testable without a global
/// clock. The opening intent is fixed; relative date words may refresh.
Future<void> showLogSheet(
  BuildContext context, {
  required DateTime date,
  required MealSlot slot,
  ResolvedEntry? existing,
  DateTime Function()? clock,
  String? initialRecipeId,
  String? initialFoodId,
  LoggingIntent? initialIntent,
  bool savedOrder = false,
}) {
  if (existing != null &&
      (initialRecipeId != null ||
          initialFoodId != null ||
          initialIntent != null)) {
    throw ArgumentError('An existing meal cannot also preselect a new recipe.');
  }
  // One or the other. A sheet told to open on both would have to pick, and
  // whichever it picked would be the caller's bug rendered as a working
  // screen.
  if (initialRecipeId != null && initialFoodId != null) {
    throw ArgumentError('A sheet opens on one food or one recipe, not both.');
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext context) => _LogSheet(
      date: initialIntent?.date ?? date,
      slot: initialIntent?.slot ?? slot,
      existing: existing,
      clock: clock,
      initialRecipeId: initialRecipeId,
      initialFoodId: initialFoodId,
      initialIntent: initialIntent,
      savedOrder: savedOrder,
    ),
  );
}

/// How much of the screen the sheet takes when it opens on the confirm view.
///
/// The action has to be on screen when the sheet opens: logging speed is the
/// success bar and a drag before every meal is the opposite of it. A flat
/// half of the screen used to manage that by eight logical pixels on a
/// 390×844 phone, which is to say by luck — the action's label and its button
/// shared a line in Source Sans 3 and wrap in Inter, and one row appearing is
/// worth fifty pixels. On a 320×568 phone a half never managed it at all.
///
/// So it asks for the room the deepest ordinary confirm view needs — a
/// package food with a weight serving, a volume serving and an approximate
/// package note, on a day that is not today — and takes more of a small
/// screen to get it. It is an *opening* size, not a limit: both halves of
/// this sheet scroll, and it still drags to [_sheetMaxSize].
///
/// At large text sizes the view is far taller than any fraction of a phone,
/// and it scrolls then as it always has. `log_sheet_action_visible_test.dart`
/// is what holds this.
const double _confirmContentHeight = 470;
const double _sheetMinSize = 0.35;
const double _sheetMaxSize = 0.95;

double _confirmOpeningSize(double screenHeight) => math.min(
  _sheetMaxSize,
  math.max(0.62, _confirmContentHeight / screenHeight),
);

class _LogSheet extends ConsumerStatefulWidget {
  const _LogSheet({
    required this.date,
    required this.slot,
    this.existing,
    this.clock,
    this.initialRecipeId,
    this.initialFoodId,
    this.initialIntent,
    this.savedOrder = false,
  });

  final DateTime date;
  final MealSlot slot;
  final ResolvedEntry? existing;
  final DateTime Function()? clock;
  final String? initialRecipeId;

  /// A food the sheet should open already pointing at (spec §5.2, S01–S05).
  ///
  /// The symmetric twin of [initialRecipeId], and the thing that makes
  /// create-from-log finish: the food editor saves a new food and hands the
  /// id straight back here, so the portion is chosen in the meal it was
  /// created for rather than the person being returned to a library screen
  /// and left to find it again.
  final String? initialFoodId;
  final LoggingIntent? initialIntent;

  /// Whether the restaurant order this opens on was just saved (S30).
  ///
  /// Two acts, and the sheet says so: the reusable order is in the library
  /// whatever happens here, and leaving without logging keeps it there.
  final bool savedOrder;

  @override
  ConsumerState<_LogSheet> createState() => _LogSheetState();
}

class _LogSheetState extends ConsumerState<_LogSheet> {
  final TextEditingController _search = TextEditingController();
  final GlobalKey<_PortionStepperState> _portionField =
      GlobalKey<_PortionStepperState>();
  PlanRefType? _scope;
  bool _allRecents = false;

  /// Foods unpinned on this sheet, kept so the row can offer Undo in place.
  ///
  /// **Not a snackbar, deliberately.** This sheet is a modal route, so a
  /// snackbar shown from inside it draws *behind* the sheet and cannot be
  /// tapped — the sheet's own Remove already records that ("no undo on this
  /// route, because the restore behind Undo is wired to the swipe"). I wired
  /// an Undo snackbar here first and it was unreachable: the row vanished,
  /// the message sat under the sheet, and the only way back was to find the
  /// food and pin it again.
  ///
  /// So the row stays where it was and says what happened, with Undo on it.
  /// Held until the sheet closes rather than for a timed window: there is no
  /// hurry inside a sheet somebody is still using, and a row that vanishes
  /// mid-read is the thing being fixed.
  final Map<String, PinnedFood> _unpinned = <String, PinnedFood>{};

  /// What the finished batch weighed, when somebody weighed it (review N12).
  ///
  /// **Theirs, never derived.** Summing raw ingredient weights does not give
  /// a cooked yield: water leaves a braise and enters a risotto. So there is
  /// no default here and no prefill — null means nobody weighed the pot, and
  /// servings stay the way portions have always been entered.
  double? _batchGrams;

  /// How much of it they ate.
  double? _eatenGrams;

  /// Whether the weigh-the-batch fields are showing.
  ///
  /// Behind a disclosure because servings are the ordinary way in and N12
  /// says to keep them the default. Two weight fields in front of every
  /// recipe log would be two fields to skip past.
  bool _weighingBatch = false;

  /// The sheet showing every favorite instead of the recents.
  ///
  /// Board C1 puts "Favorites" at the foot of the sheet with a chevron,
  /// not four of them inline above the recents — four was however many
  /// fitted, and the rest were unreachable from here at all.
  bool _favoritesOnly = false;

  /// What the user is about to log: a recipe, a food, or the entry they opened.
  Recipe? _recipe;
  Food? _food;

  late double _servings = widget.existing?.entry.servings ?? 1;

  /// Which of the food's servings [_servings] counts (spec R12).
  ///
  /// Null is the ordinary state: a count of the food's first serving, which
  /// is what the stored column has always meant. It is only ever set from a
  /// package-derived amount, where the count and the row it counts are one
  /// answer — storing the count alone is what made a planned 30 oz reopen
  /// at twice its calories.
  late String? _servingOptionId = widget.existing?.entry.servingOptionId;

  /// Which unit the portion is being *entered* in (spec §5.6): one of the
  /// food's own servings, or a raw gram/ounce amount.
  ///
  /// Only that. `_servings`, and the `servings` column behind it, have always
  /// meant multiples of the food's default serving — `EntryResolver` rebuilds
  /// from `defaultServing` — so storing a count in any other unit
  /// reinterprets it everywhere later: projecting a planned meal, repeating a
  /// recent one. The first version of this did exactly that, and re-opening a
  /// meal logged as 1.7 x 100 g and pressing Update turned 170 kcal into 289
  /// without a keystroke.
  ///
  /// (Correcting a portion no longer re-costs from `defaultServing` — see
  /// `_frozenPerServing` — but the invariant still holds everywhere else, and
  /// a count stored in the wrong unit would still be wrong there.)
  ///
  /// So this changes the number under your thumb, never the number in the
  /// row. Half a pot is still half a pot to everything downstream, and 125 g
  /// of a food served in 170 g pots is stored as 0.735 of one.
  ///
  /// Null until something is chosen, which is what [_unitFrom] resolves.
  PortionUnit? _entryUnit;

  /// The unit the amount was last actually *entered* in.
  ///
  /// Not the same question as [_entryUnit], which is only what the field is
  /// being displayed in. Switching chips asks to read one portion another
  /// way; it does not restate the amount, so it must move neither the stored
  /// portion nor the macros underneath it. Only typing or stepping does.
  ///
  /// Null until something is entered, which is what [_basisFor] resolves.
  PortionUnit? _amountBasis;

  /// Only typing/stepping supplies a new number. Display conversion and
  /// rounding must never replace the numeric amount that was entered.
  double? _enteredAmount;

  String? _initialRecipeBasis;

  bool get _correctingLog => widget.existing?.entry.isLogged ?? false;

  LoggedPortion? get _frozenPortion =>
      widget.existing?.entry.macroSnapshot?.usableLoggedPortion;

  /// The unit this was last typed in, read back off the device.
  ///
  /// For a *new* portion that is the one this food was last logged in;
  /// for an existing entry it is the one that entry itself was typed in,
  /// which is a different question and deliberately never answered by the
  /// former — see `PreferenceStore.logUnitForEntry`.
  String? _rememberedUnitId;

  /// The food this sheet is about, once the library has it.
  ///
  /// An entry being corrected never went through the picker, so its food has
  /// to be recovered from the row — otherwise the screen where a portion is
  /// most often corrected is the one screen with no units on it.
  Food? _foodFor(Map<String, Food> foods) {
    if (_food != null) return _food;
    final MealPlanEntry? entry = widget.existing?.entry;
    if (entry == null || entry.refType != PlanRefType.food) return null;
    return foods[entry.refId];
  }

  /// The serving [_servings] counts.
  ///
  /// The named row where there is one, the food's first where there is not,
  /// and nothing at all when a named row has since been removed — falling
  /// back to the default there would re-cost the portion against a different
  /// row, which is the whole of the defect this reference exists to prevent.
  ServingOption? _standardFor(Map<String, Food> foods) {
    final Food? food = _foodFor(foods);
    if (food == null) return null;
    final String? id = _servingOptionId;
    if (id == null) return food.defaultServing;
    for (final ServingOption option in food.servingOptions) {
      if (option.id == id) return option;
    }
    return null;
  }

  Recipe? _recipeFor(Map<String, Recipe> recipes) =>
      widget.initialRecipeId != null
      ? recipes[widget.initialRecipeId]
      : _recipe ??
            (widget.existing?.entry.refType == PlanRefType.recipe
                ? recipes[widget.existing!.entry.refId]
                : null);

  PortionUnit? _currentAmountBasis(Map<String, Food> foods) {
    if (_correctingLog) return _amountBasis;
    return PortionUnit.withId(
      portionUnitsFor(_foodFor(foods), standard: _standardFor(foods)),
      _amountBasis?.id,
    );
  }

  // An unlogged food can change while this sheet is open. Keep the authored
  // amount and resolve its count from the same live definition as nutrition.
  // Display-only unit changes do not author an amount; frozen corrections
  // continue to use their own original definition.
  double _currentServings(Map<String, Food> foods) {
    final double? amount = _enteredAmount;
    if (_correctingLog || amount == null) return _servings;
    final PortionUnit? basis = _currentAmountBasis(foods);
    return basis?.toDefaultServings(
          amount,
          standard: _standardFor(foods)?.amount,
          food: _foodFor(foods),
        ) ??
        _servings;
  }

  bool _amountNeedsReview(Map<String, Food> foods) =>
      !_correctingLog &&
      _enteredAmount != null &&
      _amountBasis != null &&
      (_currentAmountBasis(foods) == null || _standardFor(foods) == null);

  String? _saveProblem(Map<String, Food> foods, Map<String, Recipe> recipes) {
    if (_correctingLog) {
      return _frozenPerServing == null
          ? 'Saved nutrition is unavailable for this meal.'
          : null;
    }
    final bool isFood =
        _food != null || widget.existing?.entry.refType == PlanRefType.food;
    if (isFood) {
      final Food? food = _foodFor(foods);
      if (food == null || food.isDeleted || _standardFor(foods) == null) {
        return 'This food or serving is no longer available. Close and choose a current food.';
      }
    } else {
      final Recipe? recipe = _recipeFor(recipes);
      if (recipe == null || recipe.isDeleted) {
        return 'This recipe is no longer available. Close and choose a current recipe.';
      }
      if (widget.initialRecipeId != null) {
        if (usualOrderModifierProblem(recipe, foods)
            case final String problem) {
          return problem;
        }
        if (_initialRecipeBasis == null ||
            _recipeBasis(recipe, foods) != _initialRecipeBasis) {
          return 'This order’s ingredients or portions changed. Close and choose '
              'Log this again to review the current order.';
        }
        final RecipeMacros nutrition = MacroCalculator.forRecipe(
          recipe,
          foods: foods,
        );
        if (nutrition.total.isBelowNothing) {
          return 'This order now comes to less than nothing. Review it in Details before logging.';
        }
        final Iterable<IngredientMacros> counted = nutrition.ingredients.where(
          (IngredientMacros i) => i.isResolved,
        );
        final bool adjustments = counted.any(
          (IngredientMacros i) =>
              (i.ingredient.quantity?.canonicalAmount ?? 0) < 0 ||
              (foods[i.ingredient.foodId]?.isModifier ?? false),
        );
        if (adjustments &&
            !counted.any(
              (IngredientMacros i) =>
                  (i.ingredient.quantity?.canonicalAmount ?? 0) > 0 &&
                  !(foods[i.ingredient.foodId]?.isModifier ?? false),
            )) {
          return 'Keep a menu item for the adjustments to apply to. Review this order in Details.';
        }
      }
    }
    return _amountNeedsReview(foods)
        ? 'This food’s portion options changed. Choose a current unit and enter the amount again.'
        : null;
  }

  // A held preselected review may read current nutrient numbers, but must
  // not silently reinterpret quantities or drop a newly unavailable line.
  String _recipeBasis(Recipe recipe, Map<String, Food> foods) =>
      jsonEncode(<Object?>[
        recipe.id,
        recipe.servings,
        for (final RecipeIngredient ingredient in recipe.allIngredients)
          <Object?>[
            ingredient.id,
            ingredient.foodId,
            ingredient.isOptional,
            ingredient.needsNoMatch,
            ingredient.quantity?.canonicalAmount,
            ingredient.quantity?.kind.name,
            ingredient.quantity?.preferredUnit?.id,
            foods[ingredient.foodId]?.isDeleted,
            foods[ingredient.foodId]?.isModifier,
            for (final ServingOption serving
                in foods[ingredient.foodId]?.servingOptions ??
                    const <ServingOption>[])
              <Object?>[
                serving.id,
                serving.amount.canonicalAmount,
                serving.amount.kind.name,
                serving.amount.preferredUnit?.id,
              ],
          ],
      ]);

  ({Map<String, Food> foods, Map<String, Recipe> recipes})
  _latestInitialRecipe() {
    final Map<String, Food> foods = <String, Food>{
      for (final Food food
          in ref.read(foodLibraryProvider).value ?? const <Food>[])
        food.id: food,
    };
    final Map<String, Recipe> recipes = <String, Recipe>{
      for (final Recipe recipe
          in ref.read(recipeLibraryProvider).value ?? const <Recipe>[])
        recipe.id: recipe,
    };
    _recipe = recipes[widget.initialRecipeId];
    return (foods: foods, recipes: recipes);
  }

  /// What actually gets written: the per-serving macros, the portion, and
  /// which serving that portion counts.
  ///
  /// The three travel together because they only mean anything together. A
  /// package-derived amount is six of the row the label was reviewed against
  /// — not six of whichever row the food lists first — so the count is
  /// converted into that row's own count and the id goes with it.
  ({Macros perServing, double portion, String? servingOptionId}) _basis({
    required Map<String, Food> foods,
    required Map<String, Recipe> recipes,
  }) {
    // Touching a save action does not necessarily blur the field first.
    // Commit only pending edits before any save resolves the portion; an
    // untouched rounded display must never replace the stored amount.
    _portionField.currentState?._commitPendingInput();
    // A meal already logged is corrected against what it was logged as, and
    // its reference is part of that record (spec §4).
    if (_frozenPerServing case final Macros frozen) {
      return (
        perServing: frozen,
        portion: _servings,
        servingOptionId: widget.existing?.entry.servingOptionId,
      );
    }
    final PackagePortion? package = _packagePortion(foods);
    if (package != null && package.servingCount > 0) {
      return (
        perServing: package.macros.scaledBy(1 / package.servingCount),
        portion: package.servingCount,
        servingOptionId: package.serving.id,
      );
    }
    return (
      perServing: _perServing(foods: foods, recipes: recipes),
      portion: _currentServings(foods),
      servingOptionId: _servingOptionId,
    );
  }

  /// Which of [units] the portion is entered in: what was tapped, else what
  /// was remembered, else the serving the portion is actually counted in.
  ///
  /// [standard] before `units.first`, and the distinction is the whole of
  /// it: `portionUnitsFor` lists every same-kind row in the food's own
  /// order, so a reopened entry counted in the second of two rows reading
  /// '1 cup' showed the *first* chip beside the second row's calories. The
  /// arithmetic was right either way; the two lines named different rows,
  /// which is exactly the hazard a package relationship creates.
  PortionUnit? _unitFrom(List<PortionUnit> units, {ServingOption? standard}) =>
      PortionUnit.withId(units, _entryUnit?.id) ??
      PortionUnit.withId(units, _rememberedUnitId) ??
      PortionUnit.withId(
        units,
        standard == null ? null : PortionUnit.serving(standard).id,
      ) ??
      (units.isEmpty ? null : units.first);

  /// Reads back the unit stored under [key], if any is.
  Future<void> _recallUnit(String key) async {
    final String? id = await ref.read(preferenceStoreProvider).read(key);
    if (!mounted || id == null) return;
    setState(() => _rememberedUnitId = id);
  }

  /// Remembers how this entry's portion was typed.
  ///
  /// Nothing is written for the default serving — that is what a missing key
  /// already means — and a key that is no longer true is deleted rather than
  /// left to re-open a corrected portion in the unit it used to be in.
  Future<void> _recordEntryUnit(
    String entryId,
    PortionUnit? unit,
    Map<String, Food> foods,
  ) async {
    // A recipe, or a food with no serving at all: there was never a unit to
    // record and there is none to clear.
    if (unit == null) return;
    final PreferenceStore preferences = ref.read(preferenceStoreProvider);
    final String key = '${PreferenceStore.logUnitForEntry}$entryId';
    final ServingOption? standard = _standardFor(foods);
    // Never throws. By the time this runs the meal is already saved, and
    // failing here would leave the sheet open over a committed entry — one
    // more tap of "Log it" and the day has the meal twice. Which unit a
    // portion was typed in is the least important thing this save does, and
    // it should not be the only one that can undo the rest.
    try {
      if (!unit.isRaw && unit.serving?.id == standard?.id) {
        await preferences.delete(key);
        return;
      }
      await preferences.write(key, unit.id);
    } on Object {
      // The portion, the macros and the day are all already right. This
      // costs the next correction its unit and nothing else.
    }
  }

  bool _busy = false;

  bool get _isExisting => widget.existing != null;

  DateTime get _now => widget.clock?.call() ?? DateTime.now();

  /// The action this sheet opened to offer. Re-reading the clock on a tap
  /// could make an unchanged Add to plan button log a meal after midnight.
  /// The absolute destination and this intent travel together through every
  /// path, including a recent repeat and the restaurant builder.
  late final LoggingIntent _openingIntent;

  bool get _defaultsToPlan => widget.existing != null
      ? !widget.existing!.entry.isLogged
      : !_openingIntent.eaten;

  /// How far the day being logged to is from today, on the calendar.
  ///
  /// One reading of the clock, used for both the words and the colour. Two
  /// would be two sources of truth for one fact — and this change has just
  /// finished collapsing three copies of the weekday list into one.
  int get _daysFromToday => calendarDaysBetween(_now, widget.date);

  /// The day this is going to, in the fewest words that identify it.
  ///
  /// "Today" and "Yesterday" rather than a date to work out; a weekday and a
  /// date for anything further off, because "Thursday" alone is two different
  /// Thursdays.
  /// "lunches", "breakfasts" — the slot as a heading over several of them.
  ///
  /// Board C1 writes "Recent lunches". The slot labels are singular
  /// nouns and every one of them takes a plain -s, which is why this is a
  /// rule rather than a map: "Snacks" is already plural and is the one the
  /// -s would spoil. A slot added later gets its plural for free.
  static String _pluralSlot(MealSlot slot) {
    final String label = slot.label.toLowerCase();
    return label.endsWith('s') ? label : '${label}s';
  }

  String _when([int? delta]) => switch (delta ?? _daysFromToday) {
    0 => 'Today',
    -1 => 'Yesterday',
    1 => 'Tomorrow',
    _ => '${weekdayName(widget.date)} ${shortDate(widget.date)}',
  };

  /// [_when] with whatever preposition makes it part of a sentence.
  ///
  /// "Breakfast · Today" was a centred-dot chain; "Breakfast today" is
  /// English, says the same two things and needs no separator at all
  /// (review N10). A dated day needs the "on" that "today" does not.
  String _whenPhrase([int? delta]) => switch (delta ?? _daysFromToday) {
    0 => 'today',
    -1 => 'yesterday',
    1 => 'tomorrow',
    _ => 'on ${weekdayName(widget.date)} ${shortDate(widget.date)}',
  };

  @override
  void initState() {
    super.initState();
    _openingIntent =
        widget.initialIntent ??
        LoggingIntent.forMeal(
          date: widget.date,
          slot: widget.slot,
          today: _now,
        );
    // The food the caller opened on, through the same path a food saved from
    // the wider search already uses.
    //
    // Not by looking it up in [foodLibraryProvider], which is what I wrote
    // first and what `_useSavedFood`'s own comment had already explained the
    // problem with: a food created seconds ago has not reached that stream,
    // and a sheet waiting on it sits showing the picker instead of the food.
    // In a test it never arrives at all. Reading it back through the
    // repository is both correct and already written.
    if (widget.initialFoodId case final String id) {
      unawaited(_useSavedFood(id));
    }
    // A correction opens in the unit it was typed in. The food it belongs to
    // may not have arrived yet, so this is read by entry id and matched to a
    // unit once the library resolves.
    final MealPlanEntry? entry = widget.existing?.entry;
    if (entry?.isLogged ?? false) {
      final LoggedPortion? portion = _frozenPortion;
      if (portion != null) {
        _entryUnit = portion.enteredUnit;
        _amountBasis = portion.enteredUnit;
        _enteredAmount = portion.enteredAmount;
        _servings = portion.servings;
      }
    } else if (entry != null) {
      unawaited(_recallUnit('${PreferenceStore.logUnitForEntry}${entry.id}'));
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// The basis a logged meal was frozen on, per serving.
  ///
  /// The snapshot stores the total and the portion it was for, so one
  /// serving's worth is the one divided by the other. Null for a planned
  /// entry, which has no snapshot and should cost what the food costs today.
  Macros? get _frozenPerServing {
    final MealPlanEntry? entry = widget.existing?.entry;
    if (entry == null || !entry.isLogged) return null;
    final MacroSnapshot? snapshot = entry.macroSnapshot;
    if (snapshot == null) return null;
    // The row's own count as a fallback divisor. Nothing writes a snapshot
    // with a zero portion — the stepper refuses one — but dividing by it
    // would fall back to the live food, which is the bug this exists to fix.
    final double portion = snapshot.servings > 0
        ? snapshot.servings
        : entry.servings;
    if (!portion.isFinite || portion <= 0) return null;
    return snapshot.macros.scaledBy(1 / portion);
  }

  /// The package-derived macros for the current portion, when this food can
  /// only answer the unit the amount was *entered* in through a reviewed
  /// package relationship (spec R9–R12). Null in every ordinary case.
  ///
  /// Keyed on [_amountBasis] rather than on whichever unit the field happens
  /// to be displayed in, and that distinction is the entire reason the field
  /// exists. Reopening a planned meal in the unit it was last typed in, or
  /// tapping a chip to read one portion another way, is not a new amount: it
  /// may move neither the stored portion nor the macros. Only typing or
  /// stepping sets a basis, so only typing or stepping can reach this.
  PackagePortion? _packagePortion(Map<String, Food> foods) {
    if (_recipe != null) return null;
    final PortionUnit? basis = _currentAmountBasis(foods);
    if (basis == null) return null;
    final Food? food = _foodFor(foods);
    if (food == null) return null;
    return packagePortionFor(
      food: food,
      basis: basis,
      servings: _currentServings(foods),
      // Counted against the row this entry names, not the food's first.
      standard: _standardFor(foods),
    );
  }

  bool _usesApproximatePackage(
    Map<String, Food> foods,
    Map<String, Recipe> recipes,
  ) {
    final MealPlanEntry? entry = widget.existing?.entry;
    if (entry?.isLogged ?? false) {
      return entry?.macroSnapshot?.usesApproximatePackageNutrition ?? false;
    }
    final Recipe? recipe =
        _recipe ??
        (entry?.refType == PlanRefType.recipe ? recipes[entry?.refId] : null);
    if (recipe != null) {
      return MacroCalculator.forRecipe(
        recipe,
        foods: foods,
      ).usesApproximatePackageNutrition;
    }
    final PackagePortion? package = _packagePortion(foods);
    if (package != null) return package.isApproximate;
    final Food? food = _foodFor(foods);
    return _servingOptionId != null &&
        food?.activePackageServing?.id == _servingOptionId &&
        (food?.packageNutrition?.isApproximate ?? false);
  }

  Macros _perServing({
    required Map<String, Food> foods,
    required Map<String, Recipe> recipes,
  }) {
    // A meal that has already been logged is corrected against what it was
    // logged as, never against what its food says today (spec §4, rule 3).
    //
    // `ResolvedEntry.perServing` is built from the food as it stands now —
    // right for a planned meal, which has not happened yet, and wrong for one
    // that has. Correcting the portion is the one screen that writes a new
    // snapshot over an old meal, so it is the one place an edit made months
    // later can reach back and change what was eaten.
    if (_frozenPerServing case final Macros frozen) return frozen;
    // A raw amount typed in a unit this food can only answer through a
    // reviewed package relationship (spec R9–R12). The macros come from the
    // *selected* nutrition row — 30 oz of a 10 oz package holding two 1 cup
    // servings is six of the row the relationship was reviewed against, not
    // six of whichever row happens to be first.
    //
    // Divided back out to a per-default-serving figure because that is what
    // the `servings` column has always counted, and everything downstream
    // rebuilds from it. The product of the two is what gets frozen, so the
    // total is the selected row's answer either way.
    final PackagePortion? package = _packagePortion(foods);
    final double servings = _currentServings(foods);
    if (package != null && servings > 0) {
      return package.macros.scaledBy(1 / servings);
    }
    if (_recipeFor(recipes) case final Recipe recipe) {
      return MacroCalculator.forRecipe(recipe, foods: foods).perServing;
    }
    final ServingOption? serving = _standardFor(foods);
    return serving?.macros ?? Macros.zero;
  }

  /// How much of [_perServing]'s minor nutrients those numbers speak for.
  ///
  /// Computed beside them rather than inferred from them: a recipe's total is
  /// non-null whenever *any* ingredient stated the nutrient, so reading it
  /// back off the sum answers "complete" for a partial recipe (spec §5.6).
  NutrientCoverage _coverage({
    required Map<String, Food> foods,
    required Map<String, Recipe> recipes,
  }) {
    // Frozen alongside the numbers, and for the same reason: how much of the
    // day those numbers spoke for is part of what was recorded.
    if (widget.existing?.entry.macroSnapshot case final MacroSnapshot snap
        when widget.existing!.entry.isLogged) {
      return snap.coverage;
    }
    // Read off the same row as the macros, never off `defaultServing`. Two
    // rows can both read '1 cup' and know different nutrients, and a
    // coverage claim frozen against the wrong one is permanent (spec §4,
    // §5.6) — which is the exact defect NutrientCoverage exists to prevent.
    final PackagePortion? package = _packagePortion(foods);
    if (package != null) return package.coverage;
    if (_recipeFor(recipes) case final Recipe recipe) {
      return MacroCalculator.forRecipe(recipe, foods: foods).coverage;
    }
    final ServingOption? serving = _standardFor(foods);
    return serving == null
        ? const NutrientCoverage.notRecorded()
        : NutrientCoverage.ofOne(serving.macros);
  }

  /// What this meal is called.
  ///
  /// For one already logged, the name it was logged under — not what its food
  /// is called today. `ResolvedEntry.label` reads the live food, so a
  /// correction would rename a June meal to whatever the food has since been
  /// renamed to, which is the thing `MacroSnapshot.label` exists to prevent:
  /// once the food is soft-deleted, that name is all the row has left.
  /// The restaurant behind what is being logged, or null for home food.
  ///
  /// A menu food carries its restaurant as its brand; a saved order carries
  /// it in the recipe's notes, which is where the builder writes it.
  String? _restaurantOf(Map<String, Food> foods, Map<String, Recipe> recipes) {
    if (_recipeFor(recipes) case final Recipe recipe) {
      if (recipe.kind != RecipeKind.eatenOut) return null;
      final String said = (recipe.notes ?? '').trim();
      return said.isEmpty ? null : said;
    }
    if (_foodFor(foods) case final Food food) {
      if (food.source != FoodSource.restaurant) return null;
      final String said = (food.brand ?? '').trim();
      return said.isEmpty ? null : said;
    }
    return null;
  }

  String _label(Map<String, Food> foods, Map<String, Recipe> recipes) =>
      _correctingLog &&
          (widget.existing?.entry.macroSnapshot?.label.isNotEmpty ?? false)
      ? widget.existing!.entry.macroSnapshot!.label
      : _recipeFor(recipes)?.title ??
            _foodFor(foods)?.name ??
            widget.existing?.label ??
            '';

  Future<void> _log({
    required Map<String, Food> foods,
    required Map<String, Recipe> recipes,
    PortionUnit? typedIn,
  }) async {
    if (widget.initialRecipeId != null) {
      final latest = _latestInitialRecipe();
      foods = latest.foods;
      recipes = latest.recipes;
    }
    _portionField.currentState?._commitPendingInput();
    if (_saveProblem(foods, recipes) != null) return;
    setState(() => _busy = true);
    try {
      final ({Macros perServing, double portion, String? servingOptionId})
      basis = _basis(foods: foods, recipes: recipes);
      final LoggedPortion? loggedPortion = _portionEvidence(
        foods: foods,
        servings: basis.portion,
        servingOptionId: basis.servingOptionId,
      );
      final NutrientCoverage coverage = _coverage(
        foods: foods,
        recipes: recipes,
      );
      // Read here rather than in the builder, so what is frozen is the pot
      // as it stood when Log was pressed. Null unless somebody weighed it.
      final CookedBatch? weighedBatch = _weighedBatch(_recipeFor(recipes));
      // Null for a meal already logged: its numbers came from its own frozen
      // snapshot, so the qualifier frozen beside them is the one that still
      // describes them — whatever the food's package relationship says today.
      final bool? approximate = (widget.existing?.entry.isLogged ?? false)
          ? null
          : _usesApproximatePackage(foods, recipes);

      if (_isExisting) {
        await ref
            .read(planRepositoryProvider)
            .logEntry(
              widget.existing!.entry.id,
              liveMacros: basis.perServing,
              liveCoverage: coverage,
              usesApproximatePackage: approximate,
              servingOptionId: basis.servingOptionId,
              label: _label(foods, recipes),
              portion: basis.portion,
              loggedPortion: loggedPortion,
              cookedBatch: weighedBatch,
            );
        await _recordEntryUnit(widget.existing!.entry.id, typedIn, foods);
      } else {
        final MealPlanEntry added = await ref
            .read(planRepositoryProvider)
            .add(
              date: widget.date,
              slot: widget.slot,
              refType: _recipe != null ? PlanRefType.recipe : PlanRefType.food,
              refId: _recipe?.id ?? _food!.id,
              servings: basis.portion,
              servingOptionId: basis.servingOptionId,
              loggedMacros: basis.perServing,
              loggedCoverage: coverage,
              usesApproximatePackage: approximate ?? false,
              label: _label(foods, recipes),
              loggedPortion: loggedPortion,
              cookedBatch: weighedBatch,
            );
        await _recordEntryUnit(added.id, typedIn, foods);
      }
      ref.invalidate(dayEntriesProvider);
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  LoggedPortion? _portionEvidence({
    required Map<String, Food> foods,
    required double servings,
    required String? servingOptionId,
  }) {
    if (_correctingLog) {
      final LoggedPortion? frozen = _frozenPortion;
      if (frozen == null) return null;
      final PortionUnit? unit = _amountBasis;
      final double? amount = _enteredAmount;
      return unit != null && amount != null
          ? frozen.corrected(amount: amount, unit: unit)
          : frozen.withServings(servings);
    }
    final Food? food = _foodFor(foods);
    if (food == null) return null;
    // Package normalization can select a different nutrition row. Capture
    // the row that actually supplied the saved macros and serving count.
    final ServingOption? nutritionServing = EntryResolver.servingForEntry(
      food,
      servingOptionId,
    );
    final PortionUnit? unit =
        (_enteredAmount == null ? null : _currentAmountBasis(foods)) ??
        (nutritionServing == null
            ? null
            : PortionUnit.serving(nutritionServing));
    final double amount =
        _enteredAmount ??
        (unit?.countOf(
              _currentServings(foods),
              standard: _standardFor(foods)?.amount,
              food: food,
            ) ??
            servings);
    return LoggedPortion.tryCapture(
      amount: amount,
      unit: unit,
      servings: servings,
      standard: nutritionServing,
    );
  }

  Future<void> _plan({
    required Map<String, Food> foods,
    required Map<String, Recipe> recipes,
    PortionUnit? typedIn,
  }) async {
    if (widget.initialRecipeId != null) {
      final latest = _latestInitialRecipe();
      foods = latest.foods;
      recipes = latest.recipes;
    }
    _portionField.currentState?._commitPendingInput();
    if (_saveProblem(foods, recipes) != null) return;
    setState(() => _busy = true);
    try {
      // The same basis a log writes, minus the macros. A planned entry has
      // no snapshot to answer from later, so the row it counts is the only
      // thing standing between 30 oz and a reopened day that doubles it.
      final ({Macros perServing, double portion, String? servingOptionId})
      basis = _basis(foods: foods, recipes: recipes);
      final MealPlanEntry? saved;
      if (widget.existing case final ResolvedEntry existing) {
        saved = await ref
            .read(planRepositoryProvider)
            .updateEntry(
              existing.entry.id,
              servings: basis.portion,
              servingOptionId: basis.servingOptionId,
              requirePlanned: true,
            );
      } else {
        saved = await ref
            .read(planRepositoryProvider)
            .add(
              date: widget.date,
              slot: widget.slot,
              refType: _recipe != null ? PlanRefType.recipe : PlanRefType.food,
              refId: _recipe?.id ?? _food!.id,
              servings: basis.portion,
              servingOptionId: basis.servingOptionId,
            );
      }
      if (saved == null) {
        if (mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
              content: Text(
                'This meal was logged or removed while you were editing. Your portion is still here; reopen the meal to review its latest state.',
              ),
            ),
          );
        }
        return;
      }
      await _recordEntryUnit(saved.id, typedIn, foods);
      ref.invalidate(dayEntriesProvider);
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The portion a pin made from this sheet would remember.
  ///
  /// The serving reference and the count, which only mean anything together
  /// (spec R12). `_servingOptionId` is null in the ordinary case and that is
  /// carried through as null rather than resolved to the first row: a pin
  /// that named today's first serving would stop agreeing with the food the
  /// day its servings were reordered, which is precisely what
  /// `preferred_serving_id` exists to avoid.
  ({String? servingOptionId, double amount}) _pinnablePortion(
    Map<String, Food> foods,
  ) => (servingOptionId: _servingOptionId, amount: _currentServings(foods));

  /// The pot, if the two weights on screen describe one (review N12).
  ///
  /// Null whenever they do not — missing, zero, negative, NaN — because the
  /// only honest alternative is to leave the portion as typed. The basis is
  /// read from the recipe's yield *at this moment* and frozen into the
  /// snapshot, so a rescale tomorrow cannot change what this meal says.
  CookedBatch? _weighedBatch(Recipe? recipe) {
    if (recipe == null || !_weighingBatch) return null;
    final double? batch = _batchGrams;
    final double? eaten = _eatenGrams;
    if (batch == null || eaten == null) return null;
    return CookedBatch.tryFrom(
      batchGrams: batch,
      eatenGrams: eaten,
      batchServings: recipe.servings,
    );
  }

  /// A pin, in the shape the one-tap path already understands.
  ///
  /// Deliberately not a second logging route. [_logAgain] already resolves
  /// the serving a count counts, recomputes macros from the current library,
  /// freezes coverage and the approximation qualifier, and — the part that
  /// matters most here — says so plainly when the serving a portion counted
  /// has been deleted. A pin outliving its serving is the *expected* case,
  /// because `upsert_food` rewrites every serving row on each save, so
  /// reimplementing any of that would mean reimplementing the one branch a
  /// pin is most likely to hit.
  ///
  /// `lastLoggedAt` and `timesLogged` are what a pin has instead of a
  /// history: the moment it was pinned, and once. Nothing reads them on this
  /// path — they order the recents list, which this is not part of.
  RecentLog _asRecent(PinnedFood pin, Food food) => RecentLog(
    refType: PlanRefType.food,
    refId: pin.foodId,
    label: food.name,
    servings: pin.effectiveAmount,
    servingOptionId: pin.servingOptionId,
    lastLoggedAt: pin.updatedAt,
    timesLogged: 1,
  );

  /// The portion a pin logs at, in words.
  ///
  /// Reads the serving the pin names, falling back to the food's own
  /// preference when that row is gone — which is why the pin stores no
  /// foreign key. The fallback is visible here rather than hidden: the row
  /// shows the portion it would actually log, so a pin whose serving
  /// vanished does not claim the old one.
  String _pinnedPortionLabel(PinnedFood pin, Food food) {
    final ServingOption? serving = EntryResolver.servingForEntry(
      food,
      pin.servingOptionId,
    );
    final double amount = pin.effectiveAmount;
    if (serving == null) {
      return '${writeAmount(amount)} ${amount == 1 ? 'serving' : 'servings'}';
    }
    return '${writeAmount(amount)} × ${serving.label}';
  }

  /// Unpins the food, with Undo, and without touching the food itself.
  ///
  /// The distinction N13 insists on, said out loud: this is personal and
  /// reversible, and it is not the household act that sits one row away in
  /// the food library.
  Future<void> _unpin(PinnedFood pin, Food food) async {
    final ProviderContainer container = ProviderScope.containerOf(
      context,
      listen: false,
    );
    await container.read(pinnedFoodRepositoryProvider).togglePin(pin.foodId);
    container.invalidate(pinnedFoodsProvider);
    if (!mounted) return;
    setState(() => _unpinned[pin.foodId] = pin);
  }

  /// Puts back exactly the pin that was there, portion included.
  ///
  /// Restoring it at "1 serving" would be a different pin wearing the same
  /// name — and the portion is the whole reason a pin saves anything.
  Future<void> _repin(PinnedFood pin) async {
    final ProviderContainer container = ProviderScope.containerOf(
      context,
      listen: false,
    );
    await container
        .read(pinnedFoodRepositoryProvider)
        .togglePin(
          pin.foodId,
          servingOptionId: pin.servingOptionId,
          amount: pin.amount,
        );
    container.invalidate(pinnedFoodsProvider);
    if (!mounted) return;
    setState(() => _unpinned.remove(pin.foodId));
  }

  /// Logs a recent thing again in one tap, at the portion it was last logged
  /// at (spec §5.6).
  ///
  /// Macros are recomputed from the current library rather than copied from
  /// the old snapshot: repeating a meal should record what that food is now.
  ///
  /// Costed against the serving that portion actually counted, never against
  /// whichever row the food happens to list first. A package-derived amount
  /// is six of the row its label was reviewed against, and reading that six
  /// against another row freezes double the meal it claims to repeat —
  /// history that §4 then forbids correcting.
  Future<void> _logAgain(
    RecentLog recent, {
    required Map<String, Food> foods,
    required Map<String, Recipe> recipes,
  }) async {
    final Food? food = recent.refType == PlanRefType.food
        ? foods[recent.refId]
        : null;
    final ServingOption? serving = food == null
        ? null
        : EntryResolver.servingForEntry(food, recent.servingOptionId);

    if (recent.refType == PlanRefType.food && serving == null) {
      // Nothing honest to repeat. The default row is a different serving
      // with different macros, and zero is not what was eaten either — so
      // the one-tap path asks rather than guessing, the same answer the
      // plan surface already gives an uncostable entry.
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            food == null
                ? '${recent.label} is no longer in your foods.'
                : 'The serving ${recent.label} was logged in has been '
                      'removed. Choose a portion again.',
          ),
        ),
      );
      if (food != null) _choose(food);
      return;
    }

    setState(() => _busy = true);
    try {
      final Recipe? recipe = recent.refType == PlanRefType.recipe
          ? recipes[recent.refId]
          : null;
      final RecipeMacros? recipeMacros = recipe == null
          ? null
          : MacroCalculator.forRecipe(recipe, foods: foods);

      final Macros perServing = switch (recent.refType) {
        PlanRefType.recipe => recipeMacros?.perServing ?? Macros.zero,
        PlanRefType.food => serving!.macros,
      };
      // Beside the numbers, from the same source, for the same reason: a
      // recipe's coverage lives in its ingredients and cannot be read back
      // off its total (spec §5.6). For a food it is read off the very row
      // the macros came from — two rows can both read '1 cup' and know
      // different nutrients.
      final NutrientCoverage coverage = switch (recent.refType) {
        PlanRefType.recipe =>
          recipeMacros?.coverage ?? const NutrientCoverage.notRecorded(),
        PlanRefType.food => NutrientCoverage.ofOne(serving!.macros),
      };
      // Read off the food as it stands now rather than off the old
      // snapshot: the qualifier has to describe the relationship *this*
      // repeat is being costed through (spec R10, R12), and only when the
      // row being counted is the one that relationship is anchored to.
      final bool approximate = switch (recent.refType) {
        PlanRefType.recipe =>
          recipeMacros?.usesApproximatePackageNutrition ?? false,
        PlanRefType.food =>
          recent.servingOptionId != null &&
              food?.activePackageServing?.id == recent.servingOptionId &&
              (food?.packageNutrition?.isApproximate ?? false),
      };

      if (_defaultsToPlan) {
        await ref
            .read(planRepositoryProvider)
            .add(
              date: widget.date,
              slot: widget.slot,
              refType: recent.refType,
              refId: recent.refId,
              servings: recent.servings,
              servingOptionId: recent.servingOptionId,
            );
      } else {
        await ref
            .read(planRepositoryProvider)
            .logAgain(
              recent: recent,
              date: widget.date,
              slot: widget.slot,
              liveMacros: perServing,
              liveCoverage: coverage,
              usesApproximatePackage: approximate,
              loggedPortion: LoggedPortion.tryCapture(
                amount: recent.servings,
                unit: serving == null ? null : PortionUnit.serving(serving),
                servings: recent.servings,
                standard: serving,
              ),
              label: recipe?.title ?? food?.name ?? recent.label,
            );
      }
      ref.invalidate(dayEntriesProvider);
      ref.invalidate(recentLogsProvider);
      ref.invalidate(mealRecentLogsProvider);
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Assigns this recipe or food across several days at once (spec §5.6's
  /// meal-prep assignment).
  ///
  /// "This batch is my dinner Mon/Tue/Wed" is one decision, so it is one
  /// action — not the same add repeated three times.
  Future<void> _assignAcrossDays({
    required Map<String, Food> foods,
    required Map<String, Recipe> recipes,
    PortionUnit? typedIn,
  }) async {
    final List<DateTime>? days = await showDayPicker(
      context,
      title: 'Add to which days?',
      actionLabel: 'Add to days',
      // Meal prep keeps its own range — this week and the next, from the day
      // on screen — and its multi-select. N21 is about copy day; taking
      // today away from a batch that starts today would be a second change
      // wearing the first one's name.
      intent: DayPickerIntent.mealPrep,
      note: 'Added as planned, not logged.',
    );
    if (days == null || days.isEmpty || !mounted) return;

    if (widget.initialRecipeId != null) {
      final latest = _latestInitialRecipe();
      foods = latest.foods;
      recipes = latest.recipes;
      if (_saveProblem(foods, recipes) != null) return;
    }

    // Resolve the latest portion after the day choice, including any input
    // committed when the picker took focus. The save boundary also commits
    // pending input synchronously if focus has not moved yet.
    final ({Macros perServing, double portion, String? servingOptionId}) basis =
        _basis(foods: foods, recipes: recipes);
    setState(() => _busy = true);
    try {
      final List<MealPlanEntry> added = await ref
          .read(planRepositoryProvider)
          .assignAcrossDays(
            dates: days,
            slot: widget.slot,
            refType: _recipe != null ? PlanRefType.recipe : PlanRefType.food,
            refId: _recipe?.id ?? _food!.id,
            servings: basis.portion,
            servingOptionId: basis.servingOptionId,
          );
      for (final MealPlanEntry entry in added) {
        await _recordEntryUnit(entry.id, typedIn, foods);
      }
      ref.invalidate(dayEntriesProvider);
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The three ways to make a food that is nowhere yet, from inside the meal
  /// (spec §5.2, S01–S05).
  ///
  /// Until this, the only way a new food could enter from here was an
  /// Open Food Facts or USDA search result. A food that is in neither — the
  /// deli counter, the bulk bins, your own cooking, which is exactly what
  /// §5.5 says manual entry exists for — could not be logged from a meal at
  /// all. You left the meal, went to Foods, made it, came back, and searched
  /// for it.
  ///
  /// Deliberately **not** carrying a `LoggingIntent`: this sheet stays in the
  /// navigator beneath whatever the add-food sheet pushes, so `onSaved` brings
  /// the food back here and the portion is chosen in the sheet that is already
  /// open. Passing an intent as well would have the editor open a *second*
  /// log sheet on top of this one — two portion steps for one meal. The intent
  /// is the contract for callers that cannot stay; this one can.
  Widget _addFoodFromHere(BuildContext context) => Padding(
    padding: const EdgeInsets.only(
      top: HearthSpacing.md,
      bottom: HearthSpacing.lg,
    ),
    child: OutlinedButton.icon(
      key: const Key('log-add-new-food'),
      onPressed: _busy
          ? null
          : () => showAddFoodSheet(context, onSaved: _useSavedFood),
      icon: const Icon(Icons.add),
      label: const Text('Add a food that is not here'),
      style: OutlinedButton.styleFrom(
        // §6.3's kitchen target: this is reached mid-shop and mid-cook, with
        // the phone in one hand.
        minimumSize: const Size.fromHeight(HearthTouch.minTarget),
      ),
    ),
  );

  /// Uses a food that was just saved from a wider search, or the one
  /// [_LogSheet.initialFoodId] opened this sheet on.
  ///
  /// Read back through the repository rather than picked out of
  /// [foodLibraryProvider]: the save has only just landed, and waiting for the
  /// library stream to re-emit would leave the sheet showing the picker for a
  /// frame after the user chose something.
  Future<void> _useSavedFood(String foodId) async {
    final Food? food = await ref.read(foodRepositoryProvider).byId(foodId);
    if (!mounted || food == null) return;
    _choose(food);
  }

  /// Moves the sheet on to this food, in the unit it was last logged in.
  void _choose(Food food) {
    setState(() {
      _food = food;
      _entryUnit = null;
      _amountBasis = null;
      _enteredAmount = null;
      _rememberedUnitId = null;
      // A different food's servings are not this one's.
      _servingOptionId = null;
    });
    unawaited(_recallUnit('${PreferenceStore.logUnitForFood}${food.id}'));
  }

  void _reviewRecent(
    RecentLog recent,
    Map<String, Food> foods,
    Map<String, Recipe> recipes,
  ) {
    if (recent.refType == PlanRefType.recipe) {
      final Recipe? recipe = recipes[recent.refId];
      if (recipe == null) return;
      setState(() {
        _recipe = recipe;
        _servings = recent.servings;
      });
      return;
    }
    final Food? food = foods[recent.refId];
    if (food == null) return;
    _choose(food);
    // A missing named row must be chosen again; it is not the default row.
    if (EntryResolver.servingForEntry(food, recent.servingOptionId) == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('That serving was removed. Choose a portion again.'),
        ),
      );
      return;
    }
    setState(() {
      _servings = recent.servings;
      _servingOptionId = recent.servingOptionId;
    });
  }

  Future<void> _remove() async {
    setState(() => _busy = true);
    // Held before the sheet closes: the messenger belongs to the screen
    // underneath, and `context` here is about to be disposed.
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final MealPlanEntry removed = widget.existing!.entry;
    final String label = widget.existing!.label;
    final PlanRepository repository = ref.read(planRepositoryProvider);
    // The container, not `ref`: the Undo runs after this sheet is gone, and
    // `ref` is only safe while its element is mounted.
    final ProviderContainer providers = ProviderScope.containerOf(
      context,
      listen: false,
    );
    try {
      await repository.removeEntry(removed.id);
      ref.invalidate(dayEntriesProvider);
      if (mounted) Navigator.of(context).pop();
      // The same Undo a swipe offers (review N04). Three routes take a meal
      // off a day — the swipe, the row's menu and this — and only one of
      // them could be taken back. `restore` rather than `add`: a logged
      // snapshot is already multiplied by the portion, and re-scaling it
      // put two servings of a 100 kcal meal back as 400 (spec §4).
      showUndoSnackBar(
        messenger,
        message: 'Removed $label.',
        onUndo: () async {
          await repository.restore(removed);
          providers.invalidate(dayEntriesProvider);
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final AsyncValue<List<Recipe>> recipeLibrary = ref.watch(
      recipeLibraryProvider,
    );
    final Map<String, Recipe> recipes = <String, Recipe>{
      for (final Recipe r in recipeLibrary.value ?? const <Recipe>[]) r.id: r,
    };
    final Map<String, Food> foods = <String, Food>{
      for (final Food f
          in ref.watch(foodLibraryProvider).value ?? const <Food>[])
        f.id: f,
    };

    // A usual opens the exact current recipe, never a stale copy or a
    // different picker result. Continue following it while review is open.
    if (widget.initialRecipeId case final String id) {
      _recipe = recipes[id];
      if (_recipe != null && ref.watch(foodLibraryProvider).hasValue) {
        _initialRecipeBasis ??= _recipeBasis(_recipe!, foods);
      }
    }
    final bool hasInitial = widget.initialRecipeId != null;
    final bool initialUnavailable =
        hasInitial && (_recipe == null || _recipe!.isDeleted);
    final bool hasChoice =
        hasInitial || _isExisting || _recipe != null || _food != null;
    final Macros perServing = _perServing(foods: foods, recipes: recipes);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: DraggableScrollableSheet(
        initialChildSize: hasChoice
            ? _confirmOpeningSize(MediaQuery.sizeOf(context).height)
            : 0.8,
        minChildSize: _sheetMinSize,
        maxChildSize: _sheetMaxSize,
        expand: false,
        builder: (BuildContext context, ScrollController controller) =>
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.background,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(HearthRadius.xl),
                ),
              ),
              child: initialUnavailable
                  ? _initialRecipeStatus(controller, recipeLibrary)
                  : hasChoice
                  ? _confirmView(controller, perServing, foods, recipes)
                  : _pickerView(controller, recipes, foods),
            ),
      ),
    );
  }

  Widget _initialRecipeStatus(
    ScrollController controller,
    AsyncValue<List<Recipe>> library,
  ) => SafeArea(
    child: ListView(
      controller: controller,
      padding: const EdgeInsets.all(HearthSpacing.lg),
      children: <Widget>[
        Text('Review recipe', style: context.text.sectionHeader),
        const SizedBox(height: HearthSpacing.md),
        Text(
          library.isLoading
              ? 'Loading this recipe…'
              : library.hasError
              ? 'Could not load this recipe. Try again.'
              : 'This recipe is no longer available. Close and choose a current recipe.',
          style: context.text.body,
        ),
        if (library.isLoading) ...<Widget>[
          const SizedBox(height: HearthSpacing.md),
          const Center(child: CircularProgressIndicator()),
        ],
        const SizedBox(height: HearthSpacing.lg),
        if (library.hasError)
          OutlinedButton(
            onPressed: () => ref.invalidate(recipeLibraryProvider),
            child: const Text('Try again'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  Widget _primaryAction({
    required Map<String, Food> foods,
    required Map<String, Recipe> recipes,
    required bool update,
    PortionUnit? typedIn,
  }) => FilledButton(
    onPressed: _busy || _saveProblem(foods, recipes) != null
        ? null
        : () => _defaultsToPlan
              ? _plan(foods: foods, recipes: recipes, typedIn: typedIn)
              : _log(foods: foods, recipes: recipes, typedIn: typedIn),
    child: Text(
      _busy
          ? 'Saving…'
          : update
          ? 'Update logged portion'
          : _isExisting
          ? 'Save planned portion'
          : _defaultsToPlan
          ? 'Add to plan'
          : 'Log it',
    ),
  );

  Widget _secondaryAction({
    required Map<String, Food> foods,
    required Map<String, Recipe> recipes,
    PortionUnit? typedIn,
  }) => TextButton(
    onPressed: _busy || _saveProblem(foods, recipes) != null
        ? null
        : () => _defaultsToPlan
              ? _log(foods: foods, recipes: recipes, typedIn: typedIn)
              : _plan(foods: foods, recipes: recipes, typedIn: typedIn),
    child: Text(
      // Was "Log as eaten · Breakfast · Today" — three parts, two dots,
      // on the button that commits the thing (review N10).
      _defaultsToPlan
          ? 'Log as eaten for '
                '${widget.slot.label.toLowerCase()} ${_whenPhrase()}'
          : 'Plan only',
    ),
  );

  Widget _confirmView(
    ScrollController controller,
    Macros perServing,
    Map<String, Food> foods,
    Map<String, Recipe> recipes,
  ) {
    final HearthColors colors = context.colors;
    final double servings = _currentServings(foods);
    final Macros total = perServing.scaledBy(servings);
    final bool alreadyLogged = widget.existing?.entry.isLogged ?? false;
    final Recipe? selectedRecipe = _recipeFor(recipes);
    // Current whole-dish facts belong only to a new/planned meal. A portion
    // correction must continue to speak from its frozen saved nutrition.
    final RecipeMacros? recipeNutrition =
        !alreadyLogged && selectedRecipe != null
        ? MacroCalculator.forRecipe(selectedRecipe, foods: foods)
        : null;
    // Frozen for a meal already logged, live for one about to be (spec R12).
    final MacroSnapshot? frozenSnapshot = widget.existing?.entry.macroSnapshot;
    final bool approximatePackage = alreadyLogged
        ? frozenSnapshot?.usesApproximatePackageNutrition ?? false
        : _usesApproximatePackage(foods, recipes);

    // Which units this portion can be typed in, and which of them it is being
    // typed in. A raw gram or ounce amount is always available for a food
    // measured by mass or volume, so the row now earns its place even for a
    // food with a single stored serving.
    // One reading of the clock for both the words and the colour.
    final int daysFromToday = _daysFromToday;

    final Food? food = _foodFor(foods);
    final LoggedPortion? frozenPortion = _frozenPortion;
    final ServingOption? standard = alreadyLogged
        ? frozenPortion?.nutritionServing
        : _standardFor(foods);
    final List<PortionUnit> units = alreadyLogged
        ? frozenPortion?.units ?? const <PortionUnit>[]
        : portionUnitsFor(food, standard: standard);
    final PortionUnit? unit = _unitFrom(units, standard: standard);
    // Rounded for the field only. The stored portion moves when somebody
    // types or steps, never because a chip was tapped: one pot is
    // 5.996473604060913 oz, and a field cannot show that, but a portion that
    // rounded itself every time the unit changed would drift.
    final double count = unit == null
        ? servings
        : unit.forDisplay(
            alreadyLogged
                ? frozenPortion?.countOf(servings, unit: unit) ?? servings
                : unit.countOf(
                    servings,
                    standard: standard?.amount,
                    food: food,
                  ),
          );

    // Scrollable, and through the sheet's own controller so that dragging
    // the content also grows the sheet (spec §6.3).
    //
    // The picker half has always had this; the half you reach *after*
    // choosing something never did, and it is the one every logged meal goes
    // through. At three times the text it overflowed by 200 pixels, taking
    // "Log it" off the bottom of the screen with it.
    return SafeArea(
      child: ListView(
        controller: controller,
        padding: const EdgeInsets.all(HearthSpacing.lg),
        children: <Widget>[
          // Whose food this is, above its name (S29, S30). A restaurant is
          // not part of what the thing is called, and a portion review that
          // says "Nuggets" without saying whose is a number from nowhere.
          if (_restaurantOf(foods, recipes) case final String restaurant)
            Padding(
              padding: const EdgeInsets.only(bottom: HearthSpacing.xs),
              child: IdentityLine(icon: Icons.storefront, name: restaurant),
            ),
          Text(_label(foods, recipes), style: context.text.sectionHeader),
          const SizedBox(height: HearthSpacing.xs),
          if (widget.savedOrder) ...<Widget>[
            const SizedBox(height: HearthSpacing.sm),
            const _SavedOrderNote(),
            const SizedBox(height: HearthSpacing.sm),
          ],
          // Where this is going, before what it costs. The sheet named the
          // food and its macros and never said which day or meal it was
          // about — fine on today, and the whole question on a day you have
          // scrolled back to, because the header that knows the date is the
          // thing this sheet is covering (review F05).
          // The accent marks a day *behind* you and nothing else. Planning
          // tomorrow's dinner is what a planner is for, and flagging it the
          // same way as an accidental scroll back to last Tuesday would
          // spend the signal on the routine case and leave the one worth
          // noticing no louder. Never colour alone — the words say which day
          // it is regardless (spec §6.3).
          Text(
            '${widget.slot.label} ${_whenPhrase(daysFromToday)}',
            style: context.text.metadata.copyWith(
              color: daysFromToday < 0 ? colors.accent : colors.textMuted,
            ),
          ),
          const SizedBox(height: HearthSpacing.xs),
          if (recipeNutrition != null && selectedRecipe != null) ...<Widget>[
            // One decision, not two. These were independent `if`s — the first
            // on `isIncomplete`, the second on whether anything resolved — so
            // a recipe where *every* line is a gap satisfied both and the
            // sheet printed "Known nutrition · some ingredients are not
            // counted" directly above "Nutrition unavailable · no ingredients
            // could be counted", leaving the reader to pick.
            //
            // The predicate mirrors `ResolvedEntry.hasKnownNutrition`, and for
            // the same reason: "no line resolved" is not "nothing is known".
            // Water and ice are marked no-match-needed, which is a deliberate
            // exclusion rather than a gap, so `isIncomplete` is false and the
            // honest total is zero. Counting only resolved lines called that
            // unavailable — the app disclaiming a recipe it fully understands.
            if (!recipeNutrition.isIncomplete ||
                recipeNutrition.ingredients.any(
                  (IngredientMacros i) => i.isResolved,
                )) ...<Widget>[
              if (recipeNutrition.isIncomplete)
                Text(
                  'Known nutrition · some ingredients are not counted',
                  style: context.text.metadata.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              Text(
                _nutritionBasis(
                  'Per serving',
                  perServing,
                  known: recipeNutrition.isIncomplete,
                  approximate: approximatePackage,
                ),
                style: context.text.metadata.copyWith(color: colors.textMuted),
              ),
              if (selectedRecipe.servings.isFinite &&
                  selectedRecipe.servings > 0)
                Text(
                  _nutritionBasis(
                    'Whole dish (${writeAmount(selectedRecipe.servings)} servings)',
                    recipeNutrition.total,
                    known: recipeNutrition.isIncomplete,
                    approximate: approximatePackage,
                  ),
                  style: context.text.metadata.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              Text(
                _nutritionBasis(
                  'Your portion',
                  total,
                  known: recipeNutrition.isIncomplete,
                  approximate: approximatePackage,
                ),
                style: context.text.body,
              ),
            ] else
              Text(
                'Nutrition unavailable · no ingredients could be counted',
                style: context.text.body,
              ),
          ] else ...<Widget>[
            Text(
              alreadyLogged
                  ? 'Already logged. Adjust the portion or remove it.'
                  : '${total.kcal.round()} kcal · '
                        'P ${total.proteinG.round()}  '
                        'C ${total.carbG.round()}  '
                        'F ${total.fatG.round()}',
              style: context.text.metadata.copyWith(color: colors.textMuted),
            ),
            if (alreadyLogged &&
                widget.existing?.entry.refType == PlanRefType.recipe &&
                _frozenPerServing != null)
              Text(
                _nutritionBasis(
                  'Your portion · saved nutrition',
                  total,
                  approximate: approximatePackage,
                ),
                style: context.text.body,
              ),
          ],
          // Said beside the number rather than folded into it: a package
          // printed as 'about 2 servings' gives an exact-looking total that
          // is not an exact measurement (spec R10, R12).
          if (approximatePackage) ...<Widget>[
            const SizedBox(height: HearthSpacing.xs),
            Text(
              'Uses approximate package servings',
              style: context.text.metadata.copyWith(color: colors.textMuted),
            ),
          ],
          const SizedBox(height: HearthSpacing.lg),
          if (_saveProblem(foods, recipes)
              case final String problem) ...<Widget>[
            Text(problem, style: context.text.body),
            const SizedBox(height: HearthSpacing.sm),
          ],
          if (alreadyLogged && frozenPortion == null) ...<Widget>[
            Text('Saved servings', style: context.text.body),
            if (widget.existing?.entry.refType == PlanRefType.food)
              Text(
                frozenSnapshot?.loggedPortion != null ||
                        frozenSnapshot?.unreadFields['logged_portion'] != null
                    ? 'The original amount is unavailable. These are the saved servings. '
                          'Today’s serving size is not used.'
                    : 'The original amount wasn’t recorded. These are the saved servings. '
                          'Today’s serving size is not used.',
                style: context.text.metadata.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            const SizedBox(height: HearthSpacing.sm),
          ],
          // Why a package unit is not among the choices (S32).
          //
          // An option that is simply absent says nothing, and somebody who
          // entered "10 oz" on the food reads its absence as the app having
          // lost it. It did not: the conversion was never confirmed, and
          // §5.5 is deliberate that a serving alone is enough to log with.
          if (!alreadyLogged && (food?.awaitsPackageReview ?? false)) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  Icons.inventory_2_outlined,
                  size: 16,
                  color: colors.textMuted,
                ),
                const SizedBox(width: HearthSpacing.xs),
                Expanded(
                  child: Text(
                    'Package and weight portions need reviewed package '
                    'details.',
                    style: context.text.metadata.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: HearthSpacing.sm),
          ],
          // Which unit the portion is entered in, before how many of it.
          if (units.length > 1) ...<Widget>[
            _PortionUnitPicker(
              units: units,
              chosen: unit,
              onChanged: (PortionUnit picked) {
                // The field is rewritten underneath, so the focus has to go
                // — otherwise the stepper keeps what was typed, and the next
                // unfocus commits that stale number over the conversion.
                FocusScope.of(context).unfocus();
                setState(() {
                  // Pin the basis before the display unit moves. Reading the
                  // same portion in another unit is not a new amount, so it
                  // may change neither the stored portion nor the macros.
                  //
                  // Pinned to the food's own default serving rather than to
                  // whichever unit the field opened in. The stored portion
                  // has always been a count of that serving, and a
                  // remembered raw unit is only how it is shown — pinning
                  // the display unit would let a chip tap on a reopened
                  // planned meal re-cost it through the package
                  // relationship without a keystroke (spec R12, §4).
                  _amountBasis ??= standard == null
                      ? null
                      : PortionUnit.serving(standard);
                  _entryUnit = picked;
                });
                if (food != null && !alreadyLogged) {
                  unawaited(
                    ref
                        .read(preferenceStoreProvider)
                        .write(
                          '${PreferenceStore.logUnitForFood}${food.id}',
                          picked.id,
                        ),
                  );
                }
              },
            ),
            const SizedBox(height: HearthSpacing.md),
          ],
          // The "Serving: 170 g pot" line that used to sit here is gone
          // (review N11). It existed because "1" on its own could be a
          // slice, a loaf or 100 g — and the stepper now carries the unit
          // beside the number, which answers that in the place the eye is
          // already looking rather than above the field. Two readouts of
          // one fact is one too many on the screen that has to be fast.
          _PortionStepper(
            key: _portionField,
            servings: count,
            step: unit?.step ?? 0.25,
            basisId: unit?.id,
            format: unit == null ? writeAmount : unit.format,
            // The unit's own words beside the number (review N11). A raw
            // unit says "g"; a serving says what the serving is called, so
            // "1" and "170 g pot" read as one amount.
            unitLabel: unit?.label ?? standard?.label,
            onChanged: (double value) => setState(() {
              // Typing or stepping *is* the basis — the one place the unit
              // behind the macros is allowed to change.
              _amountBasis = unit;
              _enteredAmount = value;
              _servings = unit == null
                  ? value
                  : alreadyLogged
                  ? frozenPortion?.servingsFor(value, unit: unit) ?? _servings
                  : unit.toDefaultServings(
                      value,
                      standard: standard?.amount,
                      food: food,
                    );
            }),
          ),
          // Weighing the pot, for a recipe (review N12).
          //
          // Only for a recipe, and only for a meal not already logged: a
          // frozen log answers from its snapshot, and offering to re-derive
          // its portion from a pot weighed today is exactly what §4 forbids.
          if (selectedRecipe != null && !alreadyLogged) ...<Widget>[
            const SizedBox(height: HearthSpacing.sm),
            _BatchWeightField(
              recipe: selectedRecipe,
              showing: _weighingBatch,
              batchGrams: _batchGrams,
              eatenGrams: _eatenGrams,
              onShowingChanged: (bool showing) => setState(() {
                _weighingBatch = showing;
                if (!showing) {
                  // Closing it drops the weights rather than keeping them
                  // invisibly: a hidden basis still deciding the portion is
                  // the kind of thing nobody can debug from the kitchen.
                  _batchGrams = null;
                  _eatenGrams = null;
                }
              }),
              onChanged: (double? batchGrams, double? eatenGrams) =>
                  setState(() {
                    _batchGrams = batchGrams;
                    _eatenGrams = eatenGrams;
                    final CookedBatch? weighed = _weighedBatch(selectedRecipe);
                    // The portion follows the pot while the pot is valid.
                    // Incomplete or impossible numbers leave the servings
                    // alone rather than resetting them to something nobody
                    // typed.
                    if (weighed != null) _servings = weighed.servings;
                  }),
            ),
          ],
          // What an amount in grams actually comes to, before it is
          // committed. The stored number is a count of the default serving
          // whatever typed it, so this is the one line that says so.
          if (unit != null && unit.isRaw && standard != null)
            _ResolvedPortion(
              amount: '${unit.format(count)} ${unit.label}',
              servings: servings,
              serving: standard,
            ),
          const SizedBox(height: HearthSpacing.lg),
          // What this logging *is*, for a menu item picked off a restaurant
          // screen (S29). The route that used to reach a restaurant meal
          // built a recipe for it, so saying that this one does not is the
          // difference between the two (review F15).
          if (!_isExisting &&
              _restaurantOf(foods, recipes) != null &&
              _foodFor(foods) != null) ...<Widget>[
            Text(
              'Logs the menu item directly. No recipe will be created.',
              style: context.text.metadata.copyWith(color: colors.textMuted),
            ),
            const SizedBox(height: HearthSpacing.md),
          ],
          if (!_isExisting) ...<Widget>[
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed:
                    _busy ||
                        (widget.initialRecipeId != null &&
                            _saveProblem(foods, recipes) != null)
                    ? null
                    : () => _assignAcrossDays(
                        foods: foods,
                        recipes: recipes,
                        typedIn: unit,
                      ),
                icon: const Icon(Icons.event_repeat_outlined, size: 18),
                label: const Text('Add to several days'),
              ),
            ),
            const SizedBox(height: HearthSpacing.sm),
            // Here rather than in the food library, because this is where the
            // portion has just been settled and N13 asks for the pin and its
            // portion together: pinning from a list would pin the food and
            // leave the amount to type every time, which is the thing it
            // exists to save.
            //
            // Foods only. A pin is a food, and a favourite is the recipe
            // equivalent that already exists.
            if (food != null)
              Align(
                alignment: Alignment.centerLeft,
                child: _PinAction(
                  food: food,
                  portion: _pinnablePortion(foods),
                  enabled: !_busy,
                ),
              ),
          ],
          // Wrapped rather than a Row: three labels side by side stop
          // fitting long before the text is at its largest, and a button
          // pushed off the edge is one nobody can press.
          // Remove hard left, the actions hard right, and onto separate
          // lines rather than off the edge when they stop fitting.
          //
          // A plain Row overflows by 27 points on a 320-point phone at three
          // times the text. A plain Wrap fits, but packs Remove eight points
          // from the button beside it at every size — and Remove deletes a
          // logged meal and its frozen snapshot at once, with no undo on this
          // route, because the restore behind Undo is wired to the swipe.
          // `spaceBetween` keeps the width of the sheet between them while
          // they share a line, and `runSpacing` keeps them apart when they do
          // not.
          if (_isExisting && !alreadyLogged) ...<Widget>[
            Align(
              alignment: Alignment.centerRight,
              child: _secondaryAction(
                foods: foods,
                recipes: recipes,
                typedIn: unit,
              ),
            ),
            const SizedBox(height: HearthSpacing.sm),
          ],
          if (_isExisting)
            // Side by side while they fit, stacked when they do not — and
            // stacked with the primary *above* Remove, a full gap apart.
            //
            // A Wrap could not do this. `spaceBetween` only separates
            // children that share a run, so once they wrapped it fell back to
            // start-alignment and put the primary directly beneath Remove,
            // twelve points away and flush to the same edge — the adjacency
            // this arrangement exists to prevent, rotated ninety degrees.
            OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.end,
              overflowDirection: VerticalDirection.up,
              // The gap is required, not left over. `spaceBetween` only
              // spreads what is spare, so at three times the text on a small
              // phone the two buttons very nearly fill the line and it spread
              // them by five points. Demanding the gap as spacing means they
              // share a line only when it can be honoured, and stack — with
              // the same gap, and the primary above — when it cannot.
              spacing: HearthSpacing.xxxl,
              overflowSpacing: HearthSpacing.xxxl,
              children: <Widget>[
                TextButton(
                  onPressed: _busy ? null : _remove,
                  child: const Text('Remove'),
                ),
                _primaryAction(
                  foods: foods,
                  recipes: recipes,
                  update: alreadyLogged,
                  typedIn: unit,
                ),
              ],
            )
          else
            // No destructive button here, so the only question is fitting.
            OverflowBar(
              alignment: MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: HearthSpacing.sm,
              overflowSpacing: HearthSpacing.sm,
              children: <Widget>[
                _secondaryAction(foods: foods, recipes: recipes, typedIn: unit),
                _primaryAction(
                  foods: foods,
                  recipes: recipes,
                  update: alreadyLogged,
                  typedIn: unit,
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _pickerView(
    ScrollController controller,
    Map<String, Recipe> recipes,
    Map<String, Food> foods,
  ) {
    final HearthColors colors = context.colors;
    final String needle = _search.text.trim().toLowerCase();
    final List<RecentLog> recents = needle.isEmpty
        ? (ref
                      .watch(
                        _allRecents
                            ? recentLogsProvider
                            : mealRecentLogsProvider(widget.slot),
                      )
                      .value ??
                  const <RecentLog>[])
              .where(
                (RecentLog recent) =>
                    (_scope == null || recent.refType == _scope) &&
                    (recent.refType == PlanRefType.recipe
                        ? recipes.containsKey(recent.refId)
                        : eatableFoods(foods.values)
                              .any((Food f) => f.id == recent.refId)),
              )
              .toList(growable: false)
        : const <RecentLog>[];
    // Paired with the food here rather than in the row, so a pin naming a
    // food that has been deleted simply does not appear — the same filter
    // the recents above apply, for the same reason: a row that cannot be
    // logged is worse than no row.
    //
    // Only when the sheet is showing its own list. Scoped to foods when the
    // picker is scoped to recipes there is nothing to show, and a pin is
    // always a food.
    final List<(PinnedFood, Food)> pins =
        needle.isEmpty && !_favoritesOnly && _scope != PlanRefType.recipe
        ? <(PinnedFood, Food)>[
            for (final PinnedFood pin
                in ref.watch(pinnedFoodsProvider).value ?? const <PinnedFood>[])
              if (eatableFoods(foods.values)
                      .where((Food f) => f.id == pin.foodId)
                      .firstOrNull
                  case final Food food)
                (pin, food),
          ]
        : const <(PinnedFood, Food)>[];
    // Paired with their foods the same way, and only while the sheet is
    // showing its own list — an undo row is only useful where the pin was.
    final List<(PinnedFood, Food)> undone =
        needle.isEmpty && !_favoritesOnly && _scope != PlanRefType.recipe
        ? <(PinnedFood, Food)>[
            for (final PinnedFood removed in _unpinned.values)
              if (foods[removed.foodId] case final Food food) (removed, food),
          ]
        : const <(PinnedFood, Food)>[];
    final Set<String> favorites =
        ref.watch(favoriteRecipeIdsProvider).value ?? const <String>{};
    // All of them when the sheet is showing favorites, because that is
    // what the list is now. None of them otherwise: they are behind the
    // link at the foot of the sheet.
    final List<Recipe> favoriteRecipes = _favoritesOnly
        ? recipes.values
              .where((Recipe r) => favorites.contains(r.id))
              .toList(growable: false)
        : const <Recipe>[];
    final Set<String> shownFavorites = favoriteRecipes
        .map((Recipe r) => r.id)
        .toSet();
    // Nothing but the favorites while the sheet is showing them, and
    // nothing at all behind the library's own headings otherwise.
    final List<Recipe> matchingRecipes =
        _favoritesOnly || _scope == PlanRefType.food
        ? const <Recipe>[]
        : recipes.values
              .where(
                (Recipe r) =>
                    !shownFavorites.contains(r.id) &&
                    (needle.isEmpty || r.title.toLowerCase().contains(needle)),
              )
              .toList(growable: false);
    final List<Food> matchingFoods =
        _favoritesOnly || _scope == PlanRefType.recipe
        ? const <Food>[]
        : eatableFoods(foods.values)
              // The library's own predicate, not a second one (review F07).
              // This was `f.name.toLowerCase().contains(needle)`: no brand,
              // no word-by-word matching, one direction only. A restaurant
              // row was findable here by its item name alone — a Chipotle
              // bowl could not be found by typing "chipotle" — and a food
              // saved as "Potato, sweet, raw" was invisible to "sweet
              // potato", on the screen where a miss costs you retyping the
              // food by hand.
              .where((Food f) => FoodSearch.answers(f, _search.text))
              .toList(growable: false);
    // Favorites say their own emptiness in their own words, so the
    // library's "nothing matches" must not say it again underneath.
    final bool nothingLocally =
        !_favoritesOnly &&
        matchingRecipes.isEmpty &&
        matchingFoods.isEmpty &&
        favoriteRecipes.isEmpty;

    return SafeArea(
      child: ListView(
        controller: controller,
        padding: const EdgeInsets.all(HearthSpacing.lg),
        children: <Widget>[
          // The sheet's own close, and the handle above it. A modal
          // bottom sheet can be dragged away and the system back
          // closes it, but board C1 draws a cross and neither of those
          // is visible to somebody looking for one.
          _SheetHeader(onClose: () => Navigator.of(context).pop()),
          // The meal is in the title, as C1 writes it — "Log lunch",
          // not "Add to this meal" above a line saying which. The day
          // moves to the line below, named in full: "Today" alone does
          // not say which day it is when the sheet was opened from one
          // that is not this one.
          Text(
            '${_defaultsToPlan ? 'Plan' : 'Log'} '
            '${widget.slot.label.toLowerCase()}',
            // C1's size at ordinary text, and the section header past
            // the reflow threshold. 45 points is 135 at three times the
            // setting, which wrapped "Log breakfast" over two lines and
            // put the search field this sheet exists for off the bottom
            // of a 320-point phone — the same trade the day's headline
            // makes, for the same reason (§6.3).
            style:
                MediaQuery.textScalerOf(context).scale(16) > 20 ||
                    MediaQuery.sizeOf(context).width < 372
                ? context.text.sectionHeader
                : context.text.screenTitle,
          ),
          const SizedBox(height: HearthSpacing.xs),
          // "Today · Monday 8 December" loses the dot, and stays one line.
          //
          // The two-line version — relative day over its date — is better
          // hierarchy and cost the layout: an extra line in this header
          // pushed the food picker off a 320x568 phone, which is precisely
          // what `log_sheet_action_visible_test` exists to catch. Logging
          // speed beats tidiness when they compete.
          //
          // So one line, and an apposition rather than a chain: "Today" and
          // the date are the same fact said twice, which is what a comma is
          // for. The rule N10 is after is about chains of unlike facts —
          // meal, status, portion, warning — not about a date restating
          // itself.
          Text(
            _daysFromToday.abs() <= 1
                ? '${_when()}, ${longDate(widget.date)}'
                : longDate(widget.date),
            style: context.text.body.copyWith(color: colors.textMuted),
          ),
          const SizedBox(height: HearthSpacing.md),
          TextField(
            controller: _search,
            onChanged: (String value) {
              if (_scope != PlanRefType.recipe) {
                ref.read(foodSearchProvider.notifier).search(value);
              }
              setState(() {});
            },
            style: context.text.body,
            decoration: InputDecoration(
              hintText: 'Search recipes and foods',
              prefixIcon: Icon(Icons.search, color: colors.textMuted),
            ),
          ),
          // Only once there is something to narrow. Board C1's sheet
          // at rest is a search field and the recents under it; three
          // chips above an untouched list are filtering nothing.
          if (needle.isNotEmpty) ...<Widget>[
            const SizedBox(height: HearthSpacing.sm),
            Wrap(
              spacing: HearthSpacing.sm,
              runSpacing: HearthSpacing.xs,
              children: <Widget>[
                for (final ({PlanRefType? type, String label}) scope
                    in <({PlanRefType? type, String label})>[
                      (type: null, label: 'All'),
                      (type: PlanRefType.food, label: 'Foods'),
                      (type: PlanRefType.recipe, label: 'Recipes'),
                    ])
                  ChoiceChip(
                    label: Text(scope.label),
                    selected: _scope == scope.type,
                    onSelected: (_) {
                      setState(() => _scope = scope.type);
                      if (_scope != PlanRefType.recipe) {
                        ref
                            .read(foodSearchProvider.notifier)
                            .search(_search.text);
                      }
                    },
                  ),
              ],
            ),
          ],
          if (_favoritesOnly) ...<Widget>[
            _SheetSection(
              title: 'Favorites',
              onBack: () => setState(() => _favoritesOnly = false),
            ),
            if (favoriteRecipes.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: HearthSpacing.md),
                child: Text(
                  'Nothing is a favorite yet. The heart on a recipe puts '
                  'it here.',
                  style: context.text.body.copyWith(color: colors.textMuted),
                ),
              ),
            for (final Recipe recipe in favoriteRecipes)
              _PickRow(
                title: recipe.title,
                subtitle: 'Review portion',
                onTap: () => setState(() => _recipe = recipe),
              ),
          ] else if (needle.isEmpty) ...<Widget>[
            // Above the recents, deliberately. The whole point of N13 is a
            // food that stays reachable *after* it drops out of recents, so
            // putting it below them would hide it behind the thing it exists
            // to outlast.
            // The section stays while an undo row is showing, even if that
            // row was the only pin: the way back must not disappear with the
            // thing it undoes.
            if (pins.isNotEmpty || undone.isNotEmpty) ...<Widget>[
              const _SheetSection(title: 'Pinned'),
              // At the top, where the eye already is after a tap, rather
              // than at the index the pin used to hold — which the list no
              // longer has.
              for (final (PinnedFood removed, Food food) in undone)
                _UnpinnedRow(
                  name: food.name,
                  onUndo: _busy ? null : () => _repin(removed),
                ),
              for (final (PinnedFood pin, Food food) in pins)
                _PinnedRow(
                  name: food.name,
                  portion: _pinnedPortionLabel(pin, food),
                  planning: _defaultsToPlan,
                  onTap: _busy
                      ? null
                      : () => _logAgain(
                          _asRecent(pin, food),
                          foods: foods,
                          recipes: recipes,
                        ),
                  onReview: _busy
                      ? null
                      : () =>
                            _reviewRecent(_asRecent(pin, food), foods, recipes),
                  onUnpin: _busy ? null : () => _unpin(pin, food),
                ),
            ],
            _SheetSection(
              title: _allRecents
                  ? 'Recent meals'
                  : 'Recent ${_pluralSlot(widget.slot)}',
            ),
            if (recents.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: HearthSpacing.md),
                child: Text(
                  'Your recent meals will appear here.',
                  style: context.text.body.copyWith(color: colors.textMuted),
                ),
              ),
            for (final RecentLog recent in recents)
              _RecentRow(
                recent: recent,
                planning: _defaultsToPlan,
                servingLabel: recent.refType == PlanRefType.food
                    ? EntryResolver.servingForEntry(
                        foods[recent.refId]!,
                        recent.servingOptionId,
                      )?.label
                    : null,
                onTap: _busy
                    ? null
                    : () => _logAgain(recent, foods: foods, recipes: recipes),
                onReview: _busy
                    ? null
                    : () => _reviewRecent(recent, foods, recipes),
              ),
            // Under the list rather than beside the heading. C1 draws
            // the heading with nothing on its right, and this is a
            // question you ask after reading what is there — "none of
            // these, what else have I eaten?"
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _allRecents = !_allRecents),
                child: Text(
                  _allRecents
                      ? 'Only recent ${_pluralSlot(widget.slot)}'
                      : 'Recents from every meal',
                ),
              ),
            ),
            // The two ways out of the recents, at the foot of the
            // sheet where C1 puts them: everything saved that is a
            // favorite, and a meal that was not cooked here at all.
            const SizedBox(height: HearthSpacing.sm),
            _SheetLink(
              icon: Icons.star_outline,
              label: 'Favorites',
              onTap: () => setState(() => _favoritesOnly = true),
            ),
            _SheetLink(
              icon: Icons.restaurant_menu,
              label: _defaultsToPlan
                  ? 'Plan a restaurant meal'
                  : 'Restaurant meal',
              onTap: () {
                Navigator.of(context).pop();
                context.push('/recipe/eat-out', extra: _openingIntent);
              },
            ),
          ],
          if (matchingRecipes.isNotEmpty)
            const _GroupLabel(text: 'Your recipes'),
          for (final Recipe recipe in matchingRecipes)
            _PickRow(
              title: recipe.title,
              subtitle: 'serves ${writeAmount(recipe.servings)}',
              onTap: () => setState(() => _recipe = recipe),
            ),
          if (matchingFoods.isNotEmpty) const _GroupLabel(text: 'Your foods'),
          for (final Food food in matchingFoods)
            _PickRow(
              title: food.name,
              subtitle: food.defaultServing == null
                  ? 'no serving size'
                  : '${food.defaultServing!.macros.kcal.round()} kcal per ${food.defaultServing!.label}',
              onTap: () => _choose(food),
            ),
          if (nothingLocally)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: HearthSpacing.xl),
              child: Text(
                recipes.isEmpty && foods.isEmpty
                    ? 'Nothing saved yet. Search for a food and it can be added straight from here.'
                    : _scope == PlanRefType.recipe
                    ? 'None of your recipes match.'
                    : _scope == PlanRefType.food
                    ? 'None of your foods match.'
                    : 'None of your recipes or foods match.',
                style: context.text.body,
                textAlign: TextAlign.center,
              ),
            ),
          if (_scope != PlanRefType.recipe)
            ExternalFoodResults(query: _search.text, onSaved: _useSavedFood),
          if (_scope != PlanRefType.recipe) _addFoodFromHere(context),
        ],
      ),
    );
  }
}

/// The portion stepper (spec §5.6).
///
/// Quarter steps because half and quarter servings are what actually come up.
/// The number between them is a field, not a label: a third of a batch is
/// three taps of a minus button and a tenth is not reachable at all, and
/// "how much did you eat" is a question with an answer, not a slider.
/// Which unit the portion is typed in (spec §5.6).
///
/// Chips rather than a dropdown: they are all visible at once, they reflow at
/// large text instead of opening a menu over the sheet, and the labels are
/// the food's own words — "170 g pot", "1 tbsp" — rather than a unit the app
/// decided on its behalf.
///
/// The raw units sit at the end of the same row rather than in a control of
/// their own: "how much of it" is one question, and asking it twice — once
/// for the unit, once for the number — is the arithmetic this was meant to
/// remove.
class _PortionUnitPicker extends StatelessWidget {
  const _PortionUnitPicker({
    required this.units,
    required this.chosen,
    required this.onChanged,
  });

  final List<PortionUnit> units;
  final PortionUnit? chosen;
  final ValueChanged<PortionUnit> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Text(
        'Serving',
        style: context.text.metadata.copyWith(
          color: context.colors.textSecondary,
        ),
      ),
      const SizedBox(height: HearthSpacing.xs),
      Wrap(
        spacing: HearthSpacing.sm,
        runSpacing: HearthSpacing.sm,
        children: <Widget>[
          for (final PortionUnit unit in units)
            ChoiceChip(
              label: Text(unit.label),
              selected: unit == chosen,
              onSelected: (bool picked) {
                if (picked) onChanged(unit);
              },
            ),
        ],
      ),
    ],
  );
}

/// What an amount typed in grams comes to, in the food's own serving.
///
/// The number that reaches the row is a count of the default serving whatever
/// typed it, so this is the one line that shows it before it is committed —
/// "125 g = 0.74 × 170 g pot". Rounded to two places: it is here to be read,
/// and the stored value keeps every digit it has.
class _ResolvedPortion extends StatelessWidget {
  const _ResolvedPortion({
    required this.amount,
    required this.servings,
    required this.serving,
  });

  final String amount;
  final double servings;
  final ServingOption serving;

  @override
  Widget build(BuildContext context) {
    final String count = writeAmount((servings * 100).roundToDouble() / 100);
    return Padding(
      padding: const EdgeInsets.only(top: HearthSpacing.xs),
      child: Align(
        alignment: Alignment.centerRight,
        child: Semantics(
          // Spoken as words rather than as an equation: "×" reads as a
          // multiplication sign, which is not how anybody says a portion.
          label: '$amount, which is $count of a ${serving.label}',
          excludeSemantics: true,
          child: Text(
            '$amount = $count × ${serving.label}',
            style: context.text.metadata.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _PortionStepper extends StatefulWidget {
  const _PortionStepper({
    super.key,
    required this.servings,
    required this.onChanged,
    this.step = 0.25,
    this.basisId,
    this.format = writeAmount,
    this.unitLabel,
  });

  /// How much is being logged, counted in whatever unit [basisId] names.
  final double servings;
  final ValueChanged<double> onChanged;

  /// What the buttons move by. Quarters of a serving, but five grams of a
  /// gram: stepping a weight in quarter-grams is forty taps to cross a
  /// portion, which is not a stepper anybody would press twice.
  final double step;

  /// Which unit the number is in, so a change of unit rewrites the field even
  /// when the number happens to land on the same value.
  final String? basisId;

  /// How the number is written. A count of servings wants `writeAmount`'s
  /// fractions — a third of a batch reads "1/3" — and a weight does not:
  /// 125.5 g wrote itself "125 1/2" until this was a choice.
  final String Function(double) format;

  /// What the number counts, in the unit's own words (review N11).
  ///
  /// Beside the field rather than only on a chip above it. A field labelled
  /// "Portion" holding "1", with "170 g" sitting somewhere else, asks the
  /// reader to work out that the one means one of those — which is the whole
  /// of N11's complaint. "1 pot (170 g)" and "125 g" each read as one
  /// amount, because the number and its unit are in the same phrase.
  ///
  /// Null falls back to the generic word, which is still right when nothing
  /// has named the unit yet.
  final String? unitLabel;

  @override
  State<_PortionStepper> createState() => _PortionStepperState();
}

class _PortionStepperState extends State<_PortionStepper> {
  late final TextEditingController _field = TextEditingController(
    text: widget.format(widget.servings),
  );
  final FocusNode _focus = FocusNode();
  bool _hasPendingInput = false;
  ValueChanged<double>? _pendingOnChanged;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      // Typing over "1" and getting "12" is the classic annoyance, so the
      // whole value is selected on arrival and replaced by the first digit.
      if (_focus.hasFocus) {
        _field.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _field.text.length,
        );
      } else {
        _commitPendingInput();
      }
    });
  }

  @override
  void didUpdateWidget(_PortionStepper old) {
    super.didUpdateWidget(old);
    // The buttons change the value from outside, and that has to show. Not
    // while the field has focus, though: rewriting text under a cursor moves
    // it, and half-typed input is not a number to be corrected yet.
    if (!_focus.hasFocus &&
        (widget.servings != old.servings || widget.basisId != old.basisId)) {
      _hasPendingInput = false;
      _pendingOnChanged = null;
      _field.text = widget.format(widget.servings);
    }
  }

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Reads what was typed, or puts back what was there.
  ///
  /// A portion of zero is not a smaller portion, it is a deletion — and this
  /// is not the control that deletes things. Anything unreadable reverts
  /// rather than silently logging a number nobody chose.
  void _commitPendingInput() {
    if (!_hasPendingInput) return;
    _hasPendingInput = false;
    final ValueChanged<double> commit = _pendingOnChanged ?? widget.onChanged;
    _pendingOnChanged = null;
    final double? typed = parseAmount(_field.text);
    // Not finite is not a portion either: "1e999" parses to infinity, and
    // infinity is neither caught by `<= 0` nor anything you can eat.
    if (typed == null || !typed.isFinite || typed <= 0) {
      _field.text = widget.format(widget.servings);
      return;
    }
    _field.text = widget.format(typed);
    // Retyping the displayed number still records which unit was entered.
    // Untouched rounded text is excluded by _hasPendingInput above.
    commit(typed);
  }

  void _step(double by) {
    final double next = ((widget.servings + by) * 100).roundToDouble() / 100;
    if (next <= 0) return;
    _focus.unfocus();
    _hasPendingInput = false;
    _pendingOnChanged = null;
    _field.text = widget.format(next);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    // "Amount", not "Portion" (review N11). The number is an amount of
    // something, and the something is now beside it — "Portion" named the
    // concept while leaving the reader to supply the unit.
    final Widget label = Text(
      'Amount',
      style: context.text.metadata.copyWith(color: colors.textSecondary),
    );

    // The word and the stepper stop sharing a line before the largest text
    // sizes. "Portion", two kitchen-sized buttons and a 76pt field came to
    // 9.6 logical pixels more than a small phone has at 3×, and a `Spacer`
    // cannot give back room that was never there. Same answer, and the same
    // threshold, as the quantity stepper on the shopping sheet: put the
    // label above rather than squeeze or shrink anything.
    final bool stacks = MediaQuery.textScalerOf(context).scale(14) > 21;

    final Row stepper = Row(
      children: <Widget>[
        if (!stacks) ...<Widget>[label, const Spacer()],
        IconButton(
          onPressed: widget.servings <= widget.step
              ? null
              : () => _step(-widget.step),
          tooltip: 'Smaller portion',
          icon: const Icon(Icons.remove_circle_outline),
        ),
        SizedBox(
          width: 76,
          child: TextField(
            controller: _field,
            focusNode: _focus,
            textAlign: TextAlign.center,
            style: context.text.ingredient.copyWith(fontSize: 18),
            // The full keyboard, filtered — no numeric pad on iOS carries
            // both "." and "/", and a portion is written both ways. Same
            // reasoning as the serving-size field in the food editor.
            keyboardType: TextInputType.text,
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.allow(amountCharacters),
            ],
            textInputAction: TextInputAction.done,
            onChanged: (_) {
              _hasPendingInput = true;
              // A library refresh can replace the unit while text is still
              // focused. Commit through the unit the user actually typed in.
              _pendingOnChanged ??= widget.onChanged;
            },
            onSubmitted: (_) => _focus.unfocus(),
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                vertical: HearthSpacing.sm,
              ),
              // An underline, so it reads as something you can type in
              // rather than a number that happens to sit between two
              // buttons.
              enabledBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: colors.outline),
              ),
              focusedBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: colors.accent),
              ),
            ),
          ),
        ),
        // Immediately right of the field, inside the same row, so the two
        // are read as one phrase rather than as a number and a note about it.
        if (widget.unitLabel case final String unit) ...<Widget>[
          const SizedBox(width: HearthSpacing.xs),
          // Flexible rather than fixed: "170 g pot" fits, and a long serving
          // label at three times the text would otherwise push the plus
          // button off a small phone.
          Flexible(
            child: Text(
              unit,
              style: context.text.body.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
        IconButton(
          onPressed: () => _step(widget.step),
          tooltip: 'Larger portion',
          icon: const Icon(Icons.add_circle_outline),
        ),
      ],
    );

    if (!stacks) return stepper;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[label, stepper],
    );
  }
}

/// The grab handle and the close, above everything else on the sheet.
///
/// A modal bottom sheet already closes by dragging it down or by the
/// system back gesture, and neither of those is visible to somebody
/// looking for a way out. Board C1 draws both marks.
class _SheetHeader extends StatelessWidget {
  const _SheetHeader({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Column(
      children: <Widget>[
        Center(
          child: Container(
            width: 44,
            height: 5,
            decoration: BoxDecoration(
              color: colors.outline,
              borderRadius: BorderRadius.circular(HearthRadius.sm),
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: IconButton(
            onPressed: onClose,
            tooltip: 'Close',
            icon: const Icon(Icons.close),
            constraints: const BoxConstraints(
              minWidth: HearthTouch.minTarget,
              minHeight: HearthTouch.minTarget,
            ),
          ),
        ),
      ],
    );
  }
}

/// A heading over a group on the sheet, with the rule C1 draws under it.
///
/// Serif, and a size up from [_GroupLabel]: C1's "Recent lunches" leads
/// the list the way a section heading leads a screen, where the library
/// groups further down are labels on a pile.
class _SheetSection extends StatelessWidget {
  const _SheetSection({required this.title, this.onBack});

  final String title;

  /// Present when this group replaced the sheet's own list, so there is
  /// something to come back to.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(
        top: HearthSpacing.md,
        bottom: HearthSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (onBack != null)
                IconButton(
                  onPressed: onBack,
                  tooltip: 'Back to recent meals',
                  icon: const Icon(Icons.chevron_left),
                  constraints: const BoxConstraints(
                    minWidth: HearthTouch.minTarget,
                    minHeight: HearthTouch.minTarget,
                  ),
                  padding: EdgeInsets.zero,
                ),
              Expanded(child: Text(title, style: context.text.dialogTitle)),
            ],
          ),
          const SizedBox(height: HearthSpacing.sm),
          Divider(height: 1, thickness: 1, color: colors.outline),
        ],
      ),
    );
  }
}

/// A way out of the recents, at the foot of the sheet (board C1).
///
/// An icon, a word and a chevron — the same row twice, so Favorites and
/// a restaurant meal read as two of a kind rather than as a link and a
/// button that happen to sit together.
class _SheetLink extends StatelessWidget {
  const _SheetLink({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colors.outline)),
          ),
          constraints: const BoxConstraints(minHeight: HearthTouch.minTarget),
          padding: const EdgeInsets.symmetric(vertical: HearthSpacing.md),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 22, color: colors.textSecondary),
              const SizedBox(width: HearthSpacing.md),
              Expanded(child: Text(label, style: context.text.body)),
              Icon(Icons.chevron_right, size: 20, color: colors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(
      top: HearthSpacing.sm,
      bottom: HearthSpacing.xs,
    ),
    child: Text(
      text,
      style: context.text.metadata.copyWith(color: context.colors.textMuted),
    ),
  );
}

class _PickRow extends StatelessWidget {
  const _PickRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: HearthSpacing.sm),
      child: Semantics(
        button: true,
        label: '$title. $subtitle',
        onTap: onTap,
        excludeSemantics: true,
        child: Material(
          color: colors.surface,
          borderRadius: BorderRadius.circular(HearthRadius.md),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(HearthRadius.md),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(HearthRadius.md),
                border: Border.all(color: colors.outline),
              ),
              padding: const EdgeInsets.all(HearthSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title, style: context.text.ingredient),
                  const SizedBox(height: HearthSpacing.xxs),
                  Text(
                    subtitle,
                    style: context.text.metadata.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A one-tap repeat of something logged recently (board C1).
///
/// A row on the sheet rather than a card on it: the dish, what the
/// portion was last time, a way to change it, and a filled button that
/// does the thing. The tinted box with a replay glyph said the same
/// four things in a shape.
///
/// **The button is the control, and the row is not.** Both were
/// tappable before, which gave a screen reader two nodes for one
/// action and gave anyone scrolling a list of hit targets the width of
/// the sheet. "Log" is one tap either way, which is the whole promise.
class _RecentRow extends StatelessWidget {
  const _RecentRow({
    required this.recent,
    required this.onTap,
    required this.onReview,
    required this.planning,
    this.servingLabel,
  });

  final RecentLog recent;
  final VoidCallback? onTap;
  final VoidCallback? onReview;
  final bool planning;
  final String? servingLabel;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final HearthTextStyles text = context.text;
    final String portion =
        '${writeAmount(recent.servings)} ${servingLabel == null ? (recent.servings == 1 ? 'serving' : 'servings') : '× $servingLabel'}';
    final String action = planning ? 'Plan' : 'Log';
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outline)),
      ),
      padding: const EdgeInsets.symmetric(vertical: HearthSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(recent.label, style: text.listTitle),
                const SizedBox(height: HearthSpacing.xxs),
                Text(
                  // C1's words. "log again · 1 serving" named the
                  // action twice over, once here and once on a button
                  // beside it.
                  '$portion · same as last time',
                  style: text.body.copyWith(color: colors.textMuted),
                ),
                const SizedBox(height: HearthSpacing.xxs),
                // Named with the dish, like every other control on this
                // sheet: three rows of "Edit portion" say which portion
                // only by where they sit, which is no answer at all to
                // a pointer hovering over one of them.
                Tooltip(
                  message: 'Edit ${recent.label} portion',
                  child: Semantics(
                    button: true,
                    label: 'Edit ${recent.label} portion',
                    onTap: onReview,
                    excludeSemantics: true,
                    child: InkWell(
                      onTap: onReview,
                      excludeFromSemantics: true,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: HearthTouch.minTarget,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Edit portion',
                            style: text.body.copyWith(
                              color: colors.accent,
                              decoration: TextDecoration.underline,
                              decorationColor: colors.accent,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: HearthSpacing.md),
          Padding(
            padding: const EdgeInsets.only(top: HearthSpacing.xs),
            child: Tooltip(
              message: '$action ${recent.label}',
              child: FilledButton(
                onPressed: onTap,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, HearthTouch.androidTarget),
                ),
                child: Text(
                  action,
                  semanticsLabel: '$action ${recent.label}, $portion',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Weighing the pot, instead of working out a fraction of it (review N12).
///
/// A cook who has 320 g of chilli on a plate should not have to divide it by
/// a 1,600 g batch in their head before they can log it. Two weights go in,
/// the share comes out.
///
/// **The batch weight is the person's.** Nothing here offers to add up the
/// raw ingredients: water leaves a braise and enters a risotto, and a derived
/// yield would be a confident wrong answer about a number that decides the
/// whole portion.
///
/// Behind a disclosure, because servings stay the default (N12) and two
/// weight fields in front of every recipe log would be two fields to skip.
class _BatchWeightField extends StatefulWidget {
  const _BatchWeightField({
    required this.recipe,
    required this.showing,
    required this.batchGrams,
    required this.eatenGrams,
    required this.onShowingChanged,
    required this.onChanged,
  });

  final Recipe recipe;
  final bool showing;
  final double? batchGrams;
  final double? eatenGrams;
  final ValueChanged<bool> onShowingChanged;
  final void Function(double? batchGrams, double? eatenGrams) onChanged;

  @override
  State<_BatchWeightField> createState() => _BatchWeightFieldState();
}

class _BatchWeightFieldState extends State<_BatchWeightField> {
  final TextEditingController _batch = TextEditingController();
  final TextEditingController _eaten = TextEditingController();

  @override
  void dispose() {
    _batch.dispose();
    _eaten.dispose();
    super.dispose();
  }

  /// A typed weight, or null if it is not one.
  ///
  /// `double.tryParse` returns a double for 'NaN' and 'Infinity', so those
  /// are excluded here rather than trusted downstream — the hole the macro
  /// target validator had.
  static double? _weight(String raw) {
    final double? value = double.tryParse(raw.trim());
    if (value == null || !value.isFinite || value <= 0) return null;
    return value;
  }

  void _report() =>
      widget.onChanged(_weight(_batch.text), _weight(_eaten.text));

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final HearthTextStyles text = context.text;
    if (!widget.showing) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => widget.onShowingChanged(true),
          icon: const Icon(Icons.scale_outlined, size: 18),
          label: const Text('I weighed the batch'),
        ),
      );
    }

    final double? batch = widget.batchGrams;
    final double? eaten = widget.eatenGrams;
    final CookedBatch? weighed = batch == null || eaten == null
        ? null
        : CookedBatch.tryFrom(
            batchGrams: batch,
            eatenGrams: eaten,
            batchServings: widget.recipe.servings,
          );

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(left: BorderSide(color: colors.accent, width: 3)),
      ),
      padding: const EdgeInsets.all(HearthSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // The heading and the way back out stop sharing a line before the
          // largest text sizes: "Use servings" is a TextButton, so its own
          // padding and minimum width are laid out before the heading gets
          // anything, and at three times the text it came to 3.7 logical
          // pixels more than a 320-point phone has. Same threshold and the
          // same answer as the portion stepper below.
          if (MediaQuery.textScalerOf(context).scale(14) > 21) ...<Widget>[
            Text('Weighed batch', style: text.listTitle),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => widget.onShowingChanged(false),
                child: const Text(
                  'Use servings',
                  semanticsLabel: 'Use servings instead of weight',
                ),
              ),
            ),
          ] else
            Row(
              children: <Widget>[
                Expanded(child: Text('Weighed batch', style: text.listTitle)),
                TextButton(
                  onPressed: () => widget.onShowingChanged(false),
                  child: const Text(
                    'Use servings',
                    semanticsLabel: 'Use servings instead of weight',
                  ),
                ),
              ],
            ),
          const SizedBox(height: HearthSpacing.xs),
          Text(
            // Says whose number it is, because the answer decides the whole
            // portion and the app has no way to check it.
            'Your measurements. Nothing is added up from the ingredients — '
            'cooking changes what a batch weighs.',
            style: text.metadata.copyWith(color: colors.textMuted),
          ),
          const SizedBox(height: HearthSpacing.sm),
          // Stacked rather than side by side: two number fields on one line
          // stop fitting on a 320-point phone well before the text is at its
          // largest, and the labels are the part that would be cut.
          _WeightField(
            label: 'Finished batch weight',
            hint: 'grams',
            controller: _batch,
            onChanged: (_) => _report(),
          ),
          const SizedBox(height: HearthSpacing.sm),
          _WeightField(
            label: 'How much you ate',
            hint: 'grams',
            controller: _eaten,
            onChanged: (_) => _report(),
          ),
          const SizedBox(height: HearthSpacing.sm),
          if (weighed != null)
            // Labelled context rather than a chain (N10): what the two
            // numbers come to, in the unit the plan actually stores.
            FactPairRow(
              pairs: <FactPair>[
                FactPair(
                  label: 'Share of the batch',
                  value: '${(weighed.fractionOfBatch * 100).round()}%',
                ),
                FactPair(
                  label: 'Counts as',
                  value: writeAmount(weighed.servings),
                ),
              ],
            )
          else if (batch != null || eaten != null)
            Text(
              // Says which half is missing. "Enter both weights" leaves
              // somebody checking the one they already filled in.
              batch == null
                  ? 'Add the finished batch weight to work out the share.'
                  : 'Add how much you ate to work out the share.',
              style: text.body.copyWith(color: colors.textSecondary),
            ),
        ],
      ),
    );
  }
}

/// One labelled weight field, at a real touch height.
class _WeightField extends StatelessWidget {
  const _WeightField({
    required this.label,
    required this.hint,
    required this.controller,
    required this.onChanged,
  });

  final String label;
  final String hint;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    onChanged: onChanged,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      // The unit beside the number rather than only in the hint, which
      // disappears the moment anything is typed.
      suffixText: 'g',
      border: const OutlineInputBorder(),
      constraints: const BoxConstraints(minHeight: HearthTouch.minTarget),
    ),
  );
}

/// Where a pin was, saying it is gone and offering it back (review N13).
///
/// In place of a snackbar, which this sheet cannot deliver — see
/// `_LogSheetState._unpinned` for what happened when it tried.
class _UnpinnedRow extends StatelessWidget {
  const _UnpinnedRow({required this.name, required this.onUndo});

  final String name;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outline)),
      ),
      padding: const EdgeInsets.symmetric(vertical: HearthSpacing.md),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              '$name unpinned. The food is still in your library.',
              style: context.text.body.copyWith(color: colors.textMuted),
            ),
          ),
          const SizedBox(width: HearthSpacing.md),
          Tooltip(
            message: 'Pin $name again',
            child: TextButton(
              onPressed: onUndo,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, HearthTouch.minTarget),
              ),
              child: Text('Undo', semanticsLabel: 'Pin $name again'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pins the food on screen, at the portion on screen (review N13).
///
/// Its own widget because it has to *read* whether the food is already
/// pinned, and the sheet around it is rebuilt on every keystroke in the
/// portion field. Watching the pin list from here keeps that read out of the
/// sheet's hot path.
///
/// Says which it will do before it does it. "Pin" and "Pinned" as a toggle
/// label would leave somebody reading the current state as the action, which
/// on the second tap is the opposite of what they meant.
class _PinAction extends ConsumerWidget {
  const _PinAction({
    required this.food,
    required this.portion,
    required this.enabled,
  });

  final Food food;
  final ({String? servingOptionId, double amount}) portion;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<PinnedFood> pins =
        ref.watch(pinnedFoodsProvider).value ?? const <PinnedFood>[];
    final bool pinned = pins.any((PinnedFood p) => p.foodId == food.id);
    return TextButton.icon(
      onPressed: !enabled
          ? null
          : () async {
              await ref
                  .read(pinnedFoodRepositoryProvider)
                  .togglePin(
                    food.id,
                    servingOptionId: portion.servingOptionId,
                    amount: portion.amount,
                  );
              ref.invalidate(pinnedFoodsProvider);
            },
      icon: Icon(
        pinned ? Icons.push_pin : Icons.push_pin_outlined,
        size: 18,
        // Never colour alone (non-negotiable 6): the filled-versus-outline
        // icon and the label both carry the state.
        semanticLabel: pinned ? 'Pinned' : 'Not pinned',
      ),
      label: Text(
        pinned
            // Past tense and future place. "Pinned" alone names the state and
            // leaves somebody hunting for what changed, and a snackbar cannot
            // say it from in here: a modal sheet draws over it.
            ? 'Pinned to the top of this sheet. Unpin'
            : 'Pin for one-tap logging',
      ),
    );
  }
}

/// A food kept to hand, at the portion it is always logged at (review N13).
///
/// Shaped like [_RecentRow] on purpose — same one-tap action, same Edit
/// portion — because N13 asks for a frequent food to be as convenient as a
/// favourite recipe, and a different shape for the same act would be a second
/// thing to learn.
///
/// One fact under the title, not two. [_RecentRow] says "1 serving · same as
/// last time" because a recent needs to explain *why* that portion; the
/// section heading above this one has already said "Pinned", so the second
/// half would be the heading repeated. N10's rule is labelled context over
/// chains, and the shortest way to honour it here was to drop the redundant
/// half rather than find a nicer separator for it.
class _PinnedRow extends StatelessWidget {
  const _PinnedRow({
    required this.name,
    required this.portion,
    required this.planning,
    required this.onTap,
    required this.onReview,
    required this.onUnpin,
  });

  final String name;
  final String portion;
  final bool planning;
  final VoidCallback? onTap;
  final VoidCallback? onReview;
  final VoidCallback? onUnpin;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final HearthTextStyles text = context.text;
    final String action = planning ? 'Plan' : 'Log';
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outline)),
      ),
      padding: const EdgeInsets.symmetric(vertical: HearthSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(name, style: text.listTitle),
                const SizedBox(height: HearthSpacing.xxs),
                Text(
                  portion,
                  style: text.body.copyWith(color: colors.textMuted),
                ),
                const SizedBox(height: HearthSpacing.xxs),
                Row(
                  children: <Widget>[
                    // Named with the food, like every other control here:
                    // three rows of "Edit portion" say which portion only by
                    // where they sit.
                    _PinnedRowLink(
                      label: 'Edit portion',
                      spoken: 'Edit $name portion',
                      onTap: onReview,
                    ),
                    const SizedBox(width: HearthSpacing.md),
                    _PinnedRowLink(
                      label: 'Unpin',
                      // Says what it stops rather than what it removes: a pin
                      // is not the food, and "Remove" on a food row is one
                      // keystroke from a far worse act.
                      spoken: 'Unpin $name, keeping the food',
                      onTap: onUnpin,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: HearthSpacing.md),
          Padding(
            padding: const EdgeInsets.only(top: HearthSpacing.xs),
            child: Tooltip(
              message: '$action $name',
              child: FilledButton(
                onPressed: onTap,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, HearthTouch.androidTarget),
                ),
                child: Text(action, semanticsLabel: '$action $name, $portion'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One of [_PinnedRow]'s two inline actions, at a real touch height.
class _PinnedRowLink extends StatelessWidget {
  const _PinnedRowLink({
    required this.label,
    required this.spoken,
    required this.onTap,
  });

  final String label;
  final String spoken;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Tooltip(
      message: spoken,
      child: Semantics(
        button: true,
        label: spoken,
        onTap: onTap,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          excludeFromSemantics: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: HearthTouch.minTarget),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                label,
                style: context.text.body.copyWith(
                  color: colors.accent,
                  decoration: TextDecoration.underline,
                  decorationColor: colors.accent,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What a just-saved restaurant order says above its portion (S30).
///
/// Saving the reusable order and logging a portion of it are two acts, and
/// the sheet that does the second has to say the first already happened —
/// otherwise cancelling here reads as throwing the order away.
class _SavedOrderNote extends StatelessWidget {
  const _SavedOrderNote();

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(left: BorderSide(color: colors.accent, width: 3)),
      ),
      padding: const EdgeInsets.all(HearthSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              // An icon as well as the words, never colour alone (§6.3).
              ExcludeSemantics(
                child: Icon(Icons.check, size: 18, color: colors.accent),
              ),
              const SizedBox(width: HearthSpacing.xs),
              Flexible(child: Text('Order saved', style: context.text.label)),
            ],
          ),
          const SizedBox(height: HearthSpacing.xs),
          Text('Review how much you ate.', style: context.text.body),
          const SizedBox(height: HearthSpacing.xs),
          Text(
            'Leaving now keeps your saved order and adds nothing to this '
            'meal.',
            style: context.text.metadata.copyWith(color: colors.textMuted),
          ),
        ],
      ),
    );
  }
}
