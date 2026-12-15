import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/a11y/accessibility.dart';
import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/theme/hearth_typography.dart';
import '../../app/widgets/centred_message.dart';
import '../../app/widgets/reading_column.dart';
import '../../app/widgets/recipe_art.dart';
import '../../app/widgets/screen_title.dart';
import '../../app/widgets/swipe_to_delete.dart';
import '../../app/widgets/unreadable_notice.dart';
import '../../domain/foods/restaurant_menu.dart';
import '../../domain/models/food.dart';
import '../../domain/models/recipe.dart';
import '../../domain/recipes/default_sweep.dart';
import '../../domain/recipes/macro_calculator.dart';
import '../../domain/recipes/recipe_artwork.dart';
import '../../domain/recipes/recipe_query.dart';
import 'recipe_detail_screen.dart';
import 'recipe_filter_bar.dart';
import 'recipe_icon.dart';
import 'recipe_photo.dart';
import 'restaurant_orders.dart';

/// The household's recipe library (spec §5.2, and the November 2026
/// templates).
///
/// Reads from the local cache, so it works with no network. Recipes appear
/// here the moment they are saved, whether or not the sync has caught up.
///
/// **Two shapes.** On a phone, a half-screen window, or anything narrower
/// than [HearthLayout.detailPaneBreakpoint], this is a list and opening a
/// recipe pushes over it. Wider than that, the list keeps a column of its
/// own and the recipe opens in a pane beside it — which is what the desktop
/// template draws, and what the screenshot that prompted this redesign was
/// missing: a correct layout by the letter of §6.2 that still left the right
/// half of a 1280pt window as empty paper.
///
/// `/recipe/:id` stays a real route either way. The pane is a layout, not a
/// second way of navigating: a link, a plan entry and a search result all
/// still open a whole screen.
class RecipeLibraryScreen extends ConsumerWidget {
  const RecipeLibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    backgroundColor: context.colors.background,
    body: SafeArea(
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          // The section's own width, not the window's: the sidebar has
          // already taken 208 points and a divider out of it, and asking
          // MediaQuery here would split a window that has no room for it.
          //
          // And the words as well as the window. Everywhere else a Hearth
          // layout gives way it gives way at [A11y.reflowThreshold] — this
          // file's own floating button did, until the heading took it — so
          // a 400pt column of three-times-sized titles beside a pane is not
          // the shape to hold on to on a desktop somebody has turned the
          // text up on. One column, and it gets the whole window.
          if (constraints.maxWidth < HearthLayout.detailPaneBreakpoint ||
              A11y.scaleOf(context) > A11y.reflowThreshold) {
            return const ReadingColumn(child: _LibraryList());
          }
          return Row(
            // Stretched, so the divider runs the height of the pane rather
            // than sizing itself to whichever column is shorter.
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SizedBox(
                // A share of the window, not a fixed 400 — board B's
                // three panes divide their width 14.5 / 32.2 / 53.4,
                // and a pair of fixed columns only matches that at one
                // window size.
                width: HearthLayout.listColumn(
                  MediaQuery.sizeOf(context).width,
                ),
                child: const _LibraryList(inPane: true),
              ),
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: context.colors.outline,
              ),
              const Expanded(child: _DetailPane()),
            ],
          );
        },
      ),
    ),
  );
}

/// The library itself: heading, filters, and the rows.
class _LibraryList extends ConsumerWidget {
  const _LibraryList({this.inPane = false});

  /// Whether a detail pane is beside this list.
  ///
  /// It changes two things: a row opens into the pane instead of pushing,
  /// and the row that is open says so.
  final bool inPane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Recipe>> library = ref.watch(recipeLibraryProvider);
    final AsyncValue<List<Recipe>> shown = ref.watch(filteredRecipesProvider);
    final RecipeFilter filter = ref.watch(recipeFilterProvider);
    // The column beside a pane is 400 points wide whatever the window is, so
    // it takes the compact gutter: the expanded one would spend a tenth of
    // the column on its own margins.
    final double gutter = !inPane && MediaQuery.sizeOf(context).width >= 840
        ? HearthSpacing.gutterExpanded
        : HearthSpacing.gutterCompact;

    // The search bar is hidden only while the library is genuinely empty:
    // once it has anything in it, a filter that matches nothing still needs
    // the controls on screen to be undone.
    final bool hasLibrary = (library.value ?? const <Recipe>[]).isNotEmpty;
    // Whether the half you are *not* looking at has anything in it. With a
    // scope switch, "no recipes match" is a half-truth the moment the other
    // half is full — somebody who has only ever eaten out would otherwise
    // open Recipes, see nothing, and conclude the app had lost them.
    final bool otherHalfHasSome = (library.value ?? const <Recipe>[]).any(
      (Recipe recipe) =>
          recipe.isEatenOut != (filter.scope == RecipeScope.restaurant),
    );

    return library.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (Object error, StackTrace stack) => _LibraryError(gutter: gutter),
      data: (List<Recipe> recipes) {
        // Computed here rather than in the header so the button knows
        // whether it would find anything before it is offered.
        final bool sweepable = DefaultSweep.proposals(
          recipes: recipes,
          library: ref.watch(foodLibraryProvider).value ?? const <Food>[],
        ).isNotEmpty;

        // Slivers rather than a Column with an Expanded list.
        //
        // The header and the filter bar were fixed chrome above the list,
        // and on a 320x568 phone at three times the text they are taller
        // than the screen on their own — so the list was handed a
        // negative height and the whole thing overflowed by ten points.
        // As slivers the chrome scrolls away with the content, which is
        // what a short screen needs and what a tall one never noticed.
        return CustomScrollView(
          slivers: <Widget>[
            // Outside the empty/non-empty branch on purpose. The household
            // control used to live only in the populated case, which hid it
            // from exactly the person who needs it — someone with an empty
            // library, about to share a code.
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(gutter, gutter, gutter, 0),
                // A Wrap rather than a Row: at three times the text
                // the heading and the button together are wider than
                // a phone, and the button drops to its own line
                // instead of squeezing the words (spec §6.3).
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: HearthSpacing.md,
                  runSpacing: HearthSpacing.sm,
                  children: <Widget>[
                    const ScreenTitle('Recipes'),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        // Flexible, because the Wrap wraps this pair
                        // as a unit: on its own line at three times
                        // the text the button is still wider than a
                        // 320pt phone, and the label has to be allowed
                        // to take two lines rather than overflow.
                        const Flexible(child: _AddRecipeButton()),
                        _MaintenanceMenu(sweepable: sweepable),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: HearthSpacing.md)),
            if (hasLibrary) ...<Widget>[
              // Dropped past the reflow threshold. It is the one line here
              // that names nothing and goes nowhere — at twice the text it
              // wraps to three lines and pushes the search field off a
              // 320pt phone, and a decoration that costs somebody the
              // control below it is not worth its room (§6.3).
              if (A11y.scaleOf(context) < A11y.reflowThreshold)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      gutter,
                      HearthSpacing.xs,
                      gutter,
                      0,
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.people_outline,
                          size: 16,
                          color: context.colors.textMuted,
                        ),
                        const SizedBox(width: HearthSpacing.xs),
                        // Flexible, not bare: at three times the text these
                        // three words are wider than a 320pt phone, and the
                        // line has to wrap rather than overflow (§6.3).
                        Flexible(
                          child: Text(
                            'Your household collection',
                            style: context.text.metadata.copyWith(
                              color: context.colors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SliverToBoxAdapter(
                child: SizedBox(height: HearthSpacing.md),
              ),
              // Which half of the library you are in, above the search field
              // it scopes. Cooking at home and eating out are two tasks with
              // two vocabularies; the Foods library already splits the same
              // way, and the words for the other half are always on screen.
              //
              // Hidden while the library is genuinely empty, for the same
              // reason the search field is: a choice between two empty
              // halves is not a choice, and on a 320pt phone at three times
              // the text it is chrome taken from the one sentence that
              // screen exists to say.
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  child: _ScopeSwitch(
                    scope: filter.scope,
                    onChosen: ref
                        .read(recipeFilterProvider.notifier)
                        .chooseScope,
                  ),
                ),
              ),
              const SliverToBoxAdapter(
                child: SizedBox(height: HearthSpacing.md),
              ),
              SliverToBoxAdapter(child: RecipeFilterBar(gutter: gutter)),
              const SliverToBoxAdapter(
                child: SizedBox(height: HearthSpacing.md),
              ),
            ],
            if (recipes.isEmpty)
              // Filling what is left, so a centred message stays centred
              // on a tall screen and grows past it when it must.
              //
              // `hasScrollBody: false` asks the child for an intrinsic
              // height, which a LayoutBuilder cannot answer — so the
              // message is told not to scroll, and answers. With a scroll
              // body instead, this sliver claims a whole viewport of
              // scroll extent regardless of the chrome above it, and the
              // empty states gain dead scroll they never had.
              SliverFillRemaining(
                hasScrollBody: false,
                child: _EmptyLibrary(gutter: gutter),
              )
            else if ((shown.value ?? const <Recipe>[]).isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _NoMatches(
                  gutter: gutter,
                  filter: filter,
                  otherHalfHasSome: otherHalfHasSome,
                  onOtherHalf: () => ref
                      .read(recipeFilterProvider.notifier)
                      .chooseScope(
                        filter.scope == RecipeScope.restaurant
                            ? RecipeScope.homemade
                            : RecipeScope.restaurant,
                      ),
                  onClear: () =>
                      ref.read(recipeFilterProvider.notifier).clearAll(),
                ),
              )
            else if (filter.scope == RecipeScope.restaurant)
              // The restaurant half is not a list of recipes. An order is
              // repeated, customized or read — never cooked — and it belongs
              // under the restaurant it came from, because that is how
              // anybody looks for one (S36). Fed the filtered list, so
              // search, sort and the filter sheet still apply to it.
              _SavedOrdersSliver(
                orders: shown.value ?? const <Recipe>[],
                gutter: gutter,
              )
            else
              _RecipeSliver(
                recipes: shown.value ?? const <Recipe>[],
                gutter: gutter,
                inPane: inPane,
                // The templates lead with a photograph of the first
                // recipe. Only when there is one: a hero with a grey
                // rectangle in it is worse than no hero, and the list
                // falls back to an ordinary row with nothing on screen
                // saying anything was missing.
                heroFirst:
                    (shown.value ?? const <Recipe>[]).isNotEmpty &&
                    hasRecipePhoto(ref, shown.value!.first.id),
              ),
          ],
        );
      },
    );
  }
}

/// Which half of the library the list is showing (screen S22, spec §5.2).
///
/// A scope, not a filter: both halves are named here at once and either is
/// one tap away, so nothing is hidden and the list never has to be guessed
/// at. The Foods library's own switch is the precedent, down to the Wrap —
/// at three times the text two labelled words are wider than a small phone,
/// and honouring dynamic type means the layout gives way rather than the
/// words (spec §6.3).
class _ScopeSwitch extends StatelessWidget {
  const _ScopeSwitch({required this.scope, required this.onChosen});

  final RecipeScope scope;
  final ValueChanged<RecipeScope> onChosen;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: HearthSpacing.lg,
    runSpacing: HearthSpacing.sm,
    children: <Widget>[
      for (final RecipeScope option in RecipeScope.values)
        _ScopeWord(
          label: option.label,
          selected: option == scope,
          onTap: () => onChosen(option),
        ),
    ],
  );
}

class _ScopeWord extends StatelessWidget {
  const _ScopeWord({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        key: Key('recipe-scope-$label'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(HearthRadius.sm),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: HearthTouch.minTarget),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                // Not shouted when it is the one you are in. Capitalising
                // the selected half made the pair read as two different
                // kinds of thing — one a heading, one a link — when they are
                // one choice with two sides, and it is the side you are
                // already on that got the emphasis it least needed. Weight,
                // colour and the rule below say which is chosen, and the
                // rule is the one that survives a monochrome screen (§6.3),
                // so nothing is lost by letting the words keep their shape.
                label,
                style: context.text.label.copyWith(
                  color: selected ? colors.textPrimary : colors.accent,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
              const SizedBox(height: HearthSpacing.xxs),
              // Never colour alone (§6.3). The chosen half carries a rule
              // under it and the other carries none, so which one you are
              // in survives a monochrome screen and a colour-blind reader.
              SizedBox(
                height: 2,
                width: 56,
                child: selected
                    ? ColoredBox(color: colors.accent)
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The recipe beside the list, or the invitation to choose one.
class _DetailPane extends ConsumerWidget {
  const _DetailPane();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String? selected = ref.watch(shownRecipeIdProvider);
    if (selected == null) {
      // Only when the list itself is empty. The pane used to open this way
      // every time — half a wide screen spent asking a question whose
      // answer was in the other half — and board B draws a reader with a
      // recipe in it. See [shownRecipeIdProvider] for why the fallback is
      // derived rather than written.
      return CentredMessage(
        gutter: HearthSpacing.gutterExpanded,
        children: <Widget>[
          Text(
            'Choose a recipe',
            style: context.text.sectionHeader,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: HearthSpacing.sm),
          Text(
            'Pick one from the list and it opens here.',
            style: context.text.body.copyWith(
              color: context.colors.textSecondary,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      );
    }
    return RecipeDetailScreen(
      // Keyed by recipe, so choosing another one rebuilds the pane from
      // scratch. Without this the state inside it — the servings it has
      // been scaled to, above all — travels from one recipe to the next,
      // and a 12-serving stew opens as a doubled bowl of oats.
      key: ValueKey<String>('detail-pane-$selected'),
      recipeId: selected,
      embedded: true,
    );
  }
}

/// The way into the library, beside its heading (the November 2026
/// templates).
///
/// **It used to float.** A 56pt pill over the list is the shape this was for
/// two years, and it cost a documented defect: at three times the text it is
/// 274 points wide and 72 tall, parked over the right-hand end of every row
/// — which is exactly where the delete a swipe uncovers lands. The hit test
/// stopped at the pill, so pressing a visible, enabled Delete opened the Add
/// recipe sheet. The cure was a second shape — a docked bar, switched in
/// past the app's reflow threshold — plus a band of clearance under the last
/// row for the floating case.
///
/// In the heading there is no floating case, no second shape and no
/// clearance: the Scaffold lays the button out above the list like anything
/// else, and nothing is ever drawn over a row at any text size. What is
/// given up is that it scrolls away with the heading — the same bargain the
/// search field above it already makes.
///
/// **It says "Add" and answers to "Add recipe".** The templates print the
/// short word, and beside a heading that says Recipes it is not ambiguous
/// to anybody looking at it. Somebody who is not looking gets the long
/// form, because a button announced as "Add" on a screen with four tabs is
/// a question rather than an answer — and the accessible name contains the
/// word on the label, which is what WCAG 2.5.3 asks so that saying what it
/// says still presses it.
///
/// U05's rule is intact either way: it has words. Three of the four doors
/// this replaced were icon-only, with their meaning in a tooltip — a hover,
/// on a device with no pointer.
class _AddRecipeButton extends StatelessWidget {
  const _AddRecipeButton();

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Semantics(
      button: true,
      label: 'Add recipe',
      onTap: () => context.push('/recipe/add'),
      excludeSemantics: true,
      child: OutlinedButton.icon(
        key: const Key('recipe-add'),
        onPressed: () => context.push('/recipe/add'),
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.accent,
          side: BorderSide(color: colors.accent),
          // A floor, never a fixed height: the label grows with the text
          // setting and the control grows with it (spec §6.3).
          minimumSize: const Size(
            HearthTouch.androidTarget,
            HearthTouch.androidTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: HearthSpacing.md,
            vertical: HearthSpacing.sm,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(HearthRadius.md),
          ),
        ),
        icon: const Icon(Icons.add, size: 18),
        label: Text('Add', style: context.text.label),
      ),
    );
  }
}

/// What the library looks like when the filters exclude everything.
///
/// Distinct from the empty-library state, and it names the way out: a screen
/// that just says "nothing here" while three chips are quietly lit is how
/// people conclude their recipes are gone.
/// The library's maintenance, in a labelled menu (review §6.2.6, N04).
///
/// This corner used to hold two icon-only buttons whose meaning lived in a
/// tooltip — a hover, on a device with no pointer — and one of them was
/// called "Household" and opened Settings. The shell has carried Settings on
/// every screen since #58 and #61, so that one was a second door with worse
/// words, and it is gone rather than relabelled.
///
/// The same pattern Foods got in #64, deliberately: the review's complaint is
/// that sibling screens invent their own conventions.
class _MaintenanceMenu extends StatelessWidget {
  const _MaintenanceMenu({required this.sweepable});

  /// Whether any unmatched ingredient has a default waiting for it.
  final bool sweepable;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    icon: const Icon(Icons.more_vert),
    tooltip: 'More',
    onSelected: (String path) => context.push(path),
    itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
      PopupMenuItem<String>(
        value: '/recipe/repair',
        child: Text('Nutrition repair', style: context.text.body),
      ),
      // Only when there is something to sweep. A row that can only ever say
      // "nothing to do" is a row that teaches people not to press it.
      if (sweepable)
        PopupMenuItem<String>(
          value: '/recipe/defaults',
          child: Text(
            'Apply defaults to unmatched ingredients',
            style: context.text.body,
          ),
        ),
    ],
  );
}

class _NoMatches extends StatelessWidget {
  const _NoMatches({
    required this.gutter,
    required this.filter,
    required this.otherHalfHasSome,
    required this.onOtherHalf,
    required this.onClear,
  });

  final double gutter;
  final RecipeFilter filter;

  /// Whether the half not on screen has anything in it.
  final bool otherHalfHasSome;
  final VoidCallback onOtherHalf;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return CentredMessage(
      // Inside a SliverFillRemaining that sizes itself from this, so it
      // must not claim to scroll: see the sliver below.
      scrollable: false,
      gutter: gutter,
      children: <Widget>[
        Text(
          'No recipes match',
          style: context.text.sectionHeader,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: HearthSpacing.sm),
        Text(
          filter.text.trim().isEmpty
              ? 'Nothing in ${filter.scope.label.toLowerCase()} fits these '
                    'filters.'
              : 'Nothing in ${filter.scope.label.toLowerCase()} matches '
                    '"${filter.text.trim()}".',
          style: context.text.body.copyWith(color: colors.textSecondary),
          textAlign: TextAlign.center,
        ),
        // The scope is not one of the filters Clear undoes, so an empty
        // half has to offer the full one itself.
        if (otherHalfHasSome) ...<Widget>[
          const SizedBox(height: HearthSpacing.sm),
          TextButton(
            key: const Key('recipe-scope-other-half'),
            onPressed: onOtherHalf,
            child: Text(
              filter.scope == RecipeScope.restaurant
                  ? 'Look in homemade instead'
                  : 'Look in restaurant orders instead',
            ),
          ),
        ],
        // A calorie or protein chip excludes any recipe whose
        // ingredients aren't all matched to foods — filtering on a
        // number that is missing half the dish would be worse than
        // showing nothing. Said out loud, because an empty screen
        // otherwise reads as a bug.
        if (filter.maxKcalPerServing != null ||
            filter.minProteinPerServing != null) ...<Widget>[
          const SizedBox(height: HearthSpacing.sm),
          Text(
            'Recipes whose ingredients are not all matched to foods have '
            'no nutrition to filter on, so they are left out of the '
            'calorie and protein filters.',
            style: context.text.metadata.copyWith(color: colors.textMuted),
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: HearthSpacing.md),
        FilledButton(
          onPressed: onClear,
          child: const Text('Clear search and filters'),
        ),
      ],
    );
  }
}

/// The list, as a sliver so it shares one scroll view with the chrome above
/// it (see the comment on that scroll view).
/// The Restaurant orders half of the library (S36).
class _SavedOrdersSliver extends ConsumerWidget {
  const _SavedOrdersSliver({required this.orders, required this.gutter});

  final List<Recipe> orders;
  final double gutter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Map<String, Food> foods = <String, Food>{
      for (final Food food
          in ref.watch(foodLibraryProvider).value ?? const <Food>[])
        food.id: food,
    };
    final List<RestaurantOrders> groups = RestaurantMenu.groupOrders(
      recipes: orders,
      foods: foods,
      favourites:
          ref.watch(favoriteRecipeIdsProvider).value ?? const <String>{},
    );
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, gutter),
      sliver: SliverList.list(
        children: <Widget>[
          for (final RestaurantOrders group in groups)
            RestaurantOrderGroup(group: group, intent: null),
          Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              height: HearthTouch.minTarget,
              child: TextButton.icon(
                key: const Key('build-new-order'),
                onPressed: () => context.push<void>('/recipe/eat-out'),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Build a new restaurant order'),
              ),
            ),
          ),
          const SizedBox(height: HearthSpacing.sm),
          Text(
            'Customizations save as a new variation. Current menu changes '
            'are reviewed before logging.',
            style: context.text.metadata.copyWith(
              color: context.colors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _RecipeSliver extends StatelessWidget {
  const _RecipeSliver({
    required this.recipes,
    required this.gutter,
    required this.inPane,
    required this.heroFirst,
  });

  final List<Recipe> recipes;
  final double gutter;
  final bool inPane;

  /// Whether the first recipe is drawn large, with its photograph.
  final bool heroFirst;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: EdgeInsets.fromLTRB(gutter, 0, gutter, gutter),
    sliver: SliverList.separated(
      itemCount: recipes.length,
      // A rule between rows, which is the whole of what separates them now
      // that each one is not a card. The templates draw this and nothing
      // else, and it is what lets three recipes fit where two did.
      separatorBuilder: (BuildContext context, int index) =>
          Divider(height: 1, thickness: 1, color: context.colors.outline),
      itemBuilder: (BuildContext context, int index) => _DeletableRecipe(
        // Keyed by recipe, not by position. Without this the element at an
        // index is reused when the list shifts, so deleting a recipe handed
        // its swiped-open state straight to whatever moved up into its place.
        key: ValueKey<String>(recipes[index].id),
        recipe: recipes[index],
        inPane: inPane,
        hero: heroFirst && index == 0,
      ),
    ),
  );
}

class _DeletableRecipe extends ConsumerWidget {
  const _DeletableRecipe({
    required this.recipe,
    this.inPane = false,
    this.hero = false,
    super.key,
  });

  final Recipe recipe;
  final bool inPane;
  final bool hero;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SwipeToDelete(
    name: recipe.title,
    onDelete: () {
      // A recipe cannot stay open in the pane after it has gone from the
      // list beside it. Cleared before the delete, so the pane is not
      // reading a row that is on its way out.
      if (inPane && ref.read(selectedRecipeIdProvider) == recipe.id) {
        ref.read(selectedRecipeIdProvider.notifier).show(null);
      }
      return ref.read(recipeRepositoryProvider).delete(recipe.id);
    },
    onRestore: () async {
      await ref.read(recipeRepositoryProvider).restore(recipe.id);
      // And back into the pane. Everything Hearth deletes is soft-deleted
      // so that the undo is a real undo (§4), and one that returns the row
      // without the half-read page you were on is not quite one.
      //
      // "Is the pane empty" rather than a flag set by the delete: the
      // delete awaits a write to the database, which takes frames, and by
      // the time the snackbar reads `onRestore` this widget has been
      // rebuilt and any closure holding such a flag replaced. An empty
      // pane is the state the delete left behind, and it is still there to
      // read.
      if (inPane && ref.read(selectedRecipeIdProvider) == null) {
        ref.read(selectedRecipeIdProvider.notifier).show(recipe.id);
      }
    },
    child: RecipeCard(recipe: recipe, inPane: inPane, hero: hero),
  );
}

/// One recipe in the library list (spec §5.2, and the November 2026
/// templates).
///
/// **A row, not a card.** Every row used to be a filled, bordered,
/// rounded container with sixteen points of padding inside it — about
/// forty points of furniture per recipe, on the screen whose whole job is
/// to let you find one among fifty. The templates draw a rule between rows
/// and nothing else, and in the same height they show three recipes where
/// the cards showed two.
///
/// **A picture, a name, and what it serves.** The macro line and the tag
/// pills are gone from here. Both were defensible on their own and
/// together they doubled the row; the numbers are on the recipe and the
/// tags are in the filter sheet, which is where you act on them. What is
/// left is what the templates draw and what a person scanning a library
/// actually reads.
class RecipeCard extends ConsumerWidget {
  const RecipeCard({
    required this.recipe,
    this.inPane = false,
    this.hero = false,
    super.key,
  });

  final Recipe recipe;

  /// Whether this row opens into a pane beside the list rather than
  /// pushing a screen over it.
  final bool inPane;

  /// Whether this is the first recipe, drawn large with its photograph.
  final bool hero;

  /// The picture's slot, reserved whether or not there is a picture.
  ///
  /// A row with nothing to show leaves the space rather than closing it
  /// up: a ragged left edge down a list reads as a mistake, and the gap
  /// closes on its own as drawings land.
  ///
  /// Sized off the templates rather than off a hunch: the drawing there
  /// is about a fifth of the list's width and stands taller than the two
  /// lines beside it. At 48 it was a favicon next to a headline, and the
  /// drawings — the thing the redesign is actually for — were too small
  /// to tell a jar of oats from a bowl of chilli.
  static const double _thumb = 72;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final HearthColors colors = context.colors;
    final HearthTextStyles text = context.text;
    final bool isFavorite =
        (ref.watch(favoriteRecipeIdsProvider).value ?? const <String>{})
            .contains(recipe.id);
    // What the pane is showing, not what somebody tapped: with nothing
    // chosen the pane reads the first recipe, and the stripe has to be on
    // the row the reader is actually on.
    final bool selected =
        inPane && ref.watch(shownRecipeIdProvider) == recipe.id;
    final RecipeMacros macros = MacroCalculator.forRecipe(
      recipe,
      foods: <String, Food>{
        for (final Food food
            in ref.watch(foodLibraryProvider).value ?? const <Food>[])
          food.id: food,
      },
    );
    final String? kcal = _kcalLine(recipe, macros);
    final String serves = 'Serves ${_trimZero(recipe.servings)}';
    final String summary = kcal ?? serves;
    final RecipeArt art = RecipeArt(
      artworkId: pickRecipeArtwork(
        title: recipe.title,
        tags: recipe.tags,
        cuisine: recipe.cuisine,
      ),
      size: _thumb,
    );
    void open() {
      if (inPane) {
        ref.read(selectedRecipeIdProvider.notifier).show(recipe.id);
      } else {
        context.push('/recipe/${recipe.id}');
      }
    }

    final Widget body = hero
        ? _hero(context, ref, colors, text, summary)
        : _row(context, ref, colors, text, art, summary);

    return Semantics(
      button: true,
      // Spoken in full where the row is drawn short. The line says the
      // calories because that is the number this household opens the app
      // for; a screen reader has no scanning problem to solve, so it also
      // gets the yield, which is the thing the templates print.
      label:
          '${recipe.title}. ${kcal == null ? serves : '$kcal. $serves'}'
          '${isFavorite ? '. Favorite' : ''}',
      // Announced as well as drawn: the bar down its edge says which recipe
      // the pane is showing to somebody looking at the screen, and this
      // says it to somebody who is not (spec §6.3).
      selected: inPane ? selected : null,
      onTap: open,
      excludeSemantics: true,
      // The page's own paper, not transparent: a swipe uncovers a Delete
      // *behind* the row, and a see-through row shows it at rest. The card
      // this replaced was opaque by accident of being a card.
      //
      // Chosen, it is `selectedSurface` — the blush board B paints the open
      // recipe, measured at `#F7E5D5` right of its thumbnail. It shipped as
      // `surfaceSunken`, which is the board's *sidebar*: twelve channel
      // levels away, past the handoff's tolerance, and it read as the
      // sidebar having swallowed a row.
      child: Material(
        color: selected ? colors.selectedSurface : colors.background,
        child: InkWell(
          onTap: open,
          child: Container(
            // The open row's bar, which is a shape and not a shade: the
            // tint behind it says the same thing in colour, and colour
            // alone is never the meaning (spec §6.3). A one-sided border
            // is only allowed because a flat row has no radius to fight.
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: selected ? colors.accent : Colors.transparent,
                  width: 4,
                ),
              ),
            ),
            padding: const EdgeInsets.symmetric(
              vertical: HearthSpacing.md,
              horizontal: HearthSpacing.sm,
            ),
            child: body,
          ),
        ),
      ),
    );
  }

  /// The first recipe, with its photograph above its name.
  ///
  /// Only ever a recipe that has one. A hero with a grey rectangle where
  /// the photograph should be is worse than no hero at all, so the list
  /// falls back to an ordinary row and nothing on the screen says anything
  /// was missing.
  Widget _hero(
    BuildContext context,
    WidgetRef ref,
    HearthColors colors,
    HearthTextStyles text,
    String summary,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      ClipRRect(
        borderRadius: BorderRadius.circular(HearthRadius.lg),
        // 16:10 and a little taller, which is what the template draws
        // over a 390pt phone: tall enough to be a photograph of dinner
        // rather than a banner, short enough to leave two rows under it.
        child: AspectRatio(
          // 2:1, measured off A3: the picture there is 468 x 236 source
          // pixels. 1.68 was my own reading of the lower-resolution
          // board and it made the hero a third taller than the target.
          aspectRatio: 2,
          child: RecipePhoto(
            recipeId: recipe.id,
            width: double.infinity,
            height: double.infinity,
          ),
        ),
      ),
      const SizedBox(height: HearthSpacing.md),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(child: Text(recipe.title, style: text.recipeTitle)),
          _FavoriteButton(recipeId: recipe.id),
        ],
      ),
      Text(summary, style: text.body.copyWith(color: colors.textMuted)),
    ],
  );

  Widget _row(
    BuildContext context,
    WidgetRef ref,
    HearthColors colors,
    HearthTextStyles text,
    RecipeArt art,
    String summary,
  ) => Row(
    children: <Widget>[
      // The picture is the first thing to go when the words need the
      // room. At three times the text a 72pt column beside the title
      // leaves it about 130 points to wrap in, and a long name becomes a
      // tower of two-word lines taller than the phone — a row whose
      // middle, the part a tap has to land on, is off the bottom of the
      // screen. The drawing is decoration and the name is the content,
      // so above [A11y.reflowThreshold] the drawing stands down and the
      // title takes the width. The same rule, for the same reason, as the
      // section sketches on Home.
      if (A11y.scaleOf(context) <= A11y.reflowThreshold) ...<Widget>[
        SizedBox.square(
          dimension: _thumb,
          child: Center(
            child: hasRecipePhoto(ref, recipe.id)
                ? RecipePhoto(
                    recipeId: recipe.id,
                    width: _thumb,
                    height: _thumb,
                    borderRadius: BorderRadius.circular(HearthRadius.md),
                  )
                // A photograph of the actual dish beats any drawing of
                // it. Then the house's drawing of what kind of thing
                // this is, and only then the recipe's own sketch — see
                // the chain's own tests for why that order.
                : art.hasArt
                ? art
                // Nothing at all rather than a widget that draws
                // nothing: the slot stays, so the titles line up, but a
                // row with no picture has no picture in its tree either.
                : RecipeIcon.canDraw(recipe.iconSvg)
                ? RecipeIcon(svg: recipe.iconSvg, size: _thumb)
                : const SizedBox.shrink(),
          ),
        ),
        const SizedBox(width: HearthSpacing.md),
      ],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // Two lines, then an ellipsis. The templates draw a fixed
            // row and short names; a real library has "Chocolate Sheet
            // Cake Cupcakes (Texas Sheet Cake) with Quick Chocolate
            // Icing", which set five lines and a 300pt row — three
            // recipes filling a phone, on the screen whose whole purpose
            // is finding one among fifty. The name is still complete to
            // a screen reader and on the recipe itself.
            //
            // Not at large text: there the row has already given up its
            // picture for the words, and clipping a name somebody has
            // turned the type up to read is the one thing this must not
            // do (spec §6.3).
            Text(
              recipe.title,
              style: text.listTitle,
              maxLines: A11y.scaleOf(context) > A11y.reflowThreshold ? null : 2,
              overflow: A11y.scaleOf(context) > A11y.reflowThreshold
                  ? TextOverflow.clip
                  : TextOverflow.ellipsis,
            ),
            const SizedBox(height: HearthSpacing.xxs),
            // Body, not metadata. With the row down to two lines this is
            // half of what it says, and 12pt made it a footnote to its
            // own title; the templates set it a short step below the name
            // and no further.
            Text(summary, style: text.body.copyWith(color: colors.textMuted)),
          ],
        ),
      ),
      const SizedBox(width: HearthSpacing.xs),
      // Favouriting from the list, not only from inside the recipe: the
      // heart is worth nothing if reaching it costs two navigations.
      _FavoriteButton(recipeId: recipe.id, compact: true),
    ],
  );

  /// The one line under the name, or null when there is no honest number.
  ///
  /// The templates print the yield there. Hearth prints the calories
  /// instead, and that is Brendan's call over the template's: the success
  /// bar for v1 is replacing a calorie tracker for daily logging, and the
  /// number somebody scans a library for is what a serving costs them, not
  /// how many it feeds. Time and cuisine went with the yield — four facts
  /// on a line nobody reads is the macro row's mistake, one size down.
  ///
  /// Per serving, always. The yield is still spoken to a screen reader, so
  /// "404 kcal" can never be heard as the whole pot.
  ///
  /// Two things it will not do. It will not quote a total that silently
  /// undercounts, so a recipe with a gap in it says so on the line itself
  /// (flag, never block — spec §5.3). And it will not print "0 kcal" for a
  /// recipe nobody has matched to foods yet, which is a number and a lie;
  /// null there, and the row falls back to the yield the templates drew.
  static String? _kcalLine(Recipe recipe, RecipeMacros macros) {
    if (recipe.allIngredients.isEmpty) return null;
    final int kcal = macros.perServing.kcal.round();
    if (kcal <= 0) return null;
    return macros.isIncomplete ? '$kcal kcal  ·  partial' : '$kcal kcal';
  }

  static String _trimZero(double value) =>
      value == value.roundToDouble() ? value.round().toString() : '$value';
}

/// The first-run state. v1 ships no seed recipes, so this is what a new
/// household actually sees (spec §5.8).
class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary({required this.gutter});

  final double gutter;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final HearthTextStyles text = context.text;

    return CentredMessage(
      // Inside a SliverFillRemaining that sizes itself from this, so it
      // must not claim to scroll: see the sliver below.
      scrollable: false,
      gutter: gutter,
      children: <Widget>[
        Text(
          'Your library is empty',
          style: text.sectionHeader,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: HearthSpacing.sm),
        Text(
          // No colon anywhere in this sentence, deliberately: the cook
          // timer's test reads "any text containing a colon" as a timer
          // showing, so prose with one in it fails a test about timers.
          'Add recipe offers four ways in — write one, import one from a '
          'photo or a link, build what you ate out, or have Hearth write it.',
          style: text.body.copyWith(color: colors.textSecondary),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

/// This one had the icon and the plain sentence already, and then printed
/// the exception under them and offered nothing to do (review N07).
class _LibraryError extends ConsumerWidget {
  const _LibraryError({required this.gutter});

  final double gutter;

  @override
  Widget build(BuildContext context, WidgetRef ref) => CentredMessage(
    gutter: gutter,
    children: <Widget>[
      UnreadableNotice(
        what: 'Your recipe library could not be read.',
        onRetry: () => ref.invalidate(recipeLibraryProvider),
      ),
    ],
  );
}

/// The heart. Shared by the library card and the recipe screen.
class _FavoriteButton extends ConsumerWidget {
  const _FavoriteButton({required this.recipeId, this.compact = false});

  final String recipeId;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final HearthColors colors = context.colors;
    final bool isFavorite =
        (ref.watch(favoriteRecipeIdsProvider).value ?? const <String>{})
            .contains(recipeId);

    return IconButton(
      // The filled-vs-outline shape carries the state, not the colour alone
      // (spec §6.3), and the label says which action the tap performs.
      icon: Icon(
        isFavorite ? Icons.favorite : Icons.favorite_border,
        color: isFavorite ? colors.accent : colors.textMuted,
        size: compact ? 20 : 24,
      ),
      tooltip: isFavorite ? 'Remove from favorites' : 'Add to favorites',
      onPressed: () =>
          ref.read(collectionRepositoryProvider).toggleFavorite(recipeId),
    );
  }
}

/// The heart, for screens outside this file.
class FavoriteButton extends StatelessWidget {
  const FavoriteButton({required this.recipeId, super.key});

  final String recipeId;

  @override
  Widget build(BuildContext context) => _FavoriteButton(recipeId: recipeId);
}
