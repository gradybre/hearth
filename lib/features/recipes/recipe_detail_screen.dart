import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/theme/hearth_typography.dart';
import '../../app/widgets/centred_message.dart';
import '../../app/widgets/recipe_art.dart';
import '../../app/widgets/undo_snackbar.dart';
import '../../data/repositories/plan_repository.dart';
import '../../data/repositories/shopping_repository.dart';
import '../../domain/format/food_quantity_format.dart';
import '../../domain/format/quantity_format.dart';
import '../../domain/measurement/measurement_review.dart';
import '../../domain/models/food.dart';
import '../../domain/models/recipe.dart';
import '../../domain/planning/meal_plan.dart';
import '../../domain/recipes/ingredient_consolidator.dart';
import '../../domain/recipes/macro_calculator.dart';
import '../../domain/recipes/recipe_artwork.dart';
import '../../domain/recipes/recipe_scaler.dart';
import '../../domain/units/quantity.dart';
import '../shopping/add_to_list_sheet.dart';
import 'collections_sheet.dart';
import 'cook_along_screen.dart';
import 'recipe_draft.dart';
import 'recipe_icon.dart';
import 'recipe_library_screen.dart';
import 'recipe_nutrition_receipt.dart';
import 'recipe_photo.dart';
import 'recipe_plan_sheet.dart';
import 'scale_control.dart';
import 'step_amounts.dart';
import 'timer_bar.dart';

/// Reading a recipe (spec §5.2).
///
/// In read mode the screen shows ingredients and directions and little else —
/// the reader is ruthlessly focused, because this is what you look at with
/// flour on your hands.
class RecipeDetailScreen extends ConsumerStatefulWidget {
  const RecipeDetailScreen({
    required this.recipeId,
    this.embedded = false,
    super.key,
  });

  final String recipeId;

  /// Whether this is the library's detail pane rather than a pushed screen.
  ///
  /// The only thing it changes is the back arrow. Everything else about
  /// reading a recipe is the same in both places, and a pane that quietly
  /// dropped a control would make the desktop the lesser of the two.
  final bool embedded;

  @override
  ConsumerState<RecipeDetailScreen> createState() => _RecipeDetailScreenState();
}

class _RecipeDetailScreenState extends ConsumerState<RecipeDetailScreen> {
  /// Held here rather than in the body, because the Cook button is not in the
  /// body.
  ///
  /// It used to live in `_RecipeBodyState`, one level below the Scaffold's
  /// floatingActionButton — so scaling a recipe to 2x and tapping Cook handed
  /// cook-along the recipe as written. Brendan doubled a turkey bowl, saw
  /// 2 lb on the page, and was told to brown 1 lb. Scaling is a way of
  /// reading a recipe (§5.2), and cooking is reading it.
  double? _target;
  bool _actionBusy = false;

  @override
  Widget build(BuildContext context) {
    final String recipeId = widget.recipeId;
    final HearthColors colors = context.colors;
    final AsyncValue<Recipe?> recipe = ref.watch(recipeByIdProvider(recipeId));
    final Recipe? available = _availableFrom(recipe);
    final Map<String, Food> foods = <String, Food>{
      for (final Food food
          in ref.watch(foodLibraryProvider).value ?? const <Food>[])
        food.id: food,
    };

    // In the page, always. Board B draws Start cooking, Plan and Edit
    // recipe directly under the recipe's name, where they read as things
    // to do with *this* recipe; a docked footer reads as the screen's
    // chrome and sat below the fold of attention entirely. It used to be
    // a footer except at large text, where a three-row bar would have
    // left almost no recipe to read — that reasoning is now the rule for
    // every size.
    //
    // What still depends on text size is the shape: a row of words with
    // rules between them, or a stacked column of buttons.
    final bool stackActions = MediaQuery.textScalerOf(context).scale(14) > 21;
    Widget actions(Recipe original) => _RecipeActions(
      busy: _actionBusy,
      eatenOut: original.isEatenOut,
      onCook: original.allSteps.isEmpty ? null : () => _cook(original),
      onPlan: () => _plan(original),
      onShop: () => _shop(original, foods),
      stacked: stackActions,
      onEdit: () => context.push('/recipe/$recipeId/edit'),
    );

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        // Nothing to go back to in a pane: the list it was opened from is
        // beside it, still on the screen.
        automaticallyImplyLeading: !widget.embedded,
        title: const SizedBox.shrink(),
        actions: <Widget>[
          // The heart and Edit are not here any more: board B draws the
          // heart beside the recipe's name and Edit in the row of actions
          // under it, and drawing either twice is worse than drawing it
          // in the wrong place. Cookbooks and Duplicate stay — the board
          // has no bar at all to put them in, so they inherit.
          if (available != null) ...<Widget>[
            IconButton(
              icon: const Icon(Icons.menu_book_outlined),
              tooltip: 'Cookbooks',
              onPressed: () {
                if (_currentRecipe == null) return;
                showCollectionsSheet(context, recipeId: recipeId);
              },
            ),
            // "My usual bowl, but no rice" is a different meal, not an edit.
            // Opens the copy unsaved, so the rename and the change happen
            // before anything is written (spec §5.2).
            IconButton(
              icon: const Icon(Icons.content_copy_outlined),
              tooltip: 'Duplicate this recipe',
              onPressed: () {
                final Recipe? current = _currentRecipe;
                if (current == null) return;
                context.push(
                  '/recipe/new',
                  extra: RecipeDraft.fromRecipe(current).asCopy(),
                );
              },
            ),
            const SizedBox(width: HearthSpacing.sm),
          ],
        ],
      ),
      body: recipe.when(
        skipLoadingOnRefresh: false,
        loading: () => const Center(
          child: CircularProgressIndicator(semanticsLabel: 'Loading recipe'),
        ),
        error: (Object error, StackTrace stack) => _RecipeUnavailable(
          failed: true,
          onRetry: () => ref.invalidate(recipeByIdProvider(recipeId)),
        ),
        data: (Recipe? loaded) => loaded == null || loaded.isDeleted
            ? const _RecipeUnavailable()
            : _RecipeBody(
                recipe: loaded,
                foods: foods,
                target: _target,
                onScaled: (double? value) => setState(() => _target = value),
                actions: actions(loaded),
              ),
      ),
      // The recipe screen is pushed above the shell, so it does not get the
      // shell's timer bar. Without this, opening a recipe mid-cook is the one
      // place a running timer would drop out of sight.
      bottomNavigationBar: const Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[CookTimerBar()],
      ),
    );
  }

  static Recipe? _availableFrom(AsyncValue<Recipe?> value) {
    if (value.isLoading || value.hasError) return null;
    final Recipe? loaded = value.value;
    return loaded == null || loaded.isDeleted ? null : loaded;
  }

  /// A callback can outlive the frame that supplied it. Recheck the current
  /// record before opening any action from a now-unavailable recipe.
  Recipe? get _currentRecipe => mounted
      ? _availableFrom(ref.read(recipeByIdProvider(widget.recipeId)))
      : null;

  /// The recipe as the reader has it, scaled or not.
  ///
  /// A recipe with no yield cannot be scaled to one, and `RecipeScaler` says
  /// so by throwing — so the guard here is the same one the body applies
  /// before offering the control at all.
  Recipe _scaled(Recipe recipe) {
    final double? target = _target;
    if (target == null ||
        !target.isFinite ||
        !recipe.servings.isFinite ||
        recipe.servings <= 0) {
      return recipe;
    }
    return RecipeScaler.toServings(recipe, target).recipe;
  }

  void _cook(Recipe original) {
    if (_actionBusy || original.isEatenOut || _currentRecipe == null) return;
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        // A scaled value snapshot: changes on another device cannot change
        // the recipe halfway through cooking it.
        builder: (BuildContext context) =>
            CookAlongScreen(recipe: _scaled(original)),
      ),
    );
  }

  Future<void> _runAction(Future<void> Function() action) async {
    if (_actionBusy) return;
    _setActionBusy(true);
    try {
      await action();
    } finally {
      _setActionBusy(false);
    }
  }

  void _setActionBusy(bool value) {
    // The app's snackbar can remain visible after this route is popped.
    // Its reviewed Undo/Retry still works, but there is no page to rebuild.
    if (mounted) {
      setState(() => _actionBusy = value);
    } else {
      _actionBusy = value;
    }
  }

  Future<void> _plan(Recipe original) async {
    if (_actionBusy || _currentRecipe == null) return;
    final PlanRepository plans = ref.read(planRepositoryProvider);
    final _ActionFeedback feedback = _ActionFeedback(context);
    await _runAction(() async {
      final RecipePlanSelection? selection = await showRecipePlanSheet(
        context,
        recipe: original,
      );
      if (selection != null) {
        await _savePlan(plans, feedback, original, selection);
      }
    });
  }

  Future<void> _savePlan(
    PlanRepository plans,
    _ActionFeedback feedback,
    Recipe original,
    RecipePlanSelection selection,
  ) async {
    if (!feedback.requireCurrent()) return;
    try {
      if (!await feedback.requireAvailableRecipe(original.id)) return;
      final MealPlanEntry added = await plans.add(
        date: selection.date,
        slot: selection.slot,
        refType: PlanRefType.recipe,
        refId: original.id,
        servings: selection.servings,
        // No logged macros: planning is never a claim that this was eaten.
      );
      if (!feedback.isCurrent) return;
      feedback.refreshPlan();
      showUndoSnackBar(
        feedback.messenger,
        stackedAction: true,
        message:
            'Added to My plan · ${selection.slot.label} · '
            '${feedback.localizations.formatMediumDate(selection.date)}',
        onUndo: () => _undoPlan(plans, feedback, added.id),
      );
    } on Object {
      feedback.show(
        'Could not add to My plan. Your choices are kept for retry.',
        action: SnackBarAction(
          label: 'Retry',
          onPressed: () =>
              _runAction(() => _savePlan(plans, feedback, original, selection)),
        ),
      );
    }
  }

  Future<void> _undoPlan(
    PlanRepository plans,
    _ActionFeedback feedback,
    String entryId,
  ) => _runAction(() async {
    if (!feedback.requireCurrent()) return;
    try {
      // Only the new entry's id. Another portion of this same recipe is a
      // separate decision and must survive this Undo.
      await plans.removeEntry(entryId);
      feedback.refreshPlan();
      feedback.show('Removed from My plan.');
    } on Object {
      feedback.show(
        'Could not undo that plan addition.',
        action: SnackBarAction(
          label: 'Retry',
          onPressed: () => _undoPlan(plans, feedback, entryId),
        ),
      );
    }
  });

  Future<void> _shop(Recipe original, Map<String, Food> foods) async {
    if (_actionBusy || original.isEatenOut || _currentRecipe == null) return;
    final ShoppingRepository shopping = ref.read(shoppingRepositoryProvider);
    final _ActionFeedback feedback = _ActionFeedback(context);
    await _runAction(() async {
      final ListAddition? addition = await showAddToListSheet(
        context,
        recipes: <Recipe>[original],
        foods: foods.values.toList(growable: false),
        recipe: original,
        servings: _target ?? original.servings,
      );
      if (addition is RecipeAddition) {
        await _saveShopping(shopping, feedback, addition, foods);
      }
    });
  }

  Future<void> _saveShopping(
    ShoppingRepository shopping,
    _ActionFeedback feedback,
    RecipeAddition addition,
    Map<String, Food> foods,
  ) async {
    if (!feedback.requireCurrent()) return;
    final String? issue = recipeShoppingIssue(
      addition.recipe,
      servings: addition.servings,
    );
    if (issue != null) {
      feedback.show(issue);
      return;
    }
    try {
      if (!await feedback.requireAvailableRecipe(addition.recipe.id)) return;
      await shopping.addRecipe(
        recipe: addition.recipe,
        servings: addition.servings,
        foods: foods,
      );
      if (!feedback.isCurrent) return;
      feedback.container.invalidate(shoppingListProvider);
      feedback.show(
        'Ingredients added to our shopping list.',
        action: SnackBarAction(
          label: 'View list',
          onPressed: () {
            if (feedback.requireCurrent()) feedback.router.go('/shopping');
          },
        ),
      );
    } on Object {
      feedback.show(
        'Could not add ingredients. Your amount is kept for retry.',
        action: SnackBarAction(
          label: 'Retry',
          onPressed: () => _runAction(
            () => _saveShopping(shopping, feedback, addition, foods),
          ),
        ),
      );
    }
  }
}

/// App-level feedback outlives the detail route while its Undo/Retry is visible.
/// No callback keeps using a disposed route's context or WidgetRef.
class _ActionFeedback {
  _ActionFeedback(BuildContext context)
    : messenger = ScaffoldMessenger.of(context),
      container = ProviderScope.containerOf(context, listen: false),
      router = GoRouter.of(context),
      localizations = MaterialLocalizations.of(context) {
    _userId = container.read(currentUserIdProvider);
    _householdId = container.read(currentHouseholdIdProvider);
  }

  final ScaffoldMessengerState messenger;
  final ProviderContainer container;
  final GoRouter router;
  final MaterialLocalizations localizations;
  late final String _userId;
  late final String _householdId;

  bool get isCurrent =>
      messenger.mounted &&
      container.read(currentUserIdProvider) == _userId &&
      container.read(currentHouseholdIdProvider) == _householdId;

  bool requireCurrent() {
    if (isCurrent) return true;
    // SnackBarAction dismisses its bar after invoking the callback. With
    // accessible navigation that dismissal is immediate, so wait until it
    // finishes before presenting the explanation for this expired action.
    Future<void>.microtask(
      () => _show(
        'Your account or household changed. Open the recipe and try again.',
      ),
    );
    return false;
  }

  /// Review sheets and their Retry can outlive a library update or this route.
  /// Check availability without replacing the recipe/yield the person reviewed.
  Future<bool> requireAvailableRecipe(String recipeId) async {
    if (!requireCurrent()) return false;
    final Recipe? current = await container.read(
      recipeByIdProvider(recipeId).future,
    );
    if (!requireCurrent()) return false;
    if (current != null && !current.isDeleted) return true;
    show('This recipe is no longer available. Nothing was added.');
    return false;
  }

  void refreshPlan() {
    if (!isCurrent) return;
    container.invalidate(dayEntriesProvider);
    container.invalidate(weekEntriesProvider);
  }

  void show(String message, {SnackBarAction? action}) {
    if (!isCurrent) return;
    _show(message, action: action);
  }

  void _show(String message, {SnackBarAction? action}) {
    if (!messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: action == null
              ? Text(message)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(message),
                    Align(alignment: Alignment.centerRight, child: action),
                  ],
                ),
          // The action lives below the message to keep its full width.
          // Keep the same persistence as a native SnackBar.action.
          persist: action != null,
        ),
      );
  }
}

class _RecipeUnavailable extends StatelessWidget {
  const _RecipeUnavailable({this.failed = false, this.onRetry});

  final bool failed;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: CentredMessage(
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(
            failed ? 'Could not open this recipe' : 'Recipe unavailable',
            style: context.text.sectionHeader,
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: HearthSpacing.sm),
        Text(
          failed
              ? 'Try loading it again.'
              : 'This recipe is no longer available in the library. '
                    'Your plan and saved logs have not changed.',
          style: context.text.body,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: HearthSpacing.lg),
        if (onRetry != null) ...<Widget>[
          FilledButton(onPressed: onRetry, child: const Text('Retry')),
          const SizedBox(height: HearthSpacing.sm),
        ],
        OutlinedButton(
          onPressed: () => Navigator.of(context).maybePop(),
          child: const Text('Go back'),
        ),
      ],
    ),
  );
}

/// What you can do with the recipe, in a row under its name.
///
/// The templates draw one filled button and the rest as words, divided by
/// thin vertical rules — a bar of equal outlined buttons made three
/// different jobs look like one choice between three, when cooking is the
/// thing and planning and shopping are errands you run against it.
///
/// It falls back to a stacked column of full-width buttons at large text or
/// on a narrow pane, where the rules have nothing to divide.
class _RecipeActions extends StatelessWidget {
  const _RecipeActions({
    required this.busy,
    required this.eatenOut,
    required this.onCook,
    required this.onPlan,
    required this.onShop,
    required this.onEdit,
    required this.stacked,
  });

  final bool busy;
  final bool eatenOut;
  final VoidCallback? onCook;
  final VoidCallback onPlan;
  final VoidCallback onShop;

  /// Board B's third action, which used to be a text button in the app
  /// bar. Editing is a thing you do to this recipe, and it belongs beside
  /// the other two.
  final VoidCallback onEdit;

  final bool stacked;

  /// Roughly what one action needs on a line of its own, label and mark
  /// and the rule beside it. Below this times the number of actions the
  /// row is squeezing rather than laying out.
  static const double _rowNeeds = 150;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final bool canCook = !eatenOut && onCook != null;

    final Widget cook = FilledButton.icon(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, HearthTouch.minTarget),
        padding: const EdgeInsets.symmetric(horizontal: HearthSpacing.lg),
      ),
      onPressed: busy ? null : onCook,
      icon: const Icon(Icons.soup_kitchen_outlined),
      label: const Text('Start cooking'),
    );
    final Widget plan = _Errand(
      icon: Icons.event_outlined,
      label: 'Plan',
      onPressed: busy ? null : onPlan,
    );
    // The templates draw three actions and Hearth has four: cook, plan,
    // shop, edit. Shop stays — it is the whole reason the shopping list
    // exists and there is no other door to it from a recipe — and edit
    // stays where it already is, an icon in the pane's own bar, rather
    // than being drawn twice.
    final Widget shop = _Errand(
      icon: Icons.shopping_basket_outlined,
      label: 'Shop',
      onPressed: busy ? null : onShop,
    );
    final Widget edit = _Errand(
      icon: Icons.edit_outlined,
      label: 'Edit',
      onPressed: busy ? null : onEdit,
    );

    final List<Widget> inRow = <Widget>[
      if (canCook) cook,
      plan,
      if (!eatenOut) shop,
      edit,
    ];

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) =>
          _build(context, colors, constraints, cook, plan, shop, inRow),
    );
  }

  Widget _build(
    BuildContext context,
    HearthColors colors,
    BoxConstraints constraints,
    Widget cook,
    Widget plan,
    Widget shop,
    List<Widget> inRow,
  ) {
    // The row needs room, and four actions on a phone do not have it.
    // Board B draws three across a 680pt reader; the same three plus
    // Edit across 390 squeezed the filled button to the width of its
    // own padding and set "Start cooking" as four stacked syllables.
    //
    // So the shape is chosen by what fits, not only by the text size:
    // a row where there is width for one, a column of full-width
    // buttons where there is not.
    final bool stacked =
        this.stacked || constraints.maxWidth < _rowNeeds * inRow.length;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (stacked)
          for (int i = 0; i < inRow.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: HearthSpacing.sm),
            // Stacked, the errands are buttons again: a bare word at the
            // full width of a phone does not read as something to press.
            if (identical(inRow[i], cook))
              cook
            else
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, HearthTouch.minTarget),
                ),
                onPressed: busy
                    ? null
                    : identical(inRow[i], plan)
                    ? onPlan
                    : identical(inRow[i], shop)
                    ? onShop
                    : onEdit,
                icon: Icon(
                  identical(inRow[i], plan)
                      ? Icons.event_outlined
                      : identical(inRow[i], shop)
                      ? Icons.shopping_basket_outlined
                      : Icons.edit_outlined,
                ),
                label: Text(
                  identical(inRow[i], plan)
                      ? 'Plan'
                      : identical(inRow[i], shop)
                      ? 'Shop'
                      : 'Edit',
                ),
              ),
          ]
        else
          Row(
            children: <Widget>[
              for (int i = 0; i < inRow.length; i++) ...<Widget>[
                if (i > 0)
                  Container(
                    width: 1,
                    height: HearthTouch.minTarget - HearthSpacing.md,
                    margin: const EdgeInsets.symmetric(
                      horizontal: HearthSpacing.sm,
                    ),
                    color: colors.outline,
                  ),
                // The filled action at its natural width; only the
                // errands beside it give way. Flexible on all four let
                // the row take its space out of the one thing that
                // should never shrink.
                if (identical(inRow[i], cook))
                  inRow[i]
                else
                  Flexible(child: inRow[i]),
              ],
            ],
          ),
        if (busy) ...<Widget>[
          const SizedBox(height: HearthSpacing.xs),
          const LinearProgressIndicator(
            semanticsLabel: 'Saving your selection',
          ),
        ],
      ],
    );
  }
}

/// An errand you run against the recipe — planned for a day, shopped for.
///
/// A word with a mark beside it rather than an outlined button, which is
/// what the templates draw and what keeps "Start cooking" the thing on the
/// row that looks like the thing to do.
class _Errand extends StatelessWidget {
  const _Errand({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    style: TextButton.styleFrom(
      foregroundColor: context.colors.textPrimary,
      // The floor is the tap target, never a fixed height: the label grows
      // with the text setting and the control grows with it (spec §6.3).
      minimumSize: const Size(0, HearthTouch.minTarget),
      padding: const EdgeInsets.symmetric(horizontal: HearthSpacing.sm),
    ),
    onPressed: onPressed,
    icon: Icon(icon, size: 20),
    label: Text(label, overflow: TextOverflow.ellipsis),
  );
}

class _RecipeBody extends StatefulWidget {
  const _RecipeBody({
    required this.recipe,
    required this.foods,
    required this.target,
    required this.onScaled,
    this.actions,
  });

  final Recipe recipe;
  final Map<String, Food> foods;

  /// The yield the reader has scaled to, owned by the screen so the Cook
  /// button can see it too.
  final double? target;
  final ValueChanged<double?> onScaled;
  final Widget? actions;

  @override
  State<_RecipeBody> createState() => _RecipeBodyState();
}

class _RecipeBodyState extends State<_RecipeBody> {
  /// Whether the ingredients are shown summed rather than by section.
  ///
  /// The same kind of state as [_target], and for the same reason: scaling and
  /// combining are both ways of *reading* the recipe, not edits of it —
  /// nothing is written, and reopening shows it as written (spec §5.2).
  bool _combined = false;
  bool _wholeDish = false;

  double get _targetServings => widget.target ?? widget.recipe.servings;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final HearthTextStyles text = context.text;
    final double gutter = MediaQuery.sizeOf(context).width >= 840
        ? HearthSpacing.gutterExpanded
        : HearthSpacing.gutterCompact;

    final Recipe original = widget.recipe;
    // A recipe with no yield cannot be scaled to a yield, and the scaler says
    // so by throwing. Offer the control only where it means something — which
    // a restaurant meal never is: you cannot make the burrito bowl bigger by
    // wanting to, and doubling one would silently double its macros against a
    // portion nobody served (spec §5.2).
    final bool scalable =
        original.servings.isFinite &&
        original.servings > 0 &&
        !original.isEatenOut;
    final ScaledRecipe? scaled = scalable
        ? RecipeScaler.toServings(original, _targetServings)
        : null;
    final Recipe recipe = scaled?.recipe ?? original;
    final RecipeMacros macros = MacroCalculator.forRecipe(
      recipe,
      foods: widget.foods,
    );
    // Picked from the title on every build, which is the whole point: it is
    // the half of the pair that can still be right after a rename.
    final RecipeArt titleArt = RecipeArt(
      artworkId: pickRecipeArtwork(
        title: original.title,
        tags: original.tags,
        cuisine: original.cuisine,
      ),
      size: 36,
    );

    return SafeArea(
      child: ListView(
        padding: EdgeInsets.fromLTRB(gutter, 0, gutter, gutter * 2),
        children: <Widget>[
          const SizedBox(height: HearthSpacing.sm),
          RecipePhoto(
            recipeId: original.id,
            width: double.infinity,
            height: 220,
          ),
          // Beside the title rather than above it. Here the sketch is a mark
          // on the page, not a hero image — the photo slot above already is
          // one — so unlike in the library the two do not compete and both
          // can show.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              // The house's drawing of the kind of thing this is, and only
              // then the recipe's own sketch — the same order the library
              // row uses, and for the same reason. Getting it the other way
              // round here is what made a renamed recipe keep its old
              // picture: the sketch was drawn once, at creation, and stored,
              // while the art is picked from the title every build. A salad
              // that stopped having chicken in it went on showing the
              // chicken on this screen long after the library had moved on.
              if (titleArt.hasArt) ...<Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: HearthSpacing.xs),
                  child: titleArt,
                ),
                const SizedBox(width: HearthSpacing.md),
              ] else if (RecipeIcon.canDraw(original.iconSvg)) ...<Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: HearthSpacing.xs),
                  child: RecipeIcon(svg: original.iconSvg, size: 36),
                ),
                const SizedBox(width: HearthSpacing.md),
              ],
              Expanded(child: Text(original.title, style: text.recipeTitle)),
              // Beside the name, where board B draws it, rather than in
              // the bar above. A heart in a row of bar icons is one of
              // four grey glyphs; beside the thing it marks it is the
              // one control the reader has.
              FavoriteButton(recipeId: original.id),
            ],
          ),
          const SizedBox(height: HearthSpacing.sm),
          // Body, not metadata. The boards set this line a short step
          // below the name — about 19 points against a 29-point title —
          // and at 12 it read as a caption under a headline.
          Text(
            _summary(recipe),
            style: text.body.copyWith(color: colors.textSecondary),
          ),
          if (widget.actions != null) ...<Widget>[
            const SizedBox(height: HearthSpacing.lg),
            widget.actions!,
          ],
          if (original.notes != null) ...<Widget>[
            const SizedBox(height: HearthSpacing.lg),
            Text(
              original.notes!,
              style: text.body.copyWith(color: colors.textSecondary),
            ),
          ],
          const SizedBox(height: HearthSpacing.xl),
          // A grouped recipe reads the way a cookbook writes one: each group
          // carries its own ingredients *and* its own method, rather than a
          // grouped shopping list followed by an undifferentiated wall of
          // steps (spec §5.2).
          //
          // An ungrouped recipe is unchanged — ingredients, then Directions —
          // because a single default section is visually transparent and must
          // never make a simple recipe look organised.
          // Only where there is something to combine. A recipe with one
          // section would offer a choice between a list and the same list.
          if (recipe.isGrouped) ...<Widget>[
            _IngredientView(
              combined: _combined,
              onChanged: (bool value) => setState(() => _combined = value),
            ),
            const SizedBox(height: HearthSpacing.lg),
          ],
          if (recipe.isGrouped && _combined) ...<Widget>[
            _IngredientsHeading(
              scalable: scalable,
              originalServings: original.servings,
              targetServings: _targetServings,
              onScaled: widget.onScaled,
            ),
            // Optional lines included, unlike the shopping list and the macro
            // total: a cook reading the list still has to see the chilli they
            // may or may not add.
            for (final ConsolidatedIngredient line
                in IngredientConsolidator.flatten(
                  recipe,
                  includeOptional: true,
                  foods: widget.foods,
                ))
              _CombinedRow(line: line, foods: widget.foods),
            const SizedBox(height: HearthSpacing.xl),
            // Method stays grouped either way. The sections are how the
            // cooking reads — and cook-along depends on a step knowing which
            // section's amounts it is talking about.
            for (final RecipeSection section in recipe.orderedSections)
              if (section.steps.isNotEmpty) ...<Widget>[
                Text(section.name, style: text.sectionHeader),
                const SizedBox(height: HearthSpacing.md),
                for (final RecipeStep step in section.orderedSteps)
                  _StepRow(
                    step: step,
                    section: section,
                    recipe: recipe,
                    foods: widget.foods,
                  ),
                const SizedBox(height: HearthSpacing.xl),
              ],
          ] else if (recipe.isGrouped)
            for (final (int index, RecipeSection section)
                in recipe.orderedSections.indexed) ...<Widget>[
              // On the first group only: it scales the whole recipe, not
              // the group it sits on, and one of them per section would
              // read as four separate yields.
              _IngredientsHeading(
                title: section.name,
                scalable: scalable && index == 0,
                originalServings: original.servings,
                targetServings: _targetServings,
                onScaled: widget.onScaled,
              ),
              for (final RecipeIngredient ingredient in section.ingredients)
                _IngredientRow(ingredient: ingredient, foods: widget.foods),
              if (section.steps.isNotEmpty) ...<Widget>[
                const SizedBox(height: HearthSpacing.md),
                for (final RecipeStep step in section.orderedSteps)
                  _StepRow(
                    step: step,
                    section: section,
                    recipe: recipe,
                    foods: widget.foods,
                  ),
              ],
              const SizedBox(height: HearthSpacing.xl),
            ]
          else ...<Widget>[
            // The ungrouped recipe had no heading at all — the list simply
            // started. That was defensible while nothing sat beside it,
            // and it is not now: the stepper needs a line to live on, and
            // the templates name the list.
            _IngredientsHeading(
              scalable: scalable,
              originalServings: original.servings,
              targetServings: _targetServings,
              onScaled: widget.onScaled,
            ),
            for (final RecipeIngredient ingredient in recipe.allIngredients)
              _IngredientRow(ingredient: ingredient, foods: widget.foods),
            if (recipe.allSteps.isNotEmpty) ...<Widget>[
              const SizedBox(height: HearthSpacing.xl),
              Text('Directions', style: text.sectionHeader),
              const SizedBox(height: HearthSpacing.md),
              // Walked per section even here: an ungrouped recipe has exactly
              // one, and a step needs to know which one it belongs to before
              // it can say how much of anything it uses.
              for (final RecipeSection section in recipe.orderedSections)
                for (final RecipeStep step in section.orderedSteps)
                  _StepRow(
                    step: step,
                    section: section,
                    recipe: recipe,
                    foods: widget.foods,
                  ),
            ],
          ],
          if (scaled != null && scaled.hasWarnings) ...<Widget>[
            const SizedBox(height: HearthSpacing.lg),
            ScalingNotes(warnings: scaled.warnings),
          ],
          // Last, and closed, which is board B: the reader ends on
          // "Nutrition per serving ›" under the ingredients rather than
          // opening with a block of figures between the recipe's name
          // and what is in it.
          //
          // Nothing is gone. Every nutrient, every contributor and both
          // bases are behind the disclosure, one tap from where they
          // were, and the row says which basis it is quoting before it
          // is opened.
          if (recipe.allIngredients.isNotEmpty) ...<Widget>[
            const SizedBox(height: HearthSpacing.lg),
            // Above the figures rather than below them, because it is the
            // reason the figures are short. A total that quietly omits four
            // lines is worse than one that says it is missing them.
            _MeasurementPrompt(recipeId: recipe.id),
            _NutritionDisclosure(
              // Keyed, so scaling the recipe does not shut it.
              //
              // It is the last child of a ListView whose length changes:
              // scaling to an awkward yield inserts ScalingNotes above
              // it, every child after that point shifts by one, and
              // without a key Flutter matches children by position and
              // type — so the open disclosure was rebuilt as a new one,
              // closed, with the figures somebody had just opened gone
              // from under the control they had pressed.
              key: const ValueKey<String>('recipe-nutrition-disclosure'),
              wholeDish: _wholeDish,
              child: RecipeNutritionSummary(
                recipe: recipe,
                macros: macros,
                wholeDish: _wholeDish,
                authoredRecipe: original,
                foods: widget.foods,
                onChanged: (bool value) => setState(() => _wholeDish = value),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _summary(Recipe recipe) {
    final List<String> parts = <String>[
      recipe.servings.isFinite && recipe.servings > 0
          ? 'Serves ${_number(recipe.servings)}'
          : 'Yield not set',
      if (recipe.prepTime != null) '${recipe.prepTime!.inMinutes} min prep',
      if (recipe.cookTime != null) '${recipe.cookTime!.inMinutes} min cook',
      if (recipe.cuisine != null) recipe.cuisine!,
    ];
    return parts.join('  ·  ');
  }
}

String _number(double value) => QuantityFormat.count(value);

/// "Nutrition per serving ›", and everything behind it.
///
/// Board B ends the reader with this line rather than opening with a
/// block of figures, and Brendan authorised the treatment. The rule is
/// that nothing is lost: the whole summary — every nutrient, the
/// contributors, both bases and the receipt — is one tap away and
/// announced as a disclosure, not hidden.
///
/// The heading says which basis it is quoting before it is opened, so a
/// closed row still answers "per serving or the whole dish?" — which is
/// the one thing a person would have to open it to find out.
class _NutritionDisclosure extends StatefulWidget {
  const _NutritionDisclosure({
    required this.wholeDish,
    required this.child,
    super.key,
  });

  final bool wholeDish;
  final Widget child;

  @override
  State<_NutritionDisclosure> createState() => _NutritionDisclosureState();
}

class _NutritionDisclosureState extends State<_NutritionDisclosure> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final String label = widget.wholeDish
        ? 'Nutrition for the whole dish'
        : 'Nutrition per serving';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          button: true,
          expanded: _open,
          label: label,
          onTap: () => setState(() => _open = !_open),
          excludeSemantics: true,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => setState(() => _open = !_open),
              child: Container(
                constraints: const BoxConstraints(
                  minHeight: HearthTouch.minTarget,
                ),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: colors.outline)),
                ),
                padding: const EdgeInsets.symmetric(vertical: HearthSpacing.sm),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(label, style: context.text.screenSection),
                    ),
                    // The shape turns, so the state is not carried by a
                    // word alone for somebody skimming (spec §6.3).
                    Icon(
                      _open
                          ? Icons.keyboard_arrow_down
                          : Icons.keyboard_arrow_right,
                      color: colors.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_open) ...<Widget>[
          const SizedBox(height: HearthSpacing.md),
          widget.child,
        ],
      ],
    );
  }
}

/// How the ingredients are being read: as the recipe groups them, or summed.
/// "Ingredients", and what the recipe makes, on one line.
///
/// The templates put the yield and its two steps on the heading of the
/// list they scale. The control used to be a bordered card above the
/// nutrition, which meant reading past the thing that changes the list to
/// reach the list.
class _IngredientsHeading extends StatelessWidget {
  const _IngredientsHeading({
    required this.scalable,
    required this.originalServings,
    required this.targetServings,
    required this.onScaled,
    this.title = 'Ingredients',
  });

  final String title;
  final bool scalable;
  final double originalServings;
  final double targetServings;
  final ValueChanged<double> onScaled;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: HearthSpacing.sm),
    // Stretch, so the Wrap below is given the whole width and its
    // `spaceBetween` has something to space: shrink-wrapped and aligned
    // to the end, the heading and its stepper travelled right together
    // and left the gutter empty on the left.
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // A Wrap, not a Row: at three times the text the heading and the
        // stepper together are wider than a phone, and the stepper drops
        // to its own line rather than squeezing the word (spec §6.3).
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: HearthSpacing.md,
          runSpacing: HearthSpacing.xs,
          children: <Widget>[
            Text(title, style: context.text.sectionHeader),
            if (scalable)
              ScaleControl(
                compact: true,
                originalServings: originalServings,
                targetServings: targetServings,
                onChanged: onScaled,
              ),
          ],
        ),
        // Under the heading, not on it: on it they make the control two
        // rows tall, and the word beside it centres against the gap.
        if (scalable)
          Align(
            alignment: Alignment.centerRight,
            child: ScaleShortcuts(
              originalServings: originalServings,
              targetServings: targetServings,
              onChanged: onScaled,
            ),
          ),
      ],
    ),
  );
}

class _IngredientView extends StatelessWidget {
  const _IngredientView({required this.combined, required this.onChanged});

  final bool combined;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<bool>(
      segments: const <ButtonSegment<bool>>[
        ButtonSegment<bool>(value: false, label: Text('By section')),
        ButtonSegment<bool>(value: true, label: Text('Combined')),
      ],
      selected: <bool>{combined},
      showSelectedIcon: false,
      onSelectionChanged: (Set<bool> selected) => onChanged(selected.first),
    );
  }
}

/// One ingredient with every section's share of it added up.
///
/// Usually one amount. More than one when the same thing was written in units
/// that cannot be reconciled — 2 tbsp of butter in the sauce and 50 g in the
/// dough with no density known — and §5.7 is explicit that both are then shown
/// rather than guessed at.
class _CombinedRow extends StatelessWidget {
  const _CombinedRow({required this.line, this.foods});

  final ConsolidatedIngredient line;

  /// The household's food library, keyed by id — one snapshot from the
  /// screen, so each row's matched-food display preference (spec R1–R8) is
  /// resolved without a per-row lookup.
  final Map<String, Food>? foods;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final HearthTextStyles text = context.text;
    final Food? food = line.foodId == null ? null : foods?[line.foodId];

    return Container(
      // The same rule as [_IngredientRow]: a combined list is still a
      // column of amounts and has to read as one.
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outline)),
      ),
      padding: const EdgeInsets.symmetric(vertical: HearthSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 92,
            child: Text(
              line.quantities
                  .map((Quantity q) => FoodQuantityFormat.format(q, food: food))
                  .join(' + '),
              style: text.ingredient,
            ),
          ),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: <InlineSpan>[
                  TextSpan(text: line.displayName, style: text.ingredient),
                  // The total understates what the recipe needs, and saying so
                  // is the difference between a number and a wrong number.
                  if (line.hasUnquantified)
                    TextSpan(
                      text: '  plus some to taste',
                      style: text.metadata.copyWith(color: colors.textMuted),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IngredientRow extends StatelessWidget {
  const _IngredientRow({required this.ingredient, this.foods});

  final RecipeIngredient ingredient;

  /// The household's food library, keyed by id — see [_CombinedRow.foods].
  final Map<String, Food>? foods;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final HearthTextStyles text = context.text;
    final Food? food = ingredient.foodId == null
        ? null
        : foods?[ingredient.foodId];

    return Container(
      // A rule under each line, as the templates draw it. It is what makes
      // the amounts read as a column rather than as words that happen to
      // start in the same place, and in a kitchen it is what stops the eye
      // sliding a row while your hands are busy.
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outline)),
      ),
      padding: const EdgeInsets.symmetric(vertical: HearthSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // A fixed column so quantities line up down the list — what the
          // tabular figures in the type scale are for.
          SizedBox(
            width: 92,
            child: Text(
              ingredient.quantity == null
                  ? ''
                  : FoodQuantityFormat.format(
                      ingredient.quantity!,
                      food: food,
                      rawSources: [ingredient.rawText ?? ''],
                    ),
              style: text.ingredient,
            ),
          ),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: <InlineSpan>[
                  TextSpan(text: ingredient.name, style: text.ingredient),
                  if (ingredient.prepNote != null)
                    TextSpan(
                      text: ', ${ingredient.prepNote}',
                      style: text.ingredient.copyWith(color: colors.textMuted),
                    ),
                  if (ingredient.isOptional)
                    TextSpan(
                      text: '  optional',
                      style: text.metadata.copyWith(color: colors.textMuted),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.step,
    required this.section,
    required this.recipe,
    this.foods,
  });

  final RecipeStep step;
  final RecipeSection section;

  /// Carried so a step can still find an ingredient an import filed under a
  /// different heading — see [StepAmounts.recipe].
  final Recipe recipe;

  /// The household's food library, keyed by id — see [_CombinedRow.foods].
  final Map<String, Food>? foods;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final HearthTextStyles text = context.text;

    return Padding(
      padding: const EdgeInsets.only(bottom: HearthSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 28,
            child: Text(
              '${step.stepNumber}.',
              style: text.ingredient.copyWith(color: colors.accent),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  step.text,
                  style: text.body.copyWith(color: colors.textSecondary),
                ),
                StepAmounts(
                  step: step,
                  section: section,
                  recipe: recipe,
                  foods: foods,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "N measurements need a decision" — the way into the review (spec §5.2).
///
/// Drawn only when something is outstanding. A recipe the app already
/// understands should not make anybody tap through a page confirming it.
class _MeasurementPrompt extends ConsumerWidget {
  const _MeasurementPrompt({required this.recipeId});

  final String recipeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final MeasurementReview? review = ref
        .watch(measurementReviewProvider(recipeId))
        .value;
    if (review == null || !review.isWorthShowing) {
      return const SizedBox.shrink();
    }

    final int count = review.outstanding;
    final String label = count == 1
        ? '1 measurement needs a decision'
        : '$count measurements need a decision';

    return Padding(
      padding: const EdgeInsets.only(bottom: HearthSpacing.lg),
      child: InkWell(
        key: const Key('recipe-measurement-prompt'),
        onTap: () => context.push('/recipe/$recipeId/measurements'),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: HearthSpacing.sm),
          child: Row(
            children: <Widget>[
              // An icon beside the words, not colour doing the work alone.
              Icon(
                Icons.help_outline,
                size: 18,
                color: context.colors.textSecondary,
              ),
              const SizedBox(width: HearthSpacing.sm),
              Expanded(child: Text(label, style: context.text.label)),
              Icon(
                Icons.chevron_right,
                size: 20,
                color: context.colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
