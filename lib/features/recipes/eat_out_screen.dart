import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/amount_action.dart';
import '../../app/widgets/context_strip.dart';
import '../../app/widgets/identity_line.dart';
import '../../domain/foods/menu_provenance.dart';
import '../../domain/foods/restaurant_menu.dart';
import '../../domain/foods/usual_order_projection.dart';
import '../../domain/format/quantity_format.dart';
import '../../domain/models/food.dart';
import '../../domain/models/macros.dart';
import '../../domain/models/recipe.dart';
import '../../domain/planning/meal_plan.dart';
import '../../domain/recipes/macro_calculator.dart';
import '../../domain/text/text_normaliser.dart';
import '../plan/log_sheet.dart';
import '../plan/logging_intent.dart';
import 'log_usual_order.dart';
import 'recipe_draft.dart';
import 'restaurant_order_args.dart';
import 'usual_order_destination_sheet.dart';
import 'usual_order_receipt.dart';
import 'usual_order_variation.dart';

/// Building a meal from a restaurant's menu (spec §5.2).
///
/// Two stages in one screen: which restaurant, then what you had. A stage is
/// whether a restaurant has been chosen, not a separate flag — there is no
/// state a flag could disagree with about it.
///
/// The output is an ordinary recipe, unsaved, opened in the editor for a name
/// and a look. Nothing is written here (CLAUDE.md rule 4), which is also what
/// makes an accidental tap free.
class EatOutScreen extends ConsumerStatefulWidget {
  const EatOutScreen({
    this.intent,
    this.openOn,
    this.customizeOrderId,
    super.key,
  });

  /// The meal this build belongs to, when it started from one (U04).
  ///
  /// Null when the builder was opened from the recipe library, where there is
  /// no meal in progress and an ordinary Save is the right ending.
  final LoggingIntent? intent;

  /// A restaurant to open straight on, skipping the chooser (S36).
  final String? openOn;

  /// A saved order to restore into the builder, for Customize from a screen
  /// that lists the orders rather than the menu.
  final String? customizeOrderId;

  @override
  ConsumerState<EatOutScreen> createState() => _EatOutScreenState();
}

class _EatOutScreenState extends ConsumerState<EatOutScreen> {
  String? _restaurant;

  /// Whether the order named in the route has been restored yet. Once, and
  /// only after the libraries have arrived — a restore against an empty
  /// food map would resolve nothing and silently open an empty builder.
  bool _restoredFromRoute = false;

  /// What has been picked, by food id, with how many servings of each.
  ///
  /// Kept across a change of restaurant deliberately *not*: picking from two
  /// menus at once is not a meal, it is a mistake, and clearing says so
  /// before a bowl arrives with somebody else's rice in it.
  final Map<String, double> _picks = <String, double>{};
  UsualOrderProjection? _usual;
  final Map<String, Food> _pickBases = <String, Food>{};
  bool _confirmingRouteExit = false;
  bool _allowRouteExit = false;

  /// Whether the chosen restaurant is being *assembled from* rather than
  /// ordered one item off (S18/S19).
  ///
  /// Derived from a flag rather than from whether anything is picked: an
  /// empty builder is a real place to be standing, and a stage that appeared
  /// only once you had picked something would have no way back to itself.
  bool _building = false;

  /// The one menu item chosen on the direct-log stage, if any (S18).
  String? _item;

  void _choose(String restaurant, {String? item}) => setState(() {
    _restaurant = restaurant;
    _item = item;
    _building = false;
    _picks.clear();
    _usual = null;
    _pickBases.clear();
  });

  Map<String, Food> get _currentFoods => <String, Food>{
    for (final Food food in ref.read(foodLibraryProvider).value ?? <Food>[])
      food.id: food,
  };

  Recipe? _currentOrder(String id) {
    for (final Recipe recipe
        in ref.read(recipeLibraryProvider).value ?? <Recipe>[]) {
      if (recipe.id == id && !recipe.isDeleted) return recipe;
    }
    return null;
  }

  Future<bool> _confirmDiscard() async =>
      await showDialog<bool>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: const Text('Leave these choices?'),
          content: const Text(
            'The unsaved choices will be cleared. Your saved usual is unchanged.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Keep choosing'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Discard choices'),
            ),
          ],
          scrollable: true,
        ),
      ) ??
      false;

  /// One stage back: the builder to the menu, the menu to the restaurants,
  /// the restaurants out of the screen.
  ///
  /// Three stages in one route, so the arrow and the system gesture both
  /// walk them rather than jumping to the end. Anything picked is confirmed
  /// before it goes — that is the only place in this screen where work can
  /// be lost by pressing back.
  Future<void> _back() async {
    if (_restaurant == null) {
      Navigator.of(context).pop();
      return;
    }
    if (_building) {
      if ((_usual != null || _picks.isNotEmpty) && !await _confirmDiscard()) {
        return;
      }
      if (!mounted) return;
      setState(() {
        _building = false;
        _picks.clear();
        _usual = null;
        _pickBases.clear();
      });
      return;
    }
    setState(() {
      _restaurant = null;
      _item = null;
    });
  }

  /// What the arrow says it will do, which is never "close" until it is.
  String get _backLabel => _restaurant == null
      ? 'Close'
      : _building
      ? 'Back to the menu'
      : 'Back to restaurants';

  Future<void> _leaveRoute(Object? result) async {
    if (_confirmingRouteExit) return;
    _confirmingRouteExit = true;
    try {
      if (!await _confirmDiscard() || !mounted) return;
      setState(() => _allowRouteExit = true);
      // Let PopScope publish the approved answer before asking the navigator
      // to leave. The app-bar arrow still returns to the restaurant list;
      // a native Back request continues to leave this route after consent.
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) Navigator.of(context).pop(result);
    } finally {
      _confirmingRouteExit = false;
    }
  }

  void _restoreUsual(Recipe recipe) {
    final UsualOrderProjection base = UsualOrderProjection.resolve(
      recipe: recipe,
      restaurant: _restaurant!,
      foods: _currentFoods,
    );
    setState(() {
      _usual = base;
      // Customizing a saved order is assembling one, so it opens on the
      // stage that assembles.
      _building = true;
      _picks.clear();
      _pickBases.clear();
      for (final MenuPick pick in base.picks) {
        _picks[pick.food.id] = pick.count;
        _pickBases[pick.food.id] = pick.food;
      }
    });
  }

  Future<void> _customize(Recipe order) async {
    if (_picks.isNotEmpty && !await _confirmDiscard()) return;
    if (!mounted) return;
    final Recipe? current = _currentOrder(order.id);
    if (current == null) {
      _say('This saved order is no longer available.');
      return;
    }
    FocusScope.of(context).unfocus();
    _restoreUsual(current);
  }

  bool _needsReset(UsualOrderProjection current, List<Food> menu) {
    if (!_usual!.hasSamePortionBasis(current)) return true;
    final Map<String, Food> foods = <String, Food>{
      for (final Food food in menu) food.id: food,
    };
    for (final String id in _picks.keys) {
      final Food? before = _pickBases[id];
      final Food? after = foods[id];
      if (after == null ||
          before?.isModifier != after.isModifier ||
          before?.defaultServing?.amount != after.defaultServing?.amount ||
          before?.defaultServing?.amount.preferredUnit !=
              after.defaultServing?.amount.preferredUnit) {
        return true;
      }
    }
    return false;
  }

  Future<void> _logUsual(Recipe order) => logUsualOrder(
    context,
    ref,
    restaurant: _restaurant!,
    orderId: order.id,
    intent: widget.intent,
  );

  Future<void> _reviewConflictingNames(
    Recipe recipe,
    List<String> names,
  ) async {
    final bool viewDetails =
        await showDialog<bool>(
          context: context,
          builder: (BuildContext context) => AlertDialog(
            title: const Text('Review ingredient names'),
            content: Text(
              '${names.join(', ')} refers to different foods or matching choices. '
              'The recipe editor needs distinct names to keep those choices. '
              'Review the saved ingredients, or keep customizing and remove the '
              'conflicting choice. Your saved usual stays unchanged.',
            ),
            scrollable: true,
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Keep customizing'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('View saved details'),
              ),
            ],
          ),
        ) ??
        false;
    if (viewDetails && mounted) {
      await context.push<void>('/recipe/${recipe.id}');
    }
  }

  /// Whether anything real is picked for a deduction to come off.
  ///
  /// Real means an ordinary menu row picked in the ordinary direction: not a
  /// modifier, and not another deduction. A deduction has to have something
  /// to come off — on its own it is not a meal, it is 180 calories taken out
  /// of a day that never had them.
  ///
  /// [excluding] asks the question as it will stand *after* a pick changes
  /// direction. Taking the burger out of a meal whose only other line is "no
  /// lettuce" leaves nothing behind but deductions, and the guard has to see
  /// that before it happens rather than sweeping up afterwards.
  bool _hasSomethingToApplyTo(List<Food> menu, {Food? excluding}) => menu.any(
    (Food food) =>
        !food.isModifier &&
        food.id != excluding?.id &&
        (_picks[food.id] ?? 0) > 0,
  );

  void _toggle(Food food, List<Food> menu) => setState(() {
    _pickBases[food.id] = food;
    if (_picks.remove(food.id) != null) {
      // Unpicking the last real thing takes the deductions with it. Left
      // behind, they would be a meal of minus 180 calories, and the rule
      // above would hold only until somebody changed their mind.
      if (!food.isModifier) _sweepStrandedDeductions(menu);
      return;
    }
    if (food.isModifier && !_hasSomethingToApplyTo(menu)) return;
    // A modifier is one or none. You do not lettuce-wrap a burger 3.5 times.
    _picks[food.id] = 1;
  });

  /// Picks [food] the other way round: taken out rather than put in.
  ///
  /// The case is a published figure that already counts something you asked
  /// them to leave off — a cheeseburger with no lettuce. Deliberately not the
  /// modifier mechanism (spec §5.2): this is an ordinary positive row, and
  /// only the direction of the pick is new.
  ///
  /// A modifier is never removable. It is already a deduction, so taking one
  /// out would be an addition the chain never published. Neither is a row the
  /// sheet gave no portion: with no amount for the sign to sit on, the line
  /// comes out as a bare name that deducts nothing and is flagged for having
  /// no quantity — a deduction that silently does not deduct.
  void _remove(Food food, List<Food> menu) {
    if (!RestaurantMenu.canBeTakenOut(food)) return;
    if (!_hasSomethingToApplyTo(menu, excluding: food)) {
      // Reachable only as a race now that the control is not offered until
      // there is something for it to come off: the menu is watched and the
      // picks are not, so a partner deleting the burger between this frame
      // and the tap leaves a button whose reason has just stopped being
      // true. Said out loud rather than silently ignored, because a control
      // that takes a tap and does nothing is worse than one that explains
      // itself (§6.3).
      _say('Pick something for ${food.name} to come out of first.');
      return;
    }
    setState(() {
      _pickBases[food.id] = food;
      _picks[food.id] = -1;
    });
  }

  /// What is in the meal, without scrolling the menu to find out.
  ///
  /// A sheet rather than a screen: it is a glance at a decision still being
  /// made, and coming back to the menu underneath is the common ending.
  Future<void> _showPicked(List<Food> menu) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.colors.background,
      isScrollControlled: true,
      // Capped, the way every other sheet here is. Scroll-controlled and
      // unconstrained, the list inside shrink-wraps to its whole content and
      // the column overflows — 814 points of it at 3x text on a small phone,
      // which the accessibility sweep caught the moment this was declared to
      // it. Short of the full height so the tap-above-to-dismiss gesture
      // survives (spec §6.3).
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      builder: (BuildContext sheet) => StatefulBuilder(
        builder: (BuildContext sheet, StateSetter refresh) => _PickedSheet(
          picks: _picked(menu),
          onDrop: (Food food) {
            _toggle(food, menu);
            refresh(() {});
            if (_picks.isEmpty) Navigator.of(sheet).pop();
          },
        ),
      ),
    );
  }

  void _say(String message) => sayOnScreen(context, message);

  void _setCount(Food food, double count, List<Food> menu) => setState(() {
    _pickBases[food.id] = food;
    if (count != 0) {
      _picks[food.id] = count;
      return;
    }
    // The second place a real pick can leave `_picks`, and the sweep has to
    // live in both or the invariant holds only on the path somebody happened
    // to test.
    _picks.remove(food.id);
    _sweepStrandedDeductions(menu);
  });

  /// Drops anything left with nothing to come off — a modifier, or a
  /// component somebody took out of a meal that is no longer there.
  void _sweepStrandedDeductions(List<Food> menu) {
    if (_hasSomethingToApplyTo(menu)) return;
    for (final Food food in menu) {
      if (food.isModifier || (_picks[food.id] ?? 0) < 0) {
        _picks.remove(food.id);
      }
    }
  }

  List<MenuPick> _picked(List<Food> menu) => <MenuPick>[
    for (final Food food in menu)
      if (_picks[food.id] case final double count)
        MenuPick(food: food, count: count),
  ];

  /// What the picks come to, for the guard below.
  ///
  /// A food with no serving contributes nothing and is not a gap here: it is
  /// an unquantified line, which the editor flags in its own right.
  Macros _total(List<MenuPick> picks) => Macros.sum(<Macros>[
    for (final MenuPick pick in picks)
      if (pick.food.defaultServing case final ServingOption serving)
        MacroCalculator.forServings(serving, pick.count),
  ]);

  Future<void> _build(List<Food> menu) async {
    final UsualOrderProjection? usual = _usual;
    if (usual != null) {
      bool reviewedComponents = false;
      while (true) {
        // Checked as a statement rather than in the loop header: after a
        // `continue` the body is on the far side of an await, and only a
        // guard the analyzer can see makes the context below safe.
        if (!mounted || !identical(_usual, usual)) return;
        // A held tap can still carry the previous frame's menu, and a
        // component review can remain open while new menu facts arrive.
        // Read one current map for every guard and the resulting draft.
        final Map<String, Food> foods = _currentFoods;
        final List<Food> currentMenu = RestaurantMenu.itemsFor(
          _restaurant!,
          foods.values,
        );
        final UsualOrderProjection current = UsualOrderProjection.resolve(
          recipe: usual.recipe,
          restaurant: _restaurant!,
          foods: foods,
        );
        if (_needsReset(current, currentMenu)) {
          _say('Menu portions changed. Reset and review the current amounts.');
          return;
        }
        final List<MenuPick> picks = _picked(currentMenu);
        final List<String> conflicts = usualOrderVariationConflicts(
          base: current,
          picks: picks,
        );
        if (conflicts.isNotEmpty) {
          await _reviewConflictingNames(usual.recipe, conflicts);
          return;
        }
        final bool deductions = picks.any(
          (MenuPick p) => p.isRemoval || p.food.isModifier,
        );
        if (deductions && !_hasSomethingToApplyTo(currentMenu)) {
          _say('Keep a menu item for the adjustments to apply to.');
          return;
        }
        final RecipeDraft draft = usualOrderVariation(
          base: current,
          picks: picks,
        );
        final RecipeMacros nutrition = MacroCalculator.forRecipe(
          draft.toRecipe(),
          foods: <String, Food>{
            for (final Food food in currentMenu) food.id: food,
          },
        );
        if (nutrition.total.isBelowNothing) {
          _say(
            'That comes to less than nothing. Take out less, or add what it is coming out of.',
          );
          return;
        }
        if (!reviewedComponents) {
          final bool accepted = await reviewUsualComponents(context, current);
          if (!accepted || !mounted) return;
          reviewedComponents = true;
          continue;
        }
        FocusScope.of(context).unfocus();
        await _review(
          draft: draft,
          variationOf: usual.recipe.title,
          variationPhotoUrl: usual.recipe.photoUrl,
          variationSourceRecipeId: usual.recipe.id,
        );
        return;
      }
    }
    final List<MenuPick> picks = _picked(menu);
    if (picks.isEmpty) return;
    // The menu is watched and the picks are not, so a partner deleting the
    // burger while this sheet is open can leave the wrap standing alone —
    // and a greyed row cannot be tapped to unpick it. Refusing here is the
    // last place before a −180 kcal meal becomes a recipe.
    if (!_hasSomethingToApplyTo(menu)) return;
    // And "something real is picked" is not the same question as "this adds
    // up". Three calories of lettuce satisfied the rule above while a burger
    // came out underneath it, and the builder assembled a meal of −377 kcal —
    // which §5.2 says cannot happen, and which the macro calculator, the
    // spec and the tests all said the builder would not do. Same predicate
    // the calculator uses, so the two cannot disagree about one meal.
    if (_total(picks).isBelowNothing) {
      _say(
        'That comes to less than nothing. Take out less, or add what it is '
        'coming out of.',
      );
      return;
    }
    await _review(
      draft: RecipeDraft.fromMenu(restaurant: _restaurant!, picks: picks),
    );
  }

  /// Opens the order review, and leaves the builder behind it if it saved.
  ///
  /// Pushed rather than pushed-in-place, so "Edit components" comes back to
  /// the picks exactly as they were. A saved order has nothing left here to
  /// come back to, so the builder goes with it.
  Future<void> _review({
    required RecipeDraft draft,
    String? variationOf,
    String? variationPhotoUrl,
    String? variationSourceRecipeId,
  }) async {
    final bool? saved = await context.push<bool>(
      '/recipe/order',
      extra: RestaurantOrderArgs(
        draft: draft,
        restaurant: _restaurant!,
        intent: widget.intent,
        variationOf: variationOf,
        variationPhotoUrl: variationPhotoUrl,
        variationSourceRecipeId: variationSourceRecipeId,
      ),
    );
    if (saved != true || !mounted) return;
    setState(() => _allowRouteExit = true);
    // Let PopScope publish the approved answer before leaving.
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop();
  }

  /// Logs one menu item, and nothing else — no recipe, no name, no save
  /// (review F15, S18/S29).
  ///
  /// The whole point of the stage this ends: eight nuggets is a food, and
  /// routing it through a recipe asked somebody to name and save a library
  /// record for a thing they ate once.
  Future<void> _logItem(Food food) async {
    FocusScope.of(context).unfocus();
    final LoggingIntent? intent =
        widget.intent ?? await showUsualOrderDestination(context);
    if (intent == null || !mounted) return;
    await showLogSheet(
      context,
      date: intent.date,
      slot: intent.slot,
      initialFoodId: food.id,
      initialIntent: intent,
    );
  }

  /// The action at the foot of whichever stage is showing, or none.
  Widget? _bottomBar(
    String? chosen,
    List<Food> menu,
    UsualOrderProjection? usual,
  ) {
    if (chosen == null) return null;
    if (!_building) {
      final Food? item = _item == null
          ? null
          : menu.where((Food food) => food.id == _item).firstOrNull;
      if (item == null) return null;
      final ServingOption? serving = item.defaultServing;
      return _BottomBar(
        child: AmountAction(
          key: const Key('restaurant-review-item'),
          label: 'Review selected item',
          amount: serving == null ? null : '${serving.macros.kcal.round()} cal',
          onPressed: () => _logItem(item),
        ),
      );
    }
    if (_picks.isEmpty || usual != null) return null;
    return _SelectedBar(
      restaurant: chosen,
      picks: _picked(menu),
      onReview: () => _build(menu),
      onOpen: () => _showPicked(menu),
    );
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final List<Food> library =
        ref.watch(foodLibraryProvider).value ?? const <Food>[];
    final List<String> restaurants = RestaurantMenu.restaurantsIn(library);

    // Opened straight on a restaurant, and sometimes on one of its saved
    // orders (S36). Here rather than in `initState` because restoring an
    // order reads both libraries, and neither has arrived by the first
    // frame — a restore against an empty food map resolves nothing and
    // opens a builder with the order silently missing from it.
    _restaurant ??= widget.openOn;
    if (!_restoredFromRoute &&
        _restaurant != null &&
        library.isNotEmpty &&
        widget.customizeOrderId != null) {
      if (_currentOrder(widget.customizeOrderId!) case final Recipe order) {
        _restoredFromRoute = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _restoreUsual(order);
        });
      }
    }

    final String? chosen = _restaurant;
    final List<Food> menu = chosen == null
        ? const <Food>[]
        : RestaurantMenu.itemsFor(chosen, library);
    final UsualOrderProjection? usual = _usual == null
        ? null
        : UsualOrderProjection.resolve(
            recipe: _usual!.recipe,
            restaurant: chosen!,
            foods: <String, Food>{
              for (final Food food in library) food.id: food,
            },
          );
    final bool needsReset = usual != null && _needsReset(usual, menu);
    final double gutter = MediaQuery.sizeOf(context).width >= 840
        ? HearthSpacing.gutterExpanded
        : HearthSpacing.gutterCompact;

    return PopScope<Object?>(
      // False for every stage past the first, so the system gesture walks
      // them the way the arrow does instead of skipping to the end. Work
      // that would be lost still leaves the route, because leaving is what
      // the gesture asked for — it only asks first.
      canPop: chosen == null || _allowRouteExit,
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop) return;
        if (_usual != null || (_building && _picks.isNotEmpty)) {
          await _leaveRoute(result);
          return;
        }
        await _back();
      },
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          backgroundColor: colors.surface,
          surfaceTintColor: Colors.transparent,
          // The quiet word for where you are, not the restaurant's name: the
          // name is the screen's own title now, in the body, where it is read
          // as the subject rather than as chrome (S17–S20).
          title: Text('Restaurant', style: context.text.sectionHeader),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            tooltip: _backLabel,
            onPressed: _back,
          ),
        ),
        // A bar rather than a floating button. "Build (3)" was a count and a
        // verb: it did not say what the three were, what they came to, or
        // whether any of them was missing a figure — and it was the only
        // persistent thing the selected state had, over a menu whose first
        // pick is thirty rows above the fold by the time you make the third
        // (review §7.6).
        bottomNavigationBar: _bottomBar(chosen, menu, usual),
        body: SafeArea(
          child: chosen == null
              ? _Restaurants(
                  restaurants: restaurants,
                  library: library,
                  intent: widget.intent,
                  provenance:
                      ref.watch(menuProvenanceProvider).value ??
                      const <String, MenuProvenance>{},
                  savedOrders:
                      ref.watch(recipeLibraryProvider).value ??
                      const <Recipe>[],
                  onPick: _choose,
                  gutter: gutter,
                )
              : !_building
              ? _SingleItem(
                  key: ValueKey<String>('items-$chosen'),
                  restaurant: chosen,
                  intent: widget.intent,
                  items: <Food>[
                    for (final Food food in menu)
                      // A modifier is a deduction. It is never a meal on its
                      // own, so it is never offered as one (spec §5.2).
                      if (!food.isModifier) food,
                  ],
                  usualOrders: RestaurantMenu.usualOrders(
                    restaurant: chosen,
                    recipes:
                        ref.watch(recipeLibraryProvider).value ??
                        const <Recipe>[],
                    foods: <String, Food>{
                      for (final Food food in library) food.id: food,
                    },
                    favourites:
                        ref.watch(favoriteRecipeIdsProvider).value ??
                        const <String>{},
                  ),
                  onLogUsual: _logUsual,
                  onCustomizeUsual: _customize,
                  provenance: ref
                      .watch(menuProvenanceProvider)
                      .value?[normaliseKey(chosen)],
                  selectedId: _item,
                  onSelect: (String id) => setState(() => _item = id),
                  onBuild: () => setState(() => _building = true),
                  gutter: gutter,
                )
              : _Menu(
                  key: ValueKey<String>(
                    'menu-$chosen-${usual?.recipe.id ?? 'new'}',
                  ),
                  sections: RestaurantMenu.sectionsFor(chosen, library),
                  restaurant: chosen,
                  intent: widget.intent,
                  picks: _picks,
                  customization: usual == null
                      ? null
                      : UsualOrderReceipt(
                          base: usual,
                          picks: _picked(menu),
                          needsReset: needsReset,
                          onReset: () => _restoreUsual(usual.recipe),
                          onReview: () => _build(menu),
                        ),
                  lockedReasons: <String, String>{
                    if (needsReset)
                      for (final Food food in menu)
                        food.id: 'Reset to review the changed menu portions.'
                    else if (usual != null)
                      for (final UsualOrderComponent component
                          in usual.unresolved)
                        if (component.food case final Food food)
                          food.id:
                              'Kept as a saved line. Review it in the recipe.',
                  },
                  hasSomethingToApplyTo: _hasSomethingToApplyTo(menu),
                  canRemove: (Food food) =>
                      _hasSomethingToApplyTo(menu, excluding: food),
                  onToggle: (Food food) => _toggle(food, menu),
                  onRemove: (Food food) => _remove(food, menu),
                  onCount: (Food food, double count) =>
                      _setCount(food, count, menu),
                  gutter: gutter,
                ),
        ),
      ),
    );
  }
}

/// Where a restaurant meal starts: which restaurant, and which kind of task
/// (S17).
///
/// The review found the prominent restaurant route pushing everybody down the
/// composed-order path for a box of nuggets (F15). So this screen names the
/// destinations instead of the machinery: a restaurant's menu, or the orders
/// this household already saved.
class _Restaurants extends StatefulWidget {
  const _Restaurants({
    required this.restaurants,
    required this.library,
    required this.intent,
    required this.provenance,
    required this.savedOrders,
    required this.onPick,
    required this.gutter,
  });

  final List<String> restaurants;

  /// Every food, for the search that reaches past the restaurant names into
  /// the menus themselves (review F07).
  final List<Food> library;

  /// The meal this started from, when it started from one — named at the top
  /// so a restaurant chosen three screens from Tuesday still says Tuesday.
  final LoggingIntent? intent;

  /// What is known about where each menu came from, by normalised name.
  final Map<String, MenuProvenance> provenance;

  /// Every recipe, for counting what is already saved per restaurant.
  final List<Recipe> savedOrders;

  /// Chooses a restaurant, optionally landing on one item of its menu.
  final void Function(String restaurant, {String? item}) onPick;

  final double gutter;

  @override
  State<_Restaurants> createState() => _RestaurantsState();
}

class _RestaurantsState extends State<_Restaurants> {
  final TextEditingController _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Map<String, Food> get _foods => <String, Food>{
    for (final Food food in widget.library) food.id: food,
  };

  /// Menu items anywhere that match what has been typed.
  ///
  /// Restaurant foods only, and that is the scope contract rather than a
  /// convenience: a search started on this screen can never return the
  /// household's own groceries, whatever they are called (F03, F07). A
  /// modifier is left out for the same reason it is left off the item
  /// stage — "no bun" is not something anybody ate.
  List<Food> get _items {
    final String query = _query.text.trim().toLowerCase();
    if (query.isEmpty) return const <Food>[];
    final List<Food> found = <Food>[
      for (final Food food in widget.library)
        if (food.source == FoodSource.restaurant &&
            !food.isDeleted &&
            !food.isModifier &&
            (food.brand ?? '').trim().isNotEmpty &&
            food.name.toLowerCase().contains(query))
          food,
    ];
    found.sort(
      (Food a, Food b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    return found;
  }

  List<String> get _shown {
    final String query = _query.text.trim().toLowerCase();
    if (query.isEmpty) return widget.restaurants;
    return <String>[
      for (final String name in widget.restaurants)
        if (name.toLowerCase().contains(query)) name,
    ];
  }

  /// What this restaurant offers, counted rather than described.
  ///
  /// "Log an item from the menu" reads well and says the same thing under
  /// every row. The number of items is the fact that differs, and the number
  /// of saved orders is the reason to tap one row rather than another.
  String _describe(String restaurant) {
    final int items = RestaurantMenu.itemsFor(
      restaurant,
      widget.library,
    ).where((Food food) => !food.isModifier).length;
    final int orders = RestaurantMenu.allOrdersFor(
      restaurant: restaurant,
      recipes: widget.savedOrders,
      foods: _foods,
    ).length;
    final String menu = '$items ${items == 1 ? 'item' : 'items'}';
    if (orders == 0) return menu;
    return '$menu · $orders saved ${orders == 1 ? 'order' : 'orders'}';
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final double gutter = widget.gutter;

    if (widget.restaurants.isEmpty) {
      // Says how to fix it rather than just that there is nothing, because
      // "no restaurants" is a first-run state, not an error.
      return Padding(
        padding: EdgeInsets.all(gutter * 2),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(Icons.storefront, size: 40, color: colors.textMuted),
            const SizedBox(height: HearthSpacing.md),
            Text(
              'No restaurants yet',
              style: context.text.sectionHeader,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: HearthSpacing.sm),
            Text(
              'Paste a menu off a nutrition sheet, or add items one at a time '
              'in the Foods tab with "From a restaurant" turned on.',
              style: context.text.body.copyWith(color: colors.textSecondary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: HearthSpacing.lg),
            FilledButton.icon(
              onPressed: () => context.push('/food/menu-import'),
              icon: const Icon(Icons.content_paste),
              label: const Text('Add menu information'),
            ),
          ],
        ),
      );
    }

    final List<String> restaurants = _shown;
    final List<Food> items = _items;

    return ListView(
      key: const Key('restaurant-list'),
      padding: EdgeInsets.fromLTRB(gutter, gutter, gutter, gutter * 3),
      children: <Widget>[
        Text(_title(widget.intent), style: context.text.screenTitle),
        if (widget.intent case final LoggingIntent intent) ...<Widget>[
          const SizedBox(height: HearthSpacing.md),
          ContextStrip.forMeal(date: intent.date, slot: intent.slot),
        ],
        const SizedBox(height: HearthSpacing.lg),
        TextField(
          key: const Key('restaurant-search'),
          controller: _query,
          onChanged: (String _) => setState(() {}),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search, size: 20),
            hintText: 'Search restaurants or menu items',
            suffixIcon: _query.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    tooltip: 'Clear the search',
                    onPressed: () => setState(_query.clear),
                  ),
          ),
        ),
        const SizedBox(height: HearthSpacing.lg),
        if (restaurants.isEmpty && items.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: gutter * 2),
            child: Text(
              'No restaurant or menu item matches "${_query.text.trim()}".',
              style: context.text.body.copyWith(color: colors.textSecondary),
              textAlign: TextAlign.center,
            ),
          ),
        if (restaurants.isNotEmpty) ...<Widget>[
          Text('Your restaurants', style: context.text.screenSection),
          const SizedBox(height: HearthSpacing.sm),
          for (final String name in restaurants)
            _DestinationRow(
              key: Key('restaurant-$name'),
              title: name,
              icon: Icons.storefront,
              subtitle: _describe(name),
              // Where these numbers came from and how old they are (review
              // N08). A menu is somebody else's arithmetic trusted for
              // months, and nothing on it says when it was published — so
              // the line that can say it, does.
              note: widget.provenance[normaliseKey(name)]?.describe,
              onTap: () => widget.onPick(name),
            ),
        ],
        // Only ever a response to typing. The menus are long, and listing
        // every item under the restaurants would bury them.
        if (items.isNotEmpty) ...<Widget>[
          const SizedBox(height: HearthSpacing.lg),
          Text('Menu items', style: context.text.screenSection),
          const SizedBox(height: HearthSpacing.sm),
          for (final Food food in items)
            _DestinationRow(
              key: Key('menu-item-${food.id}'),
              title: food.name,
              icon: Icons.lunch_dining,
              subtitle: food.brand!.trim(),
              note: food.defaultServing == null
                  ? 'No published portion'
                  : '${food.defaultServing!.macros.kcal.round()} cal per '
                        '${food.defaultServing!.label}',
              onTap: () => widget.onPick(food.brand!.trim(), item: food.id),
            ),
        ],
        if (_query.text.trim().isEmpty) ...<Widget>[
          const SizedBox(height: HearthSpacing.lg),
          _DestinationRow(
            key: const Key('restaurant-saved-orders'),
            title: 'Saved orders',
            icon: Icons.bookmark_outline,
            subtitle: 'Repeat or customize a usual',
            onTap: () =>
                context.push<void>('/recipe/orders', extra: widget.intent),
          ),
          const SizedBox(height: HearthSpacing.md),
          Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              height: HearthTouch.minTarget,
              child: TextButton(
                key: const Key('restaurant-add-menu'),
                onPressed: () => context.push('/food/menu-import'),
                child: const Text('Restaurant missing? Add menu information'),
              ),
            ),
          ),
          const SizedBox(height: HearthSpacing.sm),
          Text(
            'Restaurant items stay separate from your home foods and recipes.',
            style: context.text.metadata.copyWith(color: colors.textMuted),
          ),
        ],
      ],
    );
  }

  /// What this visit is for, in the words of the meal it started from.
  ///
  /// "Eat out" named the whole flow rather than this step of it, and the
  /// step is a choice of restaurant (S17). Where a meal travelled here, the
  /// meal is the better name — it is the thing that will have changed when
  /// you leave.
  static String _title(LoggingIntent? intent) {
    if (intent == null) return 'Where did you eat?';
    final String meal = intent.slot.label.toLowerCase();
    return intent.eaten ? 'Log $meal' : 'Plan $meal';
  }
}

/// One place this screen can send you, with what is behind it.
class _DestinationRow extends StatelessWidget {
  const _DestinationRow({
    required this.title,
    required this.icon,
    required this.subtitle,
    required this.onTap,
    this.note,
    super.key,
  });

  final String title;
  final IconData icon;
  final String subtitle;

  /// A quieter second line — where a menu came from, what a portion costs.
  final String? note;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: HearthSpacing.sm),
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(HearthRadius.md),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(HearthRadius.md),
          child: Container(
            constraints: const BoxConstraints(minHeight: HearthTouch.minTarget),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(HearthRadius.md),
              border: Border.all(color: colors.outline),
            ),
            padding: const EdgeInsets.all(HearthSpacing.lg),
            child: Row(
              children: <Widget>[
                ExcludeSemantics(
                  child: Icon(icon, size: 20, color: colors.textMuted),
                ),
                const SizedBox(width: HearthSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(title, style: context.text.ingredient),
                      Text(
                        subtitle,
                        style: context.text.metadata.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      if (note case final String said)
                        Text(
                          said,
                          style: context.text.metadata.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                    ],
                  ),
                ),
                ExcludeSemantics(
                  child: Icon(Icons.chevron_right, color: colors.textMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One item off a menu, logged as itself (S18).
///
/// The stage a restaurant lands on, because it is the common case: most
/// restaurant meals are a thing with a name on the sheet, and the review
/// found the app routing every one of them through a recipe editor that
/// asked for a title, a yield and cooking steps (F15). Nothing here is
/// saved to the library — the item already exists, and what is logged is a
/// portion of it.
class _SingleItem extends StatefulWidget {
  const _SingleItem({
    required this.restaurant,
    required this.intent,
    required this.items,
    required this.usualOrders,
    required this.onLogUsual,
    required this.onCustomizeUsual,
    required this.selectedId,
    required this.onSelect,
    required this.onBuild,
    required this.provenance,
    required this.gutter,
    super.key,
  });

  final String restaurant;
  final LoggingIntent? intent;

  /// This restaurant's menu, modifiers already left out by the screen.
  final List<Food> items;

  final List<Recipe> usualOrders;
  final ValueChanged<Recipe> onLogUsual;
  final ValueChanged<Recipe> onCustomizeUsual;

  final String? selectedId;
  final ValueChanged<String> onSelect;
  final VoidCallback onBuild;
  final MenuProvenance? provenance;
  final double gutter;

  @override
  State<_SingleItem> createState() => _SingleItemState();
}

class _SingleItemState extends State<_SingleItem> {
  final TextEditingController _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<Food> get _shown {
    final String query = _query.text.trim().toLowerCase();
    if (query.isEmpty) return widget.items;
    return <Food>[
      for (final Food food in widget.items)
        if (food.name.toLowerCase().contains(query)) food,
    ];
  }

  /// Where this menu came from, and how to replace it.
  ///
  /// A link rather than a line of standing text: on a screen whose subject
  /// is picking an item, the publication date of the sheet is the question
  /// you ask once, when a number looks wrong.
  Future<void> _showSource() async {
    final MenuProvenance? from = widget.provenance;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.colors.background,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      builder: (BuildContext sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(HearthSpacing.lg),
          children: <Widget>[
            Text('Menu source', style: context.text.sectionHeader),
            const SizedBox(height: HearthSpacing.sm),
            Text(
              from?.describe ??
                  'Nothing is recorded about where this menu came from.',
              style: context.text.body,
            ),
            const SizedBox(height: HearthSpacing.sm),
            Text(
              'Published nutrition is the restaurant\'s own arithmetic. '
              'Hearth does not check it, and a menu changes without saying so.',
              style: context.text.metadata.copyWith(
                color: context.colors.textMuted,
              ),
            ),
            const SizedBox(height: HearthSpacing.md),
            FilledButton(
              onPressed: () {
                Navigator.of(sheet).pop();
                context.push('/food/menu-import');
              },
              child: const Text('Update this menu'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final double gutter = widget.gutter;
    final List<Food> shown = _shown;

    return ListView(
      key: const Key('restaurant-items'),
      padding: EdgeInsets.fromLTRB(gutter, gutter, gutter, gutter * 3),
      children: <Widget>[
        Text(widget.restaurant, style: context.text.screenTitle),
        const SizedBox(height: HearthSpacing.xs),
        Text(
          'Choose an item.',
          style: context.text.body.copyWith(color: colors.textSecondary),
        ),
        if (widget.intent case final LoggingIntent intent) ...<Widget>[
          const SizedBox(height: HearthSpacing.md),
          ContextStrip.forMeal(date: intent.date, slot: intent.slot),
        ],
        const SizedBox(height: HearthSpacing.lg),
        // What this household already orders here, above the menu: it is
        // the fastest answer on the screen and the one most often right.
        if (widget.usualOrders.isNotEmpty) ...<Widget>[
          _UsualOrders(
            orders: widget.usualOrders,
            onLog: widget.onLogUsual,
            onCustomize: widget.onCustomizeUsual,
          ),
          const SizedBox(height: HearthSpacing.lg),
        ],
        // The other route out of this stage, above the menu rather than
        // under it: a chain with forty rows put it past the fold, which made
        // the stage look like the only thing you could do here was tap one
        // item — and it is a choice between two routes, not a footnote to
        // one of them (S18).
        Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            height: HearthTouch.minTarget,
            child: TextButton(
              key: const Key('restaurant-build-order'),
              onPressed: widget.onBuild,
              child: const Text('Build an order with several items'),
            ),
          ),
        ),
        const SizedBox(height: HearthSpacing.sm),
        if (widget.items.isEmpty)
          Text(
            'Nothing on this menu yet.',
            style: context.text.body.copyWith(color: colors.textSecondary),
          )
        else ...<Widget>[
          TextField(
            key: const Key('restaurant-item-search'),
            controller: _query,
            onChanged: (String _) => setState(() {}),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search, size: 20),
              hintText: 'Search ${widget.items.length} items',
              suffixIcon: _query.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close, size: 20),
                      tooltip: 'Clear the search',
                      onPressed: () => setState(_query.clear),
                    ),
            ),
          ),
          const SizedBox(height: HearthSpacing.md),
          if (shown.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: gutter),
              child: Text(
                'Nothing on this menu matches "${_query.text.trim()}".',
                style: context.text.body.copyWith(color: colors.textSecondary),
              ),
            ),
          for (final Food food in shown)
            _ItemRow(
              food: food,
              selected: food.id == widget.selectedId,
              onTap: () => widget.onSelect(food.id),
            ),
          const SizedBox(height: HearthSpacing.md),
          // What the stage does, said before the button rather than after
          // it. "Review selected item" does not say that nothing is being
          // saved, and that is the difference between the two restaurant
          // routes (F15).
          const _Note(
            title: 'Log this item directly',
            body: 'You\'ll review the amount. No recipe to name or save.',
          ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            height: HearthTouch.minTarget,
            child: TextButton(
              key: const Key('restaurant-menu-source'),
              onPressed: _showSource,
              child: const Text('Menu source & details'),
            ),
          ),
        ),
      ],
    );
  }
}

/// One menu item, chosen or not.
class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.food,
    required this.selected,
    required this.onTap,
  });

  final Food food;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final ServingOption? serving = food.defaultServing;
    final String portion = serving == null
        ? 'No published portion'
        : '${serving.macros.kcal.round()} cal per ${serving.label}';

    return Padding(
      padding: const EdgeInsets.only(bottom: HearthSpacing.sm),
      child: Material(
        color: selected ? colors.selectedSurface : colors.surface,
        borderRadius: BorderRadius.circular(HearthRadius.md),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(HearthRadius.md),
          child: Container(
            constraints: const BoxConstraints(minHeight: HearthTouch.minTarget),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(HearthRadius.md),
              border: Border.all(
                color: selected ? colors.accent : colors.outline,
              ),
            ),
            padding: const EdgeInsets.all(HearthSpacing.md),
            child: Semantics(
              // One node, in a list where exactly one row is chosen: the
              // shape a screen reader already understands.
              inMutuallyExclusiveGroup: true,
              selected: selected,
              label: '${food.name}, $portion',
              excludeSemantics: true,
              child: Row(
                children: <Widget>[
                  // An icon as well as the fill and the border, never colour
                  // alone (spec §6.3).
                  Icon(
                    selected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 20,
                    color: selected ? colors.accent : colors.textMuted,
                  ),
                  const SizedBox(width: HearthSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(food.name, style: context.text.ingredient),
                        const SizedBox(height: HearthSpacing.xxs),
                        Text(
                          portion,
                          style: context.text.metadata.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                      ],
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

/// A quiet inset panel saying what the screen is about to do.
class _Note extends StatelessWidget {
  const _Note({required this.title, required this.body});

  final String title;
  final String body;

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
          Text(title, style: context.text.label),
          const SizedBox(height: HearthSpacing.xs),
          Text(body, style: context.text.body),
        ],
      ),
    );
  }
}

/// The foot of a stage: one action, on the app's own surface.
class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.colors.surfaceElevated,
      border: Border(top: BorderSide(color: context.colors.outline)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(HearthSpacing.md),
        child: child,
      ),
    ),
  );
}

/// A restaurant's menu, with a way through it (review §7.6).
///
/// Search and the section chips are held here rather than on the screen
/// above, because they are about *looking* at a menu and nothing about them
/// outlives it: changing restaurant throws the whole widget away, which is
/// exactly the right lifetime for a query.
///
/// **Section jump is a filter, not a scroll.** Scrolling to a heading means
/// reaching a widget a lazy `ListView` has not built — `ensureVisible` has no
/// context for it — and doing it properly needs a scroll-to-index package the
/// app does not carry. A filter gets you to Toppings exactly, keeps the
/// source order and grouping inside it, and composes with the search instead
/// of fighting it.
class _Menu extends StatefulWidget {
  const _Menu({
    required this.sections,
    required this.restaurant,
    required this.intent,
    required this.lockedReasons,
    this.customization,
    required this.picks,
    required this.onToggle,
    required this.onRemove,
    required this.onCount,
    required this.hasSomethingToApplyTo,
    required this.canRemove,
    required this.gutter,
    super.key,
  });

  final List<MenuSection> sections;

  /// Named on the summary, which is where the scope of this builder is
  /// stated out loud (F04).
  final String restaurant;

  final LoggingIntent? intent;

  final Widget? customization;
  final Map<String, String> lockedReasons;

  final Map<String, double> picks;

  /// Whether anything a modifier could come off is picked yet.
  final bool hasSomethingToApplyTo;

  /// Whether this row in particular can be taken out — which is the same
  /// question, asked without counting the row itself.
  final bool Function(Food food) canRemove;

  final ValueChanged<Food> onToggle;
  final ValueChanged<Food> onRemove;
  final void Function(Food food, double count) onCount;
  final double gutter;

  @override
  State<_Menu> createState() => _MenuState();
}

class _MenuState extends State<_Menu> {
  final TextEditingController _query = TextEditingController();

  /// The section shown on its own, or null for all of them.
  String? _only;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  /// How many rows the whole menu has, which is the fact that tells you the
  /// search is worth using. A bare magnifier over a list you cannot see the
  /// end of says nothing at all.
  int get _total =>
      widget.sections.fold(0, (int n, MenuSection s) => n + s.items.length);

  /// The sections as narrowed by the chip and the query, dropping any left
  /// with nothing in them — a heading over no rows is a worse answer than no
  /// heading.
  List<MenuSection> get _shown {
    final String query = _query.text.trim().toLowerCase();
    final List<MenuSection> narrowed = <MenuSection>[];
    for (final MenuSection section in widget.sections) {
      if (_only != null && section.name != _only) continue;
      final List<Food> items = query.isEmpty
          ? section.items
          : <Food>[
              for (final Food food in section.items)
                if (food.name.toLowerCase().contains(query)) food,
            ];
      if (items.isEmpty) continue;
      narrowed.add(MenuSection(name: section.name, items: items));
    }
    return narrowed;
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final double gutter = widget.gutter;
    if (widget.sections.isEmpty && widget.customization == null) {
      return Padding(
        padding: EdgeInsets.all(gutter * 2),
        child: Center(
          child: Text(
            'Nothing on this menu yet.',
            style: context.text.body.copyWith(color: colors.textSecondary),
          ),
        ),
      );
    }

    final List<MenuSection> sections = _shown;
    final List<String> names = <String>[
      for (final MenuSection section in widget.sections)
        if (section.name case final String name) name,
    ];

    // Search and the chips scroll with the menu rather than sitting above it
    // in a fixed header. Pinned, they overflowed: at 3x text on a 320pt phone
    // the field and the rail together are taller than what is left after the
    // app bar and the summary bar, so `Expanded` was handed a negative height
    // and the column spilled 814 points off the bottom. Dynamic type is
    // honoured, not capped (spec §6.3) — so the thing that gives is the
    // header's claim to always be on screen.
    return ListView(
      key: const Key('menu-list'),
      padding: EdgeInsets.fromLTRB(gutter, gutter, gutter, gutter * 3),
      children: <Widget>[
        // Whose menu this is, above the title rather than inside it — the
        // restaurant is not part of the name of the task (S19).
        IdentityLine(icon: Icons.storefront, name: widget.restaurant),
        const SizedBox(height: HearthSpacing.xs),
        Text(
          widget.customization == null
              ? 'Build your order'
              : 'Adjust the order',
          style: context.text.screenTitle,
        ),
        if (widget.intent case final LoggingIntent intent) ...<Widget>[
          const SizedBox(height: HearthSpacing.md),
          ContextStrip.forMeal(date: intent.date, slot: intent.slot),
        ],
        const SizedBox(height: HearthSpacing.lg),
        if (widget.customization case final Widget receipt) ...<Widget>[
          receipt,
          const SizedBox(height: HearthSpacing.lg),
          Text('Adjust menu items', style: context.text.sectionHeader),
        ],
        TextField(
          controller: _query,
          onChanged: (String _) => setState(() {}),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search, size: 20),
            // The count, not a bare "Search": on a 44-row menu the number
            // is the reason to type rather than scroll.
            hintText: 'Search $_total items',
            suffixIcon: _query.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    tooltip: 'Clear the search',
                    onPressed: () => setState(_query.clear),
                  ),
          ),
        ),
        if (names.length > 1) ...<Widget>[
          const SizedBox(height: HearthSpacing.sm),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                for (final String name in names)
                  Padding(
                    padding: const EdgeInsets.only(right: HearthSpacing.sm),
                    child: FilterChip(
                      label: Text(name),
                      selected: _only == name,
                      // Choosing the one already chosen puts the whole menu
                      // back, so the rail is never a state you cannot leave.
                      onSelected: (bool _) =>
                          setState(() => _only = _only == name ? null : name),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: HearthSpacing.md),
        if (sections.isEmpty)
          _NoMatches(
            query: _query.text,
            section: _only,
            // Widening before clearing: with a section chosen, the likeliest
            // next thing is the same search over the whole menu, not
            // starting again.
            onWiden: _only == null ? null : () => setState(() => _only = null),
            onClear: () => setState(() {
              _query.clear();
              _only = null;
            }),
            gutter: gutter,
          )
        else
          ..._rows(context, sections),
      ],
    );
  }

  /// The sections, as children of the one list everything lives in.
  List<Widget> _rows(BuildContext context, List<MenuSection> sections) {
    return <Widget>[
      for (final MenuSection section in sections) ...<Widget>[
        // A section with no name is the items the sheet never grouped.
        // Shown without a heading rather than under one Hearth invented.
        if (section.name case final String name) ...<Widget>[
          Padding(
            padding: const EdgeInsets.only(
              top: HearthSpacing.sm,
              bottom: HearthSpacing.sm,
            ),
            // Keyed, because the section's name is now on screen twice —
            // as this heading and as its jump chip — and a test reaching
            // for "Beans" should not have to know which order they are in.
            child: Text(
              name,
              key: Key('menu-section-$name'),
              style: context.text.sectionHeader,
            ),
          ),
        ],
        for (final Food food in section.items) ...<Widget>[
          _MenuRow(
            food: food,
            lockedReason: widget.lockedReasons[food.id],
            count: widget.picks[food.id],
            canPick: !food.isModifier || widget.hasSomethingToApplyTo,
            canRemove: widget.canRemove(food),
            onToggle: () => widget.onToggle(food),
            onRemove: () => widget.onRemove(food),
            onCount: (double count) => widget.onCount(food, count),
          ),
          const SizedBox(height: HearthSpacing.sm),
        ],
      ],
    ];
  }
}

/// The orders this household already has here (review N03).
///
/// Logging reviews a personal portion; customizing creates a new variation;
/// Details keeps the saved recipe available without entering either flow.
class _UsualOrders extends StatelessWidget {
  const _UsualOrders({
    required this.orders,
    required this.onLog,
    required this.onCustomize,
  });

  final List<Recipe> orders;
  final ValueChanged<Recipe> onLog;
  final ValueChanged<Recipe> onCustomize;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceSunken,
        borderRadius: BorderRadius.circular(HearthRadius.md),
      ),
      padding: const EdgeInsets.all(HearthSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Your usual orders', style: context.text.sectionHeader),
          const SizedBox(height: HearthSpacing.sm),
          for (final Recipe order in orders)
            Padding(
              padding: const EdgeInsets.only(bottom: HearthSpacing.xs),
              child: Material(
                color: colors.surface,
                borderRadius: BorderRadius.circular(HearthRadius.sm),
                child: Padding(
                  padding: const EdgeInsets.all(HearthSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(order.title, style: context.text.ingredient),
                      const SizedBox(height: HearthSpacing.sm),
                      Wrap(
                        spacing: HearthSpacing.sm,
                        runSpacing: HearthSpacing.sm,
                        children: <Widget>[
                          Semantics(
                            label: order.title,
                            child: FilledButton(
                              key: Key('usual-log-${order.id}'),
                              onPressed: () => onLog(order),
                              child: const Text('Log this'),
                            ),
                          ),
                          Semantics(
                            label: order.title,
                            child: OutlinedButton(
                              key: Key('usual-customize-${order.id}'),
                              onPressed: () => onCustomize(order),
                              child: const Text('Customize'),
                            ),
                          ),
                          Semantics(
                            label: order.title,
                            child: TextButton(
                              key: Key('usual-details-${order.id}'),
                              onPressed: () =>
                                  context.push('/recipe/${order.id}'),
                              child: const Text('Details'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// What is picked, what it comes to, and the way on (review §7.6).
///
/// Sticky rather than floating: the count was the whole of what the old
/// button said, and a running total is the fact that changes as you pick.
class _SelectedBar extends StatelessWidget {
  const _SelectedBar({
    required this.restaurant,
    required this.picks,
    required this.onReview,
    required this.onOpen,
  });

  /// Said out loud on the bar, because the scope is the thing a builder
  /// cannot show by omission: a list with no groceries in it looks exactly
  /// like a list whose groceries have not loaded yet (F03, F04).
  final String restaurant;

  final List<MenuPick> picks;
  final VoidCallback onReview;
  final VoidCallback onOpen;

  /// Rows the chain never published a figure for.
  ///
  /// Counted out loud rather than summed as zero: a total that quietly
  /// under-reports is worse than one that says how much of itself is missing
  /// (spec §5.5's flag-don't-guess).
  int get _unknown =>
      picks.where((MenuPick p) => p.food.defaultServing == null).length;

  double get _kcal => picks.fold(0, (double sum, MenuPick pick) {
    final ServingOption? serving = pick.food.defaultServing;
    if (serving == null) return sum;
    return sum + MacroCalculator.forServings(serving, pick.count).kcal;
  });

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final int n = picks.length;
    final String counted =
        '$n ${n == 1 ? 'item' : 'items'} · '
        '${_kcal.round()} kcal';
    final String said = _unknown == 0
        ? counted
        : '$counted + $_unknown unknown';
    final String scope = 'Only foods from $restaurant are offered here.';

    final Widget summary = InkWell(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(HearthRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: HearthSpacing.sm),
        child: Column(
          // Sized to its two lines. A Row gives its children an unbounded
          // cross axis, and a `max` Column in one takes everything — which in
          // the `bottomNavigationBar` slot meant the bar ate the body and the
          // menu laid out at zero height the moment anything was picked.
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(said, style: context.text.body),
            Text(
              'Tap to see them',
              style: context.text.metadata.copyWith(color: colors.textMuted),
            ),
          ],
        ),
      ),
    );

    // What it opens is the review screen, and nothing is written until you
    // get there (rule 4). "Build" named the machinery; the number says what
    // is about to be reviewed without the bar having to be read twice.
    final Widget action = AmountAction(
      key: const Key('restaurant-review-order'),
      label: 'Review order',
      amount: _unknown == 0 ? '${_kcal.round()} cal' : null,
      onPressed: onReview,
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        border: Border(top: BorderSide(color: colors.outline)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(HearthSpacing.md),
          // Side by side where they fit, stacked where they do not. At three
          // times the text on a 320pt phone the summary and the button want
          // 191 points more width than the screen has, and a Row simply
          // overflows — dynamic type is honoured, not capped (spec §6.3).
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints box) {
                  final double wanted =
                      _widthOf(context, said) +
                      _widthOf(context, 'Review order');
                  if (wanted + HearthSpacing.xl * 2 <= box.maxWidth) {
                    return Row(
                      children: <Widget>[
                        Expanded(child: summary),
                        const SizedBox(width: HearthSpacing.md),
                        Flexible(child: action),
                      ],
                    );
                  }
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      summary,
                      const SizedBox(height: HearthSpacing.sm),
                      action,
                    ],
                  );
                },
              ),
              const SizedBox(height: HearthSpacing.xs),
              Text(
                scope,
                style: context.text.metadata.copyWith(color: colors.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// How wide [text] wants to be in the body style, so the bar can decide
  /// whether it has room for two things beside each other.
  static double _widthOf(BuildContext context, String text) {
    final TextPainter painter = TextPainter(
      text: TextSpan(text: text, style: context.text.body),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final double width = painter.width;
    // A laid-out paragraph holds native resources until it is released, and
    // this runs twice on every build of the bar — which is every pick, every
    // unpick and every change of portion.
    painter.dispose();
    return width;
  }
}

/// The picks, listed, so the meal can be checked without the menu.
class _PickedSheet extends StatelessWidget {
  const _PickedSheet({required this.picks, required this.onDrop});

  final List<MenuPick> picks;
  final ValueChanged<Food> onDrop;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(HearthSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('What you picked', style: context.text.sectionHeader),
            const SizedBox(height: HearthSpacing.md),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: <Widget>[
                  for (final MenuPick pick in picks)
                    Padding(
                      padding: const EdgeInsets.only(bottom: HearthSpacing.sm),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  pick.food.name,
                                  style: context.text.ingredient,
                                ),
                                Text(
                                  pick.portionLabel,
                                  style: context.text.metadata.copyWith(
                                    color: colors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => onDrop(pick.food),
                            tooltip: 'Drop ${pick.food.name}',
                            icon: const Icon(Icons.close, size: 20),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What a search that found nothing says.
///
/// Named rather than folded into the list, because "no rows" and "no menu"
/// are different facts and the empty menu above already has its own sentence.
/// Offers the way out as a control, not as advice: the state it is in is one
/// the screen put you in.
class _NoMatches extends StatelessWidget {
  const _NoMatches({
    required this.query,
    required this.section,
    required this.onWiden,
    required this.onClear,
    required this.gutter,
  });

  final String query;

  /// The section the list is narrowed to, if any. Named in the sentence
  /// because without it the sentence is false: filtered to Dressings, a
  /// search for guacamole said "nothing on this menu matches" — and the menu
  /// has guacamole, one section over.
  final String? section;

  /// Widen to the whole menu, keeping the search. Null when there is no
  /// section to widen out of.
  final VoidCallback? onWiden;

  final VoidCallback onClear;
  final double gutter;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final String typed = query.trim();
    final String? within = section;
    final String said;
    if (typed.isEmpty) {
      said = 'Nothing is left in ${within ?? 'this menu'}.';
    } else if (within == null) {
      said = 'Nothing on this menu matches "$typed".';
    } else {
      said = 'Nothing in $within matches "$typed".';
    }

    return Padding(
      padding: EdgeInsets.all(gutter * 2),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(Icons.search_off, size: 36, color: colors.textMuted),
          const SizedBox(height: HearthSpacing.md),
          Text(
            said,
            style: context.text.body.copyWith(color: colors.textSecondary),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: HearthSpacing.md),
          if (onWiden case final VoidCallback widen)
            TextButton(
              onPressed: widen,
              child: const Text('Search the whole menu'),
            ),
          TextButton(onPressed: onClear, child: const Text('Show everything')),
        ],
      ),
    );
  }
}

/// One thing on the menu, with how many of it.
class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.food,
    required this.count,
    required this.canPick,
    required this.canRemove,
    required this.onToggle,
    required this.onRemove,
    required this.onCount,
    this.lockedReason,
  });

  final Food food;
  final String? lockedReason;

  /// Null when this one is not picked. Negative when it is being taken out of
  /// the meal rather than put in (spec §5.2).
  final double? count;

  /// False for a modifier with nothing yet to apply to. Shown greyed with the
  /// reason rather than hidden: a row that disappears and reappears as you
  /// pick is harder to understand than one that says why it is waiting.
  final bool canPick;

  /// Whether this component can be taken out — which needs something else
  /// real to take it out of, for the same reason a modifier does.
  final bool canRemove;

  final VoidCallback onToggle;
  final VoidCallback onRemove;
  final ValueChanged<double> onCount;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final double? picked = count;
    final bool isPicked = picked != null;
    final bool isRemoved = (picked ?? 0) < 0;
    final bool stacked = MediaQuery.textScalerOf(context).scale(16) > 20;
    final MenuPick pick = MenuPick(food: food, count: picked ?? 1);
    final ServingOption? serving = food.defaultServing;
    // What you are actually having, not the serving *and* what you are having
    // beside it. A picked half-scoop read "2.0000000088184904 oz · 4 oz · 65
    // kcal", which is two portions and a float for one line of one item.
    final double kcal = serving == null
        ? 0
        : MacroCalculator.forServings(serving, picked ?? 1).kcal;
    // A minus sign in the text, not a colour: a deduction has to read as one
    // to a screen reader and on a monochrome display (§6.3). `−` is the real
    // minus, which is what a number this size deserves next to a portion.
    final String calories = kcal < 0
        ? '−${kcal.abs().round()} kcal'
        : '${kcal.round()} kcal';
    final String portion = serving == null
        ? ''
        : '${isPicked ? pick.portionLabel : serving.label} · $calories';
    // The same sentence for both kinds of deduction, because they read the
    // same way to somebody eating: one is the chain's own row, the other is
    // an ordinary row picked backwards.
    final String? deduction = food.isModifier
        ? (canPick ? 'Takes away' : 'Takes away — pick something first')
        : isRemoved
        ? 'Taking it out'
        : null;

    return Material(
      // `selectedSurface`, not `surfaceElevated`: the boards draw one
      // raised paper, so in light mode `surfaceElevated` *is* `surface`
      // and this pair said nothing at all. The accent border below and the
      // `selected` flag carried the state on their own, which is why it
      // went unnoticed — the fill is the third cue, and it is now the
      // colour board B gives a chosen row.
      color: isPicked ? colors.selectedSurface : colors.surface,
      borderRadius: BorderRadius.circular(HearthRadius.md),
      child: InkWell(
        // Unpicking is always allowed. A modifier can end up picked with
        // nothing left to apply to — the menu is watched and the picks are
        // not, so a partner can delete the burger out from under it — and a
        // row that cannot be tapped would leave no way out of that.
        onTap: lockedReason == null && (canPick || isPicked) ? onToggle : null,
        borderRadius: BorderRadius.circular(HearthRadius.md),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(HearthRadius.md),
            border: Border.all(
              color: isPicked ? colors.accent : colors.outline,
            ),
          ),
          padding: const EdgeInsets.all(HearthSpacing.md),
          child: Flex(
            direction: stacked ? Axis.vertical : Axis.horizontal,
            crossAxisAlignment: stacked
                ? CrossAxisAlignment.stretch
                : CrossAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Flexible(
                flex: stacked ? 0 : 1,
                child: Semantics(
                  // One thing to a screen reader: a checkbox, a name and a
                  // portion read separately is three announcements for one
                  // row (§6.3). Only what the row *says*, though — the
                  // controls beside it keep their own labels, or a screen
                  // reader would be told the row is tappable and never told
                  // there is a way to take the component out of it.
                  label:
                      '${food.name}'
                      '${deduction == null ? '' : ', $deduction'}'
                      '${portion.isEmpty ? '' : ', $portion'}',
                  // Only where the row can actually be picked. A modifier
                  // waiting for something to apply to has no tap, and a node
                  // that announces itself as selected-or-not and then cannot
                  // be activated tells a screen-reader user they made the
                  // mistake (§6.3). Unselectable, it is a line of text
                  // saying what it is waiting for, which is the truth.
                  selected: lockedReason == null && (canPick || isPicked)
                      ? isPicked
                      : null,
                  excludeSemantics: true,
                  child: Row(
                    children: <Widget>[
                      // Icon as well as colour, never colour alone (§6.3).
                      Icon(
                        isRemoved
                            ? Icons.do_not_disturb_on_outlined
                            : isPicked
                            ? Icons.check_circle
                            : food.isModifier
                            ? Icons.remove_circle_outline
                            : Icons.circle_outlined,
                        size: 20,
                        color: isPicked ? colors.accent : colors.textMuted,
                      ),
                      const SizedBox(width: HearthSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              food.name,
                              style: context.text.ingredient.copyWith(
                                color: canPick ? null : colors.textMuted,
                              ),
                            ),
                            if (portion.isNotEmpty) ...<Widget>[
                              const SizedBox(height: HearthSpacing.xxs),
                              Text(
                                portion,
                                style: context.text.metadata.copyWith(
                                  color: colors.textMuted,
                                ),
                              ),
                            ],
                            // In words, so a deduction reads as one without
                            // the colour or the icon (§6.3) — and for a
                            // modifier, why it is waiting, rather than a row
                            // that silently does nothing when tapped.
                            if (deduction case final String said) ...<Widget>[
                              const SizedBox(height: HearthSpacing.xxs),
                              Text(
                                said,
                                style: context.text.metadata.copyWith(
                                  color: colors.textMuted,
                                ),
                              ),
                            ],
                            if (lockedReason case final String reason)
                              Text(reason, style: context.text.metadata),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // "No lettuce": the published burger already counted it, so the
              // ordinary row comes out of the meal instead of going in. Never
              // on a modifier, which is a deduction already, and never on
              // something already picked — unpick it first, which is the one
              // tap that says what it does.
              // And never on a row the sheet gave no portion — see
              // [RestaurantMenu.canBeTakenOut], which is where both rules
              // live so this screen and the domain cannot disagree.
              // "No lettuce" — only once there is something for it to come
              // off, which is the same question `_remove` guards with.
              //
              // This reverses an earlier decision that kept it on every row,
              // greyed, with "pick something first" in its tooltip: the
              // reasoning was that a control which comes and goes is harder
              // to follow than one saying what it waits for. True of the
              // modifier *rows*, which say it in visible words. Not true
              // here — a tooltip is invisible without a screen reader or a
              // hover no phone has, so the waiting state was mute. What it
              // did have was width: at 2x text it took enough to wrap a
              // three-word item name onto three lines (review §7.6).
              if (RestaurantMenu.canBeTakenOut(food) &&
                  lockedReason == null &&
                  !isPicked &&
                  canRemove) ...<Widget>[
                SizedBox(
                  width: stacked ? 0 : HearthSpacing.sm,
                  height: stacked ? HearthSpacing.sm : 0,
                ),
                IconButton(
                  onPressed: onRemove,
                  visualDensity: VisualDensity.compact,
                  // Named, not "take it out": read on its own by a screen
                  // reader it would be a control with no subject.
                  tooltip: 'Take ${food.name} out',
                  icon: const Icon(Icons.do_not_disturb_on_outlined, size: 20),
                ),
              ],
              // Only where there is something to count. An unpicked row
              // showing a stepper invites setting a number on a thing you
              // have not said you had.
              // And never for a modifier, which is one or none: the
              // deduction is for taking the bun off, and there is only one
              // bun.
              if (isPicked &&
                  !food.isModifier &&
                  lockedReason == null) ...<Widget>[
                SizedBox(
                  width: stacked ? 0 : HearthSpacing.sm,
                  height: stacked ? HearthSpacing.sm : 0,
                ),
                _Stepper(
                  count: picked,
                  removing: isRemoved,
                  onChanged: onCount,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Half, one, one and a half, two — how much of a served portion you had.
///
/// Quarters would be false precision against a scoop, and anything above a
/// few is not a portion but a second meal.
///
/// A portion being taken out of the meal is counted the same way, on its
/// magnitude: two slices of cheese off a double is −2, and the buttons say
/// "more" and "less" of what is being taken out rather than walking a number
/// up through zero and out the other side.
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.count,
    required this.onChanged,
    this.removing = false,
  });

  /// Signed: negative when this component is being taken out.
  final double count;
  final bool removing;
  final ValueChanged<double> onChanged;

  static const double _step = 0.5;
  static const double _max = 4;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final double portions = count.abs();
    final String number = QuantityFormat.count(portions);
    // The real minus again, in the text, so "−1×" cannot be mistaken for "1×"
    // by anybody reading or hearing it (§6.3).
    final String label = removing ? '−$number×' : '$number×';
    void set(double next) => onChanged(removing ? -next : next);

    // A disabled `IconButton` does not take the tap. It falls through to
    // whatever is behind it — here the row's own `InkWell`, which unpicks the
    // item — so "One less" at half a portion deleted the burger from the
    // meal, and "One more" at four did the same. The same mechanism the
    // take-out button beside this one already works around, and the reason it
    // is enabled even when it will refuse.
    //
    // Swallowed rather than worked around, because a stepper at its limit
    // *should* be disabled: Material greys it and a screen reader says so,
    // which is a truer answer than a button that looks live and declines.
    // This stops the tap at the stepper instead, including in the gaps
    // between the buttons.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            onPressed: portions <= _step ? null : () => set(portions - _step),
            visualDensity: VisualDensity.standard,
            tooltip: removing ? 'Take out less' : 'One less',
            icon: const Icon(Icons.remove_circle_outline, size: 20),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 34),
            child: Text(
              label,
              softWrap: false,
              textAlign: TextAlign.center,
              style: context.text.ingredient.copyWith(
                color: colors.textPrimary,
              ),
            ),
          ),
          IconButton(
            onPressed: portions >= _max ? null : () => set(portions + _step),
            visualDensity: VisualDensity.standard,
            tooltip: removing ? 'Take out more' : 'One more',
            icon: const Icon(Icons.add_circle_outline, size: 20),
          ),
        ],
      ),
    );
  }
}
