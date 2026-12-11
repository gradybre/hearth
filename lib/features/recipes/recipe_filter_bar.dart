import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/theme/hearth_typography.dart';
import '../../data/local/collection_store.dart';
import '../../domain/recipes/recipe_query.dart';
import 'recipe_filters_sheet.dart';

/// Search box, the library's tabs, and what is currently applied (spec §5.2,
/// and the November 2026 templates).
///
/// All, Favourites, Filters, and the sort. It used to be sort, two toggles,
/// two times, protein, calories, **and one chip per collection, per cuisine
/// and per tag** — all in a horizontal scroll view, so it ran off the side of
/// a desktop window, was a scroll inside a scroll on a phone, and grew
/// longest for exactly the person with the most to sift through (review P6).
///
/// The templates draw the row that survived that as underlined tabs, and add
/// the "All" the rail never had. Eaten out moved behind Filters with the
/// other narrowings — it is one, and the tabs are a scope, not a set of
/// switches. Nothing it did was taken away: it is a chip in the sheet, it
/// still combines with Favorites, and the strip below still names it.
///
/// The sort went the same way, and this is the second time that decision
/// has been made. It stayed in the row at first because it is not a
/// narrowing — it hides nothing, and behind a button called Filters the
/// order the list is in would be invisible. That reasoning is still true
/// and it lost anyway: four controls where the templates draw three is the
/// difference between a row of tabs and a toolbar, and the applied strip
/// below now names a sort that is not the default, so the order is on the
/// screen whenever it is worth saying.
///
/// What is applied is a strip of named chips below, each removable on its
/// own. The rail before this could only say what was on by being scrolled
/// until the lit ones came past, and the one clear button was all-or-nothing
/// — so undoing one of three filters meant clearing all three and setting two
/// of them again.
class RecipeFilterBar extends ConsumerStatefulWidget {
  const RecipeFilterBar({required this.gutter, super.key});

  final double gutter;

  @override
  ConsumerState<RecipeFilterBar> createState() => _RecipeFilterBarState();
}

class _RecipeFilterBarState extends ConsumerState<RecipeFilterBar> {
  late final TextEditingController _controller = TextEditingController(
    text: ref.read(recipeFilterProvider).text,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final RecipeFilter filter = ref.watch(recipeFilterProvider);
    final RecipeFilterController control = ref.read(
      recipeFilterProvider.notifier,
    );
    final List<CollectionSummary> collections =
        ref.watch(collectionsProvider).value ?? const <CollectionSummary>[];

    // Pills on a desktop, an underline on a phone — the two boards draw
    // this one row differently and the handoff keeps both. Measured off
    // the window rather than off `inPane`, because the pane is a layout
    // and this is the shell it is drawn in.
    final bool pills =
        MediaQuery.sizeOf(context).width >= HearthLayout.detailPaneBreakpoint;
    final int behindTheButton = _countBehindTheButton(filter);
    final List<_Applied> applied = _applied(filter, control, collections);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.gutter),
          child: TextField(
            controller: _controller,
            onChanged: control.search,
            textInputAction: TextInputAction.search,
            style: context.text.body,
            decoration: InputDecoration(
              // Says which half it searches, because the field sits under
              // a scope switch and searching the one you are not in is the
              // mistake the switch otherwise invites.
              hintText: filter.scope == RecipeScope.restaurant
                  ? 'Search restaurant orders'
                  : 'Search homemade recipes',
              hintStyle: context.text.body.copyWith(color: colors.textMuted),
              prefixIcon: Icon(Icons.search, color: colors.textMuted),
              // A field, not a panel. Material's default padding makes it
              // 56 points tall, half again what the templates draw; this
              // brings it to 48, which is the shortest it may be and still
              // be hit reliably (spec §6.3).
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: HearthSpacing.md,
                vertical: HearthSpacing.md,
              ),
              suffixIcon: filter.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: 'Clear search',
                      onPressed: () {
                        _controller.clear();
                        control.search('');
                      },
                    ),
              // Paper with a line drawn round it, not a sunken trough.
              // The template's field is the same cream as the page and
              // reads as a field because of its outline; a filled block
              // under the title was the heaviest thing on the screen and
              // put the weight in the wrong place.
              filled: true,
              fillColor: colors.background,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(HearthRadius.md),
                borderSide: BorderSide(color: colors.outline),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(HearthRadius.md),
                borderSide: BorderSide(color: colors.outline),
              ),
              // The focus ring keeps its own 3:1 token; a hairline that
              // only changes shade would be the one thing on the screen
              // saying "here" in colour alone (spec §6.3).
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(HearthRadius.md),
                borderSide: BorderSide(color: colors.outlineStrong, width: 2),
              ),
            ),
          ),
        ),
        const SizedBox(height: HearthSpacing.md),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.gutter),
          // A Wrap, not a horizontal scroll view. The tabs and the sort
          // fit on one line on any ordinary phone and wrap onto a second at
          // large text, which is what dynamic type asks for — and nothing
          // here is ever off the right-hand edge waiting to be found
          // (spec §6.3).
          child: Wrap(
            key: const ValueKey<String>('recipe-filter-controls'),
            crossAxisAlignment: WrapCrossAlignment.center,
            // Zero, because every child carries its own trailing gap: the
            // sort button's is inside `SortButton`, out of reach from here.
            runSpacing: HearthSpacing.sm,
            children: <Widget>[
              // All and Favourites are two states of one control, so they
              // are drawn as tabs rather than as a chip that happens to be
              // off. The old rail had no "everything" to press: turning a
              // narrowing off meant finding the lit chip and tapping it
              // again, which is a different gesture from choosing a scope.
              _FilterTab(
                label: 'All',
                selected: !filter.favoritesOnly,
                pill: pills,
                onTap: () => control.setFavoritesOnly(false),
              ),
              _FilterTab(
                label: 'Favorites',
                selected: filter.favoritesOnly,
                pill: pills,
                onTap: () => control.setFavoritesOnly(true),
              ),
              // The rule board B draws between the scopes and the sheet.
              // It is the one mark on the row that says Filters is not a
              // third scope, which on a desktop — where the three sit on
              // one line with room to spare — the underline no longer
              // says on its own.
              if (pills)
                Padding(
                  padding: const EdgeInsets.only(right: HearthSpacing.md),
                  child: SizedBox(
                    height: HearthTouch.minTarget - HearthSpacing.md,
                    child: VerticalDivider(
                      width: 1,
                      thickness: 1,
                      color: colors.outline,
                    ),
                  ),
                ),
              // Not a tab: it opens a sheet rather than selecting a scope,
              // so it is never underlined and never announces itself as
              // selected. The count is in the words, not in the fill — a lit
              // control and an unlit one differ by colour, and colour alone
              // is never the meaning (spec §6.3).
              _FilterTab(
                label: behindTheButton == 0
                    ? 'Filters'
                    : 'Filters ($behindTheButton)',
                selected: false,
                isTab: false,
                pill: pills,
                icon: pills ? Icons.tune : null,
                onTap: () => showRecipeFiltersSheet(context),
              ),
            ],
          ),
        ),
        if (applied.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(
              widget.gutter,
              HearthSpacing.sm,
              widget.gutter,
              0,
            ),
            child: Wrap(
              // Each chip carries its own trailing gap, as above.
              runSpacing: HearthSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                for (final _Applied one in applied)
                  _AppliedChip(label: one.label, onRemove: one.remove),
                // "Clear filters", not "Clear all": `clearChips` keeps the
                // search text, so "all" emptied the strip and left the
                // library still narrowed by a word — with the strip, which
                // is the screen's answer to what is narrowing this list, then
                // saying nothing at all. The search keeps its own × in the
                // field; this button is about the chips beside it.
                TextButton.icon(
                  onPressed: control.clearChips,
                  icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                  label: const Text('Clear filters'),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// How many of the filters the sheet holds are on.
  ///
  /// Deliberately not [RecipeFilter.activeCount]: that counts the favourites
  /// tab too, and it is on the screen rather than behind the button, so
  /// counting it would be counting the same narrowing twice.
  static int _countBehindTheButton(RecipeFilter filter) =>
      filter.tags.length +
      filter.cuisines.length +
      filter.collectionIds.length +
      (filter.maxTotalTime == null ? 0 : 1) +
      (filter.maxKcalPerServing == null ? 0 : 1) +
      (filter.minProteinPerServing == null ? 0 : 1);

  /// Everything narrowing the list right now, in the words the strip uses.
  ///
  /// The favourites tab is in here as well as in the row above. The tabs are
  /// where you choose a scope; this strip answers "what is narrowing this
  /// list", and an answer that left the scope out — while the Clear filters
  /// beside it cleared it — would be the wrong answer.
  ///
  /// The search box is not: it has its own × inside it, and a chip saying
  /// what is already legible in the field above is noise.
  static List<_Applied> _applied(
    RecipeFilter filter,
    RecipeFilterController control,
    List<CollectionSummary> collections,
  ) => <_Applied>[
    // The order the list is in, whenever it is not the one it opens in.
    // Sort moved behind Filters to leave the templates' three tabs alone,
    // and a sort nobody can see is the thing that argued against moving
    // it — so it says so here, and tapping it puts the order back.
    if (filter.sort != RecipeSort.recent)
      _Applied(
        'Sorted by ${filter.sort.label}',
        () => control.setSort(RecipeSort.recent),
      ),
    if (filter.favoritesOnly)
      _Applied('Only favorites', control.toggleFavoritesOnly),
    if (filter.maxTotalTime case final Duration limit)
      _Applied(
        RecipeTimeFilter.labelFor(limit),
        () => control.setMaxTotalTime(null),
      ),
    if (filter.minProteinPerServing case final double grams)
      _Applied(recipeProteinLabel(grams), () => control.setMinProtein(null)),
    if (filter.maxKcalPerServing case final double kcal)
      _Applied(recipeKcalLabel(kcal), () => control.setMaxKcal(null)),
    // Named by dimension, because a cookbook, a cuisine and a tag can wear
    // the same word and a strip of bare names would not say which of the
    // three a chip was about to remove.
    for (final String id in filter.collectionIds)
      _Applied(
        'Cookbook · ${_collectionName(collections, id)}',
        () => control.toggleCollection(id),
      ),
    for (final String cuisine in filter.cuisines)
      _Applied(
        'Cuisine · ${recipeFacetLabel(cuisine)}',
        () => control.toggleCuisine(cuisine),
      ),
    for (final String tag in filter.tags)
      _Applied('Tag · ${recipeFacetLabel(tag)}', () => control.toggleTag(tag)),
  ];

  /// A cookbook deleted while its filter was on still has to be removable,
  /// so an id with no cookbook behind it is named rather than dropped.
  static String _collectionName(
    List<CollectionSummary> collections,
    String id,
  ) {
    for (final CollectionSummary collection in collections) {
      if (collection.id == id) return collection.name;
    }
    return 'removed';
  }
}

/// One lit filter, and the way to put it out.
@immutable
class _Applied {
  const _Applied(this.label, this.remove);

  final String label;
  final VoidCallback remove;
}

/// A named filter with an × that removes only itself.
///
/// The whole chip is the target, not the × alone: a 16pt glyph is not a tap
/// target on a phone, and there is nothing else the chip could mean.
class _AppliedChip extends StatelessWidget {
  const _AppliedChip({required this.label, required this.onRemove});

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(right: HearthSpacing.sm),
      child: Semantics(
        button: true,
        label: 'Remove filter, $label',
        onTap: onRemove,
        excludeSemantics: true,
        child: Material(
          color: colors.surfaceSunken,
          borderRadius: BorderRadius.circular(HearthRadius.md),
          child: InkWell(
            onTap: onRemove,
            borderRadius: BorderRadius.circular(HearthRadius.md),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(HearthRadius.md),
                border: Border.all(color: colors.outlineStrong),
              ),
              // A floor, never a fixed height — see RecipeFilterChip.
              constraints: const BoxConstraints(
                minHeight: HearthTouch.minTarget,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: HearthSpacing.md,
                vertical: HearthSpacing.md,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Flexible(
                    child: Text(
                      label,
                      style: context.text.label.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: HearthSpacing.xs),
                  Icon(Icons.close, size: 16, color: colors.textSecondary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One of the library's tabs, or the button that sits beside them.
///
/// **The underline is the state, and the weight repeats it.** A tab that said
/// which one was chosen by colouring its word would be saying it in colour
/// alone, which §6.3 does not allow anywhere in the app — so the chosen tab
/// carries a 2pt accent rule under it and is drawn at the label weight while
/// the others are drawn at the body weight. Both survive a greyscale print
/// and a simulation for deuteranopia.
///
/// Same type size either way, deliberately: a tab that grew when it was
/// chosen would shuffle the tabs beside it every time the scope changed.
class _FilterTab extends StatelessWidget {
  const _FilterTab({
    required this.label,
    required this.selected,
    required this.onTap,
    this.isTab = true,
    this.pill = false,
    this.icon,
  });

  /// Drawn as a filled pill rather than an underline.
  ///
  /// Board B draws the desktop filter row this way and board A draws the
  /// phone's with an underline, and the handoff keeps both: A governs the
  /// phone shell and its active tab indicator, B the desktop shell. The
  /// control, its states and its semantics are identical either way —
  /// only the mark that says "this one" changes.
  final bool pill;

  /// A glyph before the word, which board B gives Filters and nothing
  /// else.
  final IconData? icon;

  final String label;

  /// Whether this is the scope the library is showing.
  final bool selected;

  /// Whether to announce a selected state at all.
  ///
  /// "Filters (3)" is in the row but is not one of the scopes: it opens a
  /// sheet. Announcing it as unselected would invite somebody to look for
  /// the state it does not have.
  final bool isTab;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final TextStyle style = selected
        // 700, because the unselected tab had to come up to 600 and the
        // weight is the third thing that says which tab is chosen, after
        // the accent underline and the ink. Raising this one keeps that
        // third cue instead of deleting the test that asserts it.
        ? HearthTypography.atWeight(
            context.text.label.copyWith(color: colors.textPrimary),
            700,
          )
        // Up from 400, with the selected tab raised above it so the weight
        // still says which is chosen.
        //
        // It was 400, which failed the WCAG text-contrast guideline in
        // dark mode on CI's Linux — 2.12 against a floor of 4.5 — while
        // passing on macOS. The guideline samples rendered pixels, and at
        // 13.5pt thin ink is almost all antialiased edge: the colour it
        // reported as the foreground was textSecondary at about a third
        // coverage. No palette change could have fixed that. It read as
        // 15pt until Phase A re-derived the sans sizes to hold cap height,
        // and a weight trick tuned at the larger size did not survive the
        // smaller one.
        //
        // Through `atWeight`, which keeps the optical-size axis. Replacing
        // `fontVariations` by hand dropped it, and that cost nothing until
        // the sans became a face that has one.
        : HearthTypography.atWeight(
            context.text.label.copyWith(color: colors.textSecondary),
            600,
          );

    final Widget face = pill
        ? DecoratedBox(
            decoration: BoxDecoration(
              color: selected ? colors.accent : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: HearthSpacing.lg,
                vertical: HearthSpacing.xs,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(icon, size: 18, color: colors.textSecondary),
                    const SizedBox(width: HearthSpacing.xs),
                  ],
                  Text(
                    label,
                    style: selected
                        ? style.copyWith(color: colors.onAccent)
                        : style,
                  ),
                ],
              ),
            ),
          )
        : DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: selected ? colors.accent : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.only(bottom: HearthSpacing.xs),
              child: Text(label, style: style),
            ),
          );

    return Padding(
      padding: const EdgeInsets.only(right: HearthSpacing.md),
      child: Semantics(
        button: true,
        selected: isTab ? selected : null,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(HearthRadius.sm),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(HearthRadius.sm),
            child: ConstrainedBox(
              // A floor on both axes, never a fixed size: "All" is three
              // characters and its word is narrower than a fingertip, and
              // the §6.3 sweep measures width as well as height.
              //
              // A `Container` with an `alignment` would have been shorter
              // and was wrong: given a loose width it takes the *maximum*,
              // so every tab was as wide as the bar and each one wrapped
              // onto a line of its own. `Center` with both factors at one
              // sizes to its child, and the floor is applied over that.
              constraints: const BoxConstraints(
                minWidth: HearthTouch.androidTarget,
                minHeight: HearthTouch.androidTarget,
              ),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: HearthSpacing.xs,
                  ),
                  child: face,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
