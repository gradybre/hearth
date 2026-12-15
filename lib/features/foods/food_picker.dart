import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../domain/foods/eatable_foods.dart';
import '../../domain/format/quantity_format.dart';
import '../../domain/models/food.dart';
import '../../domain/models/recipe.dart';
import '../../domain/text/text_normaliser.dart';
import 'external_food_results.dart';
import 'food_draft.dart';
import 'food_search_controller.dart';
import 'ingredient_food_capture.dart';
import 'read_label_sheet.dart';

/// Picks a food for an ingredient line (spec §5.3's match review, in its
/// Phase 1 manual form).
///
/// Opens pre-filtered by the ingredient's own name, because the common case is
/// that the food is already in the library under roughly that word — and the
/// fastest match is the one you don't have to search for.
Future<FoodChoice?> showFoodPicker(
  BuildContext context, {
  required String ingredientName,
  String? currentFoodId,
  String? authoredLine,
  IngredientFoodCapture? capture,

  /// Which kitchen this line came out of, so the list leads with the right
  /// one (spec §5.2, review F03).
  ///
  /// Null where the question does not apply — a picker opened from the food
  /// library is not standing in any recipe.
  ///
  /// For a recipe you cook, the other kitchen is not offered at all: a bowl's
  /// component is not a thing you cook with, and keeping it one search away
  /// mostly kept it one mistaken tap away. For a meal you ordered, your own
  /// foods stay reachable under a heading — that is not ingredient matching,
  /// and somebody eating out may genuinely have had something of their own
  /// alongside it. Whatever is already on the line always shows, from either
  /// kitchen, because this scopes what is offered and never overrules a
  /// choice somebody already made.
  RecipeKind? kind,

  /// Whether this sheet may offer to remember the wording at all.
  ///
  /// It used to mean "picking remembers automatically", and it gated nothing
  /// — its only use was one sentence of explanatory copy, while the recipe
  /// editor remembered unconditionally and bulk review asked. Now it decides
  /// whether the box is there, and the box decides what happens.
  bool offerRemember = true,
  bool offerUnmatch = true,
  List<Food> defaults = const <Food>[],
  bool offerSeasoning = true,
  bool offerModifiers = false,
}) => showModalBottomSheet<FoodChoice>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (BuildContext context) => IngredientFoodCaptureScope(
    capture:
        capture ??
        IngredientFoodCapture(
          ingredientName: ingredientName,
          authoredLine: authoredLine ?? ingredientName,
        ),
    child: _FoodPickerSheet(
      ingredientName: ingredientName,
      authoredLine: authoredLine,
      kind: kind,
      offerRemember: offerRemember,
      offerUnmatch: offerUnmatch,
      currentFoodId: currentFoodId,
      defaults: defaults,
      offerSeasoning: offerSeasoning,
      offerModifiers: offerModifiers,
    ),
  ),
);

/// What the picker came back with: the choice, and whether to keep it.
///
/// Two values rather than one because remembering is now a separate decision
/// from choosing (spec §5.3, review §6). The sheet used to return a bare food
/// id and the recipe editor remembered every single one unconditionally,
/// while bulk review asked first — the same act, recorded two different ways
/// depending on which screen you happened to be on.
@immutable
class FoodChoice {
  const FoodChoice(this.foodId, {this.remember = false});

  /// A food id, or one of the two sentinels below.
  final String foodId;

  /// Whether the household should be told that this wording means this food
  /// from now on. False unless somebody ticked the box.
  final bool remember;

  @override
  bool operator ==(Object other) =>
      other is FoodChoice &&
      other.foodId == foodId &&
      other.remember == remember;

  @override
  int get hashCode => Object.hash(foodId, remember);

  @override
  String toString() => 'FoodChoice($foodId, remember: $remember)';
}

/// Returned by the sheet to mean "detach the food from this line".
const String clearFoodSentinel = '__clear__';

/// Returned by the sheet to mean "this line was never going to have a food".
const String noMatchNeededSentinel = '__no_match__';

class _FoodPickerSheet extends ConsumerStatefulWidget {
  const _FoodPickerSheet({
    required this.ingredientName,
    this.currentFoodId,
    this.authoredLine,
    this.offerRemember = true,
    this.offerUnmatch = true,
    this.defaults = const <Food>[],
    this.offerModifiers = false,
    this.offerSeasoning = true,
    this.kind,
  });

  final String ingredientName;
  final String? currentFoodId;
  final String? authoredLine;

  /// Which kitchen this line came out of, or null where it has none.
  final RecipeKind? kind;
  final bool offerRemember;
  final bool offerUnmatch;

  /// Whether marking this line as a seasoning could actually change anything.
  ///
  /// False for a line the recipe's own words already excluded — "salt to
  /// taste". `MacroCalculator` resolves `isOptional` before it looks at the
  /// seasoning mark, so such a line reads "not counted" however many times
  /// the button is pressed. It still wrote a remembered row, which made the
  /// control worse than absent: it did something invisible and looked broken.
  final bool offerSeasoning;

  /// The household's defaults that answer this line, when more than one does.
  ///
  /// A recipe asking for "milk" against a fridge holding whole, 2% and
  /// non-fat has genuinely not said which, so the answer is these three at
  /// the top of the list rather than a guess — and everything else on this
  /// sheet is still here for adding a different one as usual (spec §5.3).
  final List<Food> defaults;

  /// Whether a deduction may be chosen (spec §5.2).
  ///
  /// False everywhere but an eaten-out recipe, and true there for one reason:
  /// the eat-out builder attaches a modifier by name, and renaming or
  /// re-splitting that ingredient line breaks the attachment. Without this the
  /// line could never be matched again, and the recipe would quietly read 180
  /// calories high with only "1 with no food matched" to show for it.
  final bool offerModifiers;

  @override
  ConsumerState<_FoodPickerSheet> createState() => _FoodPickerSheetState();
}

class _FoodPickerSheetState extends ConsumerState<_FoodPickerSheet> {
  late final TextEditingController _search = TextEditingController(
    text: widget.ingredientName,
  );

  bool _capturing = false;

  /// Unchecked, always, and never remembered between openings.
  ///
  /// A sticky tick would be worse than an automatic one: it would look like a
  /// choice while behaving like a setting, and a correction made once for one
  /// awkward line would go on being broadcast to the household for every
  /// line after it.
  bool _remember = false;

  late final String _household;
  late final String _user;

  @override
  void initState() {
    super.initState();
    _household = ref.read(currentHouseholdIdProvider);
    _user = ref.read(currentUserIdProvider);
    // The sheet opens pre-filled with the ingredient's own name, so the
    // outward search should run on it too — the common reason a food is
    // missing locally is that nobody has added it yet.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(foodSearchProvider.notifier).search(widget.ingredientName);
      }
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Hands a food — scanned or searched for — straight back as this line's
  /// match.
  void _useScanned(String foodId) {
    if (!mounted ||
        ref.read(currentHouseholdIdProvider) != _household ||
        ref.read(currentUserIdProvider) != _user ||
        !(ModalRoute.of(context)?.isCurrent ?? false)) {
      return;
    }
    Navigator.of(context).pop(FoodChoice(foodId, remember: _remember));
  }

  /// Opens the food's own editor without leaving this sheet.
  ///
  /// The sheet only ever offered a way to pick a *different* food for the
  /// line — reasonable when nothing existed yet, wrong once something does:
  /// a matched food with the wrong serving or a macro worth correcting had no
  /// way to be fixed without abandoning the match, going to the Foods tab,
  /// finding it there, and coming back. This edits it in place instead. The
  /// match itself is untouched — editing changes what the food *is*, not
  /// which food the line points at, so there is nothing to hand back here.
  Future<void> _editFood(String foodId) async {
    await context.push<void>(
      '/food/$foodId',
      extra: IngredientFoodCaptureScope.routeExtra(context),
    );
  }

  Future<void> _createFood({required bool readLabel}) async {
    setState(() => _capturing = true);
    try {
      var draft = FoodDraft.blank().copyWith(name: widget.ingredientName);
      if (readLabel) {
        final reading = await showReadLabelSheet(context);
        if (!mounted || reading == null) return;
        draft = draft.withLabel(reading);
      }
      if (!mounted ||
          ref.read(currentHouseholdIdProvider) != _household ||
          ref.read(currentUserIdProvider) != _user ||
          !(ModalRoute.of(context)?.isCurrent ?? false)) {
        return;
      }
      final saved = await context.push<String>(
        '/food/new',
        extra: IngredientFoodCaptureScope.routeExtra(context, draft: draft),
      );
      if (saved != null) _useScanned(saved);
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  /// The library, filtered and ranked by how well each food answers the
  /// search box — not left in whatever order the database happens to return,
  /// which buried real matches anywhere in a long list and made them
  /// indistinguishable from not being there at all.
  ///
  /// Word overlap rather than substring: an ingredient's own wording and a
  /// saved food's name often share every meaningful word without one
  /// containing the other ("lean ground beef" vs. a food named "96/4 Ground
  /// Beef"), and a `contains` check in either direction missed that entirely.
  List<Food> _rank(List<Food> foods) {
    final String query = _search.text;
    if (normaliseKey(query).isEmpty) return _withCurrentFirst(foods, foods);

    final List<(Food, double)> scored = <(Food, double)>[
      for (final Food food in foods)
        (food, wordCoverage(query, '${food.name} ${food.brand ?? ''}')),
    ];
    final List<(Food, double)> matched = <(Food, double)>[
      for (final (Food, double) entry in scored)
        if (entry.$2 > 0) entry,
    ]..sort(((Food, double) a, (Food, double) b) => b.$2.compareTo(a.$2));

    return _withCurrentFirst(<Food>[
      for (final (Food, double) entry in matched) entry.$1,
    ], foods);
  }

  /// Whatever is already matched — an actual pick, or a strong suggestion
  /// like a previously-used or remembered food — leads the list, so it is
  /// never left to compete with an arbitrary sort order for the top spot.
  ///
  /// And is *in* the list at all. It used only to reorder, so a search that
  /// did not happen to find the matched food dropped it: a line reading
  /// "apples" matched to "Honeycrisp Apple" opened on "None of your foods
  /// match" while the header offered to Unmatch it. Which is exactly the case
  /// remembered matches exist for — the wording and the food's name differing
  /// is the whole point of remembering.
  List<Food> _withCurrentFirst(List<Food> foods, List<Food> all) {
    final String? currentId = widget.currentFoodId;
    if (currentId == null) return foods;

    final int index = foods.indexWhere((Food f) => f.id == currentId);
    if (index < 0) {
      final int inLibrary = all.indexWhere((Food f) => f.id == currentId);
      return inLibrary < 0 ? foods : <Food>[all[inLibrary], ...foods];
    }
    if (index == 0) return foods;

    return <Food>[
      foods[index],
      for (int i = 0; i < foods.length; i++)
        if (i != index) foods[i],
    ];
  }

  /// The library split into this line's own kitchen and the other one
  /// (spec §5.2, review F03).
  ///
  /// `IngredientMatcher.matchable` draws the same line for automatic
  /// matching. Drawing it here too is the review's F03: a recipe you cook was
  /// offering Chipotle's Chicken, Cheese and Sour Cream among the ordinary
  /// options, ranked on words alone, and a bowl's component is not a thing
  /// you cook with.
  ///
  /// It is a split and not a filter, because the matcher's own doc is right
  /// that choosing by hand is the override that must keep working. The second
  /// list is what makes the first one safe to scope.
  (List<Food>, List<Food>) _splitByKitchen(List<Food> pool) {
    final RecipeKind? kind = widget.kind;
    if (kind == null) return (pool, const <Food>[]);

    final bool wantRestaurant = kind == RecipeKind.eatenOut;
    final List<Food> own = <Food>[];
    final List<Food> elsewhere = <Food>[];
    for (final Food food in pool) {
      // Whatever is already on this line belongs in the main list, whichever
      // kitchen it came from. Somebody picked it on purpose, possibly through
      // this very heading, and demoting it next time would undo the decision
      // a little more each visit — the same defect `_withCurrentFirst` exists
      // to prevent, arriving by a different door.
      final bool mine =
          (food.source == FoodSource.restaurant) == wantRestaurant ||
          food.id == widget.currentFoodId;
      (mine ? own : elsewhere).add(food);
    }

    // Brendan's call, 2026-12-15: restaurant foods leave ingredient matching
    // entirely. The heading and its note were the careful version of an
    // offer that should not be made — a bowl's component is not a thing you
    // cook with, and keeping it one search away mostly meant keeping it one
    // mistaken tap away.
    //
    // Only this direction. Logging a meal you ordered still reaches your own
    // foods, because that is not ingredient matching and somebody eating out
    // may genuinely have had something from their own kitchen with it.
    //
    // `own` already holds whatever is on the line, from either kitchen, so a
    // line matched to a menu item before this keeps it and keeps showing it.
    // Dropping the list is not permission to overwrite a decision somebody
    // already made.
    if (!wantRestaurant) return (own, const <Food>[]);

    return (own, elsewhere);
  }

  /// The other kitchen's foods that the search actually asked for.
  ///
  /// Empty while the box is empty, which is the difference between offering
  /// an override and burying the list under one. The sheet opens pre-filled
  /// with the ingredient's wording, so "asked for" is the ordinary state when
  /// the word genuinely appears on a menu.
  List<Food> _otherKitchenMatches(List<Food> elsewhere) {
    if (elsewhere.isEmpty) return const <Food>[];
    final String query = _search.text;
    if (normaliseKey(query).isEmpty) return const <Food>[];

    final List<(Food, double)> scored = <(Food, double)>[
      for (final Food food in elsewhere)
        (food, wordCoverage(query, '${food.name} ${food.brand ?? ''}')),
    ];
    final List<(Food, double)> matched = <(Food, double)>[
      for (final (Food, double) entry in scored)
        if (entry.$2 > 0) entry,
    ]..sort(((Food, double) a, (Food, double) b) => b.$2.compareTo(a.$2));

    return <Food>[for (final (Food, double) entry in matched) entry.$1];
  }

  /// The one place a food leaves this sheet, so the tick cannot be forgotten
  /// on one of the three lists.
  void _choose(String foodId) =>
      Navigator.of(context).pop(FoodChoice(foodId, remember: _remember));

  String get _otherKitchenHeading => widget.kind == RecipeKind.eatenOut
      ? 'From your own foods'
      : 'From a restaurant menu';

  /// What the list in front of you is, said rather than implied.
  ///
  /// F03's fix scoped this list in Phase 1 and said nothing about it. A
  /// scoped list that does not announce its scope reads as the whole library
  /// with things missing from it — which is how somebody concludes a food
  /// they own has been lost, and enters it again.
  String get _ownKitchenHeading => widget.kind == RecipeKind.eatenOut
      ? "This restaurant's menu"
      : 'Your household foods';

  /// The scope as a short badge, for the line above the heading.
  String get _scopeBadge => widget.kind == RecipeKind.eatenOut
      ? 'EATEN OUT FOODS ONLY'
      : 'AT HOME FOODS ONLY';

  String get _otherKitchenNote => widget.kind == RecipeKind.eatenOut
      ? 'Not suggested for a meal you ordered. Choose one only if that is '
            'really what you ate.'
      : 'Not suggested for a recipe you cook. Choose one only if that is '
            'really the ingredient.';

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final library = ref.watch(foodLibraryProvider);
    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, controller) => DecoratedBox(
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(HearthRadius.xl),
          ),
        ),
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: ListView(
            key: const Key('ingredient-food-picker-scroll'),
            controller: controller,
            padding: const EdgeInsets.all(HearthSpacing.lg),
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    MediaQuery.textScalerOf(context).scale(14) > 20 &&
                            widget.authoredLine != null
                        ? 'Match'
                        : 'Match "${widget.ingredientName}"',
                    style: context.text.sectionHeader,
                  ),
                  // Says which of the two it is (review N20). "Unmatch"
                  // read as one act and did two: it took the food off this
                  // line and deleted the household's stored rule with it.
                  // Only the first happens here now; forgetting the rule
                  // is offered afterwards, and lives in full at
                  // /food/preferences.
                  if (widget.offerUnmatch && widget.currentFoodId != null)
                    TextButton(
                      onPressed: () =>
                          Navigator.of(context)
                              .pop(const FoodChoice(clearFoodSentinel)),
                      child: const Text('Remove from this recipe'),
                    ),
                ],
              ),
              if (widget.authoredLine != null) ...[
                const SizedBox(height: HearthSpacing.sm),
                IngredientFoodBanner(
                  capture: IngredientFoodCaptureScope.of(context)!,
                ),
              ],
              const SizedBox(height: HearthSpacing.sm),
              Text(
                'Choosing a food applies it to this recipe.',
                style: context.text.metadata.copyWith(color: colors.textMuted),
              ),
              if (widget.offerRemember)
                // A Material of its own, because this sheet's ground is a
                // painted `DecoratedBox` and a `ListTile` looks for the
                // nearest Material to put its ink on. Without this, Flutter
                // asserts — the splash would land behind the sheet.
                //
                // Not `dense`: this is a control somebody has to hit in a
                // kitchen, so it keeps the full target (§6.3).
                Material(
                  type: MaterialType.transparency,
                  child: CheckboxListTile(
                    key: const Key('picker-remember'),
                    value: _remember,
                    onChanged: (bool? next) =>
                        setState(() => _remember = next ?? false),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(
                      'Remember this choice for "${widget.ingredientName}"',
                      style: context.text.body,
                    ),
                    subtitle: Text(
                      'Shared with your household for future recipes. '
                      'Existing recipes stay as they are.',
                      style: context.text.metadata.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ),
              if (widget.offerSeasoning) ...[
                const SizedBox(height: HearthSpacing.sm),
                OutlinedButton.icon(
                  onPressed: () =>
                      Navigator.of(context)
                          .pop(const FoodChoice(noMatchNeededSentinel)),
                  icon: const Icon(Icons.grass_outlined, size: 18),
                  label: const Text(
                    'Mark as a seasoning instead',
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
              const SizedBox(height: HearthSpacing.md),
              TextField(
                controller: _search,
                onChanged: (value) {
                  ref.read(foodSearchProvider.notifier).search(value);
                  setState(() {});
                },
                style: context.text.body,
                decoration: InputDecoration(
                  hintText: 'Search your foods',
                  prefixIcon: Icon(Icons.search, color: colors.textMuted),
                ),
              ),
              const SizedBox(height: HearthSpacing.md),
              library.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, stack) =>
                    const Text('Could not read foods. Try again.'),
                data: (all) {
                  final pool = widget.offerModifiers
                      ? all.where((food) => !food.isDeleted).toList()
                      : eatableFoods(all);
                  final (foods, elsewhere) = _splitByKitchen(pool);
                  final visible = _rank(foods);
                  final otherKitchen = _otherKitchenMatches(elsewhere);
                  final defaultIds = widget.defaults
                      .map((food) => food.id)
                      .toSet();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.kind != null) ...[
                        Text(
                          _scopeBadge,
                          style: context.text.metadata.copyWith(
                            color: colors.accent,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: HearthSpacing.xxs),
                        Text(
                          _ownKitchenHeading,
                          style: context.text.sectionHeader,
                        ),
                        const SizedBox(height: HearthSpacing.sm),
                      ],
                      if (visible.isEmpty)
                        _NoFoods(
                          hasAny: foods.isNotEmpty,
                          ingredientName: widget.ingredientName,
                          onScanned: _useScanned,
                        ),
                      if (widget.defaults.isNotEmpty) ...[
                        _GroupLabel(
                          text: 'Your defaults for "${widget.ingredientName}"',
                        ),
                        for (final food in widget.defaults) ...[
                          _FoodOption(
                            key: Key('picker-default-${food.id}'),
                            food: food,
                            onChoose: _choose,
                            selected: food.id == widget.currentFoodId,
                            onEdit: food.id == widget.currentFoodId
                                ? () => _editFood(food.id)
                                : null,
                          ),
                          const SizedBox(height: HearthSpacing.sm),
                        ],
                        const _GroupLabel(text: 'Everything else'),
                      ],
                      for (final food in visible)
                        if (!defaultIds.contains(food.id)) ...[
                          _FoodOption(
                            key: Key('picker-option-${food.id}'),
                            food: food,
                            onChoose: _choose,
                            selected: food.id == widget.currentFoodId,
                            onEdit: food.id == widget.currentFoodId
                                ? () => _editFood(food.id)
                                : null,
                          ),
                          const SizedBox(height: HearthSpacing.sm),
                        ],
                      if (otherKitchen.isNotEmpty) ...[
                        _GroupLabel(text: _otherKitchenHeading),
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: HearthSpacing.sm,
                          ),
                          child: Text(
                            _otherKitchenNote,
                            style: context.text.metadata.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                        for (final food in otherKitchen) ...[
                          _FoodOption(
                            key: Key('picker-elsewhere-${food.id}'),
                            food: food,
                            onChoose: _choose,
                            selected: food.id == widget.currentFoodId,
                            onEdit: null,
                          ),
                          const SizedBox(height: HearthSpacing.sm),
                        ],
                      ],
                      ExternalFoodResults(
                        query: _search.text,
                        onSaved: _useScanned,
                      ),
                      // Below the foods, not above them (review F18). Three
                      // capture buttons sat between the search box and the
                      // first result, so the commonest outcome by far — the
                      // food is already here — was the one you had to read
                      // past. They are the answer to a question you only ask
                      // once the list has failed you, so they sit where that
                      // happens and say which question they answer.
                      const SizedBox(height: HearthSpacing.lg),
                      // Below the foods, not above them (review F18). Three
                      // capture buttons sat between the search box and the
                      // first result, so the commonest outcome by far — the
                      // food is already here — was the one you had to read
                      // past. They are the answer to a question you only ask
                      // once the list has failed you, so they sit where that
                      // happens and say which question they answer.
                      //
                      // Shown rather than folded: this is a draggable sheet,
                      // and a disclosure below a long list has to be scrolled
                      // to before it can be opened — which in a sheet is the
                      // same gesture that dismisses it.
                      Text(
                        "Can't find your food?",
                        style: context.text.sectionHeader,
                      ),
                      const SizedBox(height: HearthSpacing.xs),
                      Text(
                        'Scan it, read its label, or enter it by hand.',
                        style: context.text.metadata.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                      const SizedBox(height: HearthSpacing.sm),
                      Wrap(
                        spacing: HearthSpacing.sm,
                        runSpacing: HearthSpacing.sm,
                        children: <Widget>[
                          _ScanButton(onScanned: _useScanned),
                          if (canReadLabels(ref))
                            TextButton.icon(
                              key: const Key('ingredient-picker-label'),
                              onPressed: _capturing
                                  ? null
                                  : () => _createFood(readLabel: true),
                              icon: const Icon(Icons.document_scanner_outlined),
                              label: const Text('Read label'),
                            ),
                          TextButton.icon(
                            key: const Key('ingredient-picker-manual'),
                            onPressed: _capturing
                                ? null
                                : () => _createFood(readLabel: false),
                            icon: const Icon(Icons.edit_note),
                            label: const Text('Enter nutrition'),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A heading above a run of options.
class _GroupLabel extends StatelessWidget {
  const _GroupLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: HearthSpacing.xs),
    child: Text(
      text,
      style: context.text.metadata.copyWith(color: context.colors.textMuted),
    ),
  );
}

class _FoodOption extends StatelessWidget {
  const _FoodOption({
    required this.food,
    required this.selected,
    required this.onChoose,
    this.onEdit,
    super.key,
  });

  final Food food;
  final bool selected;

  /// Pops the sheet with this food *and* whatever the remember box says. The
  /// row cannot pop by itself any more: the tick is sheet state, and a row
  /// that returned a bare id would silently drop it.
  final ValueChanged<String> onChoose;

  /// Set only on the currently-matched option: editing makes sense for the
  /// food already attached to this line, not for every alternative on offer.
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final ServingOption? serving = food.defaultServing;

    return Semantics(
      button: true,
      selected: selected,
      label:
          '${food.name}. '
          '${serving == null ? 'No serving size' : '${serving.macros.kcal.round()} calories per ${QuantityFormat.formatAsAuthored(serving.amount)}'}'
          '${selected ? '. Currently matched.' : ''}',
      onTap: () => onChoose(food.id),
      excludeSemantics: true,
      child: Material(
        color: selected ? colors.surfaceSunken : colors.surface,
        borderRadius: BorderRadius.circular(HearthRadius.md),
        child: InkWell(
          onTap: () => onChoose(food.id),
          borderRadius: BorderRadius.circular(HearthRadius.md),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(HearthRadius.md),
              border: Border.all(
                color: selected ? colors.outlineStrong : colors.outline,
              ),
            ),
            padding: const EdgeInsets.all(HearthSpacing.md),
            child: Row(
              children: <Widget>[
                if (selected) ...<Widget>[
                  Icon(Icons.check, size: 18, color: colors.accent),
                  const SizedBox(width: HearthSpacing.sm),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        food.brand == null
                            ? food.name
                            : '${food.name}  ·  ${food.brand}',
                        style: context.text.ingredient,
                      ),
                      if (serving != null) ...<Widget>[
                        const SizedBox(height: HearthSpacing.xxs),
                        Text(
                          '${serving.macros.kcal.round()} kcal per '
                          '${QuantityFormat.formatAsAuthored(serving.amount)}',
                          style: context.text.metadata.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (onEdit != null)
                  Semantics(
                    button: true,
                    label: "Edit ${food.name}'s details",
                    onTap: onEdit,
                    excludeSemantics: true,
                    child: IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 20),
                      tooltip: 'Edit this food',
                      color: colors.textSecondary,
                      onPressed: onEdit,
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

/// The button that opens the scanner and reports what it settled on.
class _ScanButton extends StatelessWidget {
  const _ScanButton({required this.onScanned});

  final ValueChanged<String> onScanned;

  Future<void> _scan(BuildContext context) async {
    final String? foodId = await context.push<String>(
      '/food/scan?pick=1',
      extra: IngredientFoodCaptureScope.routeExtra(context),
    );
    if (context.mounted && foodId != null) onScanned(foodId);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Scan a barcode to match this ingredient',
    onTap: () => _scan(context),
    excludeSemantics: true,
    child: IconButton.filledTonal(
      icon: const Icon(Icons.qr_code_scanner),
      tooltip: 'Scan a barcode',
      onPressed: () => _scan(context),
    ),
  );
}

class _NoFoods extends StatelessWidget {
  const _NoFoods({
    required this.hasAny,
    required this.ingredientName,
    required this.onScanned,
  });

  final bool hasAny;
  final String ingredientName;
  final ValueChanged<String> onScanned;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(HearthSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          // Only ever about the household's own foods: results from further
          // afield may well be listed directly underneath this.
          Text(
            hasAny
                ? 'None of your foods match.'
                : 'Your food library is empty.',
            style: context.text.body,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: HearthSpacing.sm),
          Text(
            'If you have the packet, scan it — "$ingredientName" is matched '
            'and filed in one go.',
            style: context.text.metadata.copyWith(
              color: context.colors.textMuted,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: HearthSpacing.md),
          FilledButton.icon(
            onPressed: () async {
              final String? foodId = await context.push<String>(
                '/food/scan?pick=1',
                extra: IngredientFoodCaptureScope.routeExtra(context),
              );
              if (context.mounted && foodId != null) onScanned(foodId);
            },
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('Scan a barcode'),
          ),
        ],
      ),
    ),
  );
}
