import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/a11y/accessibility.dart';
import '../../app/widgets/error_summary.dart';
import '../../app/widgets/labelled_field.dart';
import '../../app/widgets/unsaved_work_guard.dart';
import '../../data/adapters/label_reader.dart';
import '../../data/local/editor_draft_store.dart';
import '../../domain/format/serving_format.dart';
import '../../domain/models/food.dart';
import '../../domain/parsing/amount_parser.dart';
import '../../domain/shopping/walmart_link_reading.dart';
import '../../domain/shopping/walmart_product.dart';
import '../../domain/units/mass_display_mode.dart';
import '../../domain/units/unit.dart';
import 'food_draft.dart';
import 'ingredient_food_capture.dart';
import 'read_label_sheet.dart';
import 'read_walmart_link_sheet.dart';
import 'walmart_link_controller.dart';
import 'walmart_link_field.dart';
import '../plan/log_sheet.dart';
import '../plan/logging_intent.dart';

/// Create or edit a food (spec §5.5).
///
/// Also the review screen a barcode scan lands on: [initialDraft] arrives
/// prefilled from Open Food Facts or USDA, and nothing reaches the library
/// until it is read and saved from here (CLAUDE.md rule 4). Every field stays
/// editable, because a packet's own numbers are sometimes wrong and the user's
/// correction has to win.
class FoodEditorScreen extends ConsumerStatefulWidget {
  const FoodEditorScreen({
    this.foodId,
    this.initialDraft,
    this.initialLabel,
    this.intent,
    super.key,
  });

  final String? foodId;

  /// The meal this food is being created for, when it is (spec §5.2,
  /// S01–S05).
  ///
  /// When set, a successful save hands the new food straight to the log sheet
  /// for that day and slot, so the portion is chosen in the meal it was
  /// created for. The alternative — and what happened before — is being
  /// returned to a library screen to find the food you just made.
  ///
  /// The same contract the restaurant path has used all along, extended
  /// rather than duplicated.
  final LoggingIntent? intent;

  /// A food already filled in — from a barcode lookup, or from a miss that
  /// carries only the number. Ignored when [foodId] is set: an existing food
  /// loads its own values.
  final FoodDraft? initialDraft;

  /// A label read on the way here, merged in once the food has loaded.
  ///
  /// Separate from [initialDraft] because it has to be applied *after* an
  /// existing food's own values, not instead of them: the case it comes from
  /// is a flagged ingredient whose food has grams and needs a cup, and
  /// [FoodDraft.withLabel] is what keeps both.
  final LabelReading? initialLabel;

  @override
  ConsumerState<FoodEditorScreen> createState() => _FoodEditorScreenState();
}

class _FoodEditorScreenState extends ConsumerState<FoodEditorScreen> {
  late FoodDraft _draft = _applyInitialLabel(
    widget.initialDraft ?? FoodDraft.blank(),
  );
  late WalmartLinkReading _lastWalmartReading =
      widget.initialLabel?.walmartLink ?? const WalmartLinkReading.notFound();
  bool _loaded = false;
  bool _saving = false;
  String? _saveError;

  // A new food keeps its ID through a failed save/return attempt. In
  // particular, draft cleanup can fail after the food was already committed.
  final String _newFoodId = const Uuid().v4();
  late final String _openedHousehold;
  late final String _openedUser;

  @override
  void initState() {
    super.initState();
    _openedHousehold = ref.read(currentHouseholdIdProvider);
    _openedUser = ref.read(currentUserIdProvider);
  }

  bool get _sameAccount =>
      mounted &&
      ref.read(currentHouseholdIdProvider) == _openedHousehold &&
      ref.read(currentUserIdProvider) == _openedUser;
  bool get _canReturnFood =>
      _sameAccount && (ModalRoute.of(context)?.isCurrent ?? false);

  /// Waits out a burst of editing before writing the draft down (review N01).
  Timer? _draftTimer;

  /// True once a restore has been offered, so a rebuild does not ask again.
  bool _draftAsked = false;

  /// What the food's `updatedAt` was when this editor opened, for the
  /// stale-draft check.
  DateTime? _sourceUpdatedAt;

  /// The food as the editor opened on it, for the unsaved-work guard
  /// (review F01).
  ///
  /// A comparison rather than a flag set on every edit, so changing a field
  /// and changing it back leaves the editor clean. An editor that asks when
  /// nothing actually differs teaches people to press Discard without reading
  /// it, and then it is not a guard.
  late FoodDraft _openedDraft = _draft;

  bool get _isDirty => _restored || _draft != _openedDraft;

  /// True once a draft has been put back. Work recovered is still work
  /// unsaved, however closely it happens to match its own baseline.
  bool _restored = false;
  bool _showErrors = false;

  /// What a refused save needs in order to be more than a flag (review F01).
  ///
  /// `_save` used to set `_showErrors` and return. Every message was already
  /// rendered inline beside its own field — and if the field was below the
  /// fold, or inside the collapsed minor-nutrient disclosure on a serving row,
  /// pressing Save appeared to do nothing at all. The button did not even
  /// change. Somebody with a long form and a bad amount on row three has no
  /// way to find out why their food will not save.
  ///
  /// A key and a node per addressable field, so a problem can be scrolled to
  /// and typed in. Keyed by serving id rather than by index, because a removed
  /// row shifts every index after it.
  final ScrollController _scroll = ScrollController();
  final GlobalKey _nameKey = GlobalKey();
  final FocusNode _nameFocus = FocusNode(debugLabel: 'food-name');
  final GlobalKey _restaurantKey = GlobalKey();
  final FocusNode _restaurantFocus = FocusNode(debugLabel: 'food-restaurant');
  final GlobalKey _servingsKey = GlobalKey();
  final Map<String, GlobalKey> _servingKeys = <String, GlobalKey>{};
  final Map<String, FocusNode> _servingFocus = <String, FocusNode>{};

  GlobalKey _keyForServing(String id) =>
      _servingKeys.putIfAbsent(id, GlobalKey.new);

  FocusNode _focusForServing(String id) => _servingFocus.putIfAbsent(
    id,
    () => FocusNode(debugLabel: 'serving-amount-$id'),
  );

  /// Everything standing between this draft and a save, in the order the form
  /// shows it — which is the order somebody will work through them.
  List<FormProblem> get _problems => <FormProblem>[
    if (_draft.nameError case final String message)
      FormProblem(
        message: message,
        fieldLabel: 'Name',
        goTo: () => _goTo(_nameKey, _nameFocus),
      ),
    if (_restaurantError case final String message)
      FormProblem(
        message: message,
        fieldLabel: 'Restaurant',
        goTo: () => _goTo(_restaurantKey, _restaurantFocus),
      ),
    if (_draft.servingsError case final String message)
      FormProblem(
        message: message,
        fieldLabel: 'Serving sizes',
        goTo: () => _goTo(_servingsKey),
      ),
    for (final ServingProblem problem in _draft.servingProblems)
      FormProblem(
        message: problem.message,
        fieldLabel: 'Serving amount',
        goTo: problem.servingId == null
            ? () => _goTo(_servingsKey)
            : () => _goTo(
                _keyForServing(problem.servingId!),
                _focusForServing(problem.servingId!),
              ),
      ),
    if (_draft.macrosError case final String message)
      FormProblem(
        message: message,
        fieldLabel: 'Serving sizes',
        goTo: () => _goTo(_servingsKey),
      ),
    if (_draft.packageNutritionNeedsConfirmation)
      FormProblem(
        message:
            'Confirm these package servings, or remove the link, before '
            'saving.',
        fieldLabel: 'Package details',
        goTo: () => _goTo(_packageKey),
      ),
  ];

  final GlobalKey _packageKey = GlobalKey();

  /// Scroll a field into view and put the cursor in it.
  ///
  /// Both halves matter and for different reasons: the scroll is for someone
  /// looking at the screen, the focus for someone navigating by keyboard or
  /// listening to a screen reader, who would otherwise be told a field exists
  /// without being taken to it.
  void _goTo(GlobalKey key, [FocusNode? focus]) {
    final BuildContext? target = key.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        alignment: 0.15,
        duration: A11y.motion(context, const Duration(milliseconds: 240)),
        curve: Curves.easeOut,
      );
    }
    focus?.requestFocus();
  }

  /// What the food's provenance was before the restaurant switch touched it,
  /// so turning it back off restores the truth rather than saying "manual".
  late final FoodSource _wasSource = _draft.source == FoodSource.restaurant
      ? FoodSource.manual
      : _draft.source;

  bool get _isRestaurant => _draft.source == FoodSource.restaurant;

  /// A restaurant food with no restaurant on it cannot be grouped into a menu
  /// and would never appear in the builder — so it is asked for rather than
  /// silently accepted.
  String? get _restaurantError =>
      _isRestaurant && _draft.brand.trim().isEmpty ? 'Which restaurant?' : null;

  /// Units offered for a serving size, in groups.
  ///
  /// Grouped rather than listed flat because the third group is the reason it
  /// grew: a tub of protein powder is sold by the scoop and a cereal box by
  /// the bar, and a packet word buried below `fl oz` is a packet word nobody
  /// finds. Weights first — most labels lead with one.
  static final Map<String, List<Unit>> _servingUnits = <String, List<Unit>>{
    'Weight': <Unit>[Units.gram, Units.kilogram, Units.ounce, Units.pound],
    'Volume': <Unit>[
      Units.millilitre,
      Units.litre,
      Units.tsp,
      Units.tbsp,
      Units.cup,
      Units.flOz,
    ],
    'Packets and pieces': <Unit>[
      Units.item,
      Units.slice,
      Units.piece,
      Units.scoop,
      Units.bar,
      Units.patty,
      Units.square,
      Units.stick,
      Units.tortilla,
      Units.package,
      Units.packet,
      Units.container,
      Units.bottle,
      Units.can,
    ],
  };

  FoodDraft _applyInitialLabel(FoodDraft draft) => widget.initialLabel == null
      ? draft
      : draft.withLabel(widget.initialLabel!);

  /// Fills the draft from a photographed label (spec §5.5).
  ///
  /// Merged rather than replacing: the case this exists for is a food that
  /// already has grams and needs a cup, and a typed name must survive a
  /// picture. [FoodDraft.withLabel] holds those rules.
  ///
  /// Nothing is saved — this is the review screen, and it stays one.
  Future<void> _readLabel() async {
    final LabelReading? reading = await showReadLabelSheet(context);
    if (reading == null || !mounted) return;
    setState(() {
      _draft = _draft.withLabel(reading);
      _lastWalmartReading = reading.walmartLink;
    });

    if (reading.uncertain.isEmpty) return;
    // §5.3's flag-never-guess, at the one moment it matters: the user is
    // looking at numbers they are about to trust.
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          reading.uncertain.length == 1
              ? 'Worth checking: ${reading.uncertain.single.note}'
              : '${reading.uncertain.length} figures were hard to read — '
                    'check them against the packet.',
        ),
      ),
    );
  }

  Future<void> _readWalmartLink() async {
    final reading = await showReadWalmartLinkSheet(context);
    if (!mounted || reading == null) return;
    setState(() {
      _draft = _draft.withWalmartLink(reading);
      _lastWalmartReading = reading;
    });
  }

  Future<void> _save() async {
    if (_saving || !_canReturnFood) return;
    if (!_draft.isValid ||
        _restaurantError != null ||
        _draft.packageNutritionNeedsConfirmation) {
      setState(() => _showErrors = true);
      // After the frame that renders the summary, so the fields it points at
      // exist to be scrolled to — and only the first, because moving the
      // cursor twice would land somebody somewhere they did not ask to be.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final List<FormProblem> problems = _problems;
        if (problems.isNotEmpty) problems.first.goTo();
      });
      return;
    }
    bool needsFoodId = _draft.existingId == null;
    final food = _draft.toFood(
      idFactory: () {
        // toFood requests the food ID before any missing serving IDs.
        if (needsFoodId) {
          needsFoodId = false;
          return _newFoodId;
        }
        return const Uuid().v4();
      },
    );
    bool committed = false;
    final repository = ref.read(foodRepositoryProvider);
    final drafts = ref.read(editorDraftStoreProvider);
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final duplicates = await repository.likelyDuplicatesOf(food);
      if (!mounted || !_canReturnFood) return;
      if (duplicates.isNotEmpty) {
        final choice = await _confirmDuplicate(duplicates);
        if (!_canReturnFood || choice == null || choice.isGoBack) return;
        if (choice.existingId case final String id) {
          await drafts.clear(kind: 'food', targetId: widget.foodId);
          if (!mounted || !_canReturnFood) return;
          _restored = false;
          // The food they chose is an existing one, and it is just as much
          // the answer to "what am I logging" as a new one would be. Taking
          // the duplicate instead of writing a second copy must not cost
          // somebody the meal they were in the middle of.
          await _finishForIntent(id);
          return;
        }
      }
      if (!mounted || !_canReturnFood) return;
      await repository.save(food);
      committed = true;
      if (!mounted || !_canReturnFood) return;
      await drafts.clear(kind: 'food', targetId: widget.foodId);
      if (!mounted || !_canReturnFood) return;
      _restored = false;
      await _finishForIntent(food.id);
    } catch (_) {
      if (_canReturnFood) {
        setState(
          () =>
              _saveError = committed ? 'Food saved. Tap Save again to finish.' : 'Could not save this food. Your entries are still here. Try Save again.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// How many duplicates the warning lists before it starts counting.
  static const int _shown = 3;

  /// What the warning came back with.
  ///
  /// Three answers rather than two: go back, save a second copy, or use the
  /// one already there. The third is the obvious one and was the one missing
  /// (review N05).
  /// Leaves the editor, and onto the meal the food was created for.
  ///
  /// With no intent this is the old behaviour exactly: pop, returning the id,
  /// for whoever pushed us. With one, the log sheet opens here, on this
  /// context, pointed at the food that was just saved — the same shape the
  /// recipe editor uses for a restaurant variation, and for the same reason.
  ///
  /// The sheet is awaited before the pop, so the editor's own context is
  /// still alive underneath it. Cancelling the sheet writes no meal and still
  /// leaves the food saved, which is the right pair of outcomes: the food was
  /// reviewed and the portion was not.
  ///
  /// The day and the slot come from the intent that travelled here, never
  /// from the clock.
  Future<void> _finishForIntent(String foodId) async {
    if (widget.intent case final LoggingIntent intent) {
      await showLogSheet(
        context,
        date: intent.date,
        slot: intent.slot,
        initialFoodId: foodId,
        initialIntent: intent,
      );
      if (!mounted) return;
    }
    if (!_canReturnFood) return;
    Navigator.of(context).pop(foodId);
  }

  Future<_DuplicateChoice?> _confirmDuplicate(List<Food> duplicates) {
    final HearthColors colors = context.colors;

    // Only when creating. On an edit the editor hands back the id of the food
    // it was asked to edit, and handing back a different food would answer a
    // question nobody asked — losing the edit with it.
    final bool canUseExisting = widget.foodId == null;

    return showDialog<_DuplicateChoice>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: colors.surfaceElevated,
        // Title and content in one scroll view. At three times the text on a
        // 320-point phone the title alone runs to three lines and the two
        // actions wrap to two rows, which between them leave the content
        // negative height — a scrollable content box cannot help with that,
        // because the overflow is the dialog's own column (spec §6.3).
        scrollable: true,
        title: Text(
          'Already in your library?',
          style: context.text.sectionHeader,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              duplicates.length == 1
                  ? 'This looks like a food you already have:'
                  : 'This looks like foods you already have:',
              style: context.text.body,
            ),
            const SizedBox(height: HearthSpacing.sm),
            for (final Food duplicate in duplicates.take(_shown))
              _DuplicateRow(
                food: duplicate,
                onUse: canUseExisting
                    ? () =>
                          Navigator.of(context)
                              .pop(_DuplicateChoice.existing(duplicate.id))
                    : null,
              ),
            // Said rather than silently dropped. The cap is a length choice,
            // and now that one of these rows is a *choice* it would otherwise
            // hide candidates without admitting to it — the one somebody
            // wanted could be the fourth.
            if (duplicates.length > _shown)
              Text(
                duplicates.length - _shown == 1
                    ? 'and 1 more like it'
                    : 'and ${duplicates.length - _shown} more like it',
                style: context.text.metadata.copyWith(color: colors.textMuted),
              ),
            const SizedBox(height: HearthSpacing.md),
            Text(
              'You can still save it — two things can share a name.',
              style: context.text.metadata.copyWith(color: colors.textMuted),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(const _DuplicateChoice.goBack()),
            child: const Text('Go back'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(const _DuplicateChoice.saveAnyway()),
            child: const Text('Save anyway'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool editing = widget.foodId != null;

    if (editing && !_loaded) {
      final AsyncValue<Food?> existing = ref.watch(
        foodByIdProvider(widget.foodId!),
      );
      return existing.when(
        loading: () =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
        error: (Object e, StackTrace s) => Scaffold(
          body: Center(child: Text('Could not open that food.\n$e')),
        ),
        data: (Food? food) {
          if (food == null) {
            return const Scaffold(
              body: Center(child: Text('That food no longer exists.')),
            );
          }
          _draft = _applyInitialLabel(FoodDraft.fromFood(food));
          _sourceUpdatedAt = food.updatedAt?.toUtc();
          // The food as opened is the one just loaded, not the blank draft
          // the field initialiser saw — without this every existing food is
          // dirty the moment it appears.
          _openedDraft = _draft;
          _loaded = true;
          return _form(context);
        },
      );
    }

    return _form(context);
  }

  Widget _form(BuildContext context) {
    // Hooked to the rebuild rather than to each mutation: every change here
    // goes through `setState`, so this fires once per change with no call
    // site left to forget. It only arms a timer, so a build stays a build.
    _rememberDraft();
    WidgetsBinding.instance.addPostFrameCallback((_) => _offerDraft());

    final HearthColors colors = context.colors;
    final double gutter = MediaQuery.sizeOf(context).width >= 840
        ? HearthSpacing.gutterExpanded
        : HearthSpacing.gutterCompact;

    return UnsavedWorkGuard(
      isDirty: () => _isDirty,
      what: 'food',
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          backgroundColor: colors.surface,
          surfaceTintColor: Colors.transparent,
          title: Text(switch ((widget.foodId, widget.initialDraft)) {
            (final String? id, _) when id != null => 'Edit food',
            (_, final FoodDraft? draft)
                when draft?.barcode.isNotEmpty ?? false =>
              'Check and save',
            _ => 'New food',
          }, style: context.text.sectionHeader),
          leading: MediaQuery.textScalerOf(context).scale(14) > 20
              ? IconButton(
                  onPressed: _saving ? null : _cancel,
                  tooltip: 'Cancel',
                  icon: const Icon(Icons.close),
                )
              : TextButton(
                  onPressed: _saving ? null : _cancel,
                  child: const Text('Cancel'),
                ),
          leadingWidth: 88,
          actions: <Widget>[
            Padding(
              padding: const EdgeInsets.only(right: HearthSpacing.sm),
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Saving…' : 'Save'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          // `SingleChildScrollView`, not a `ListView`, and that is the
          // mechanism F01 needs. A lazy list builds only what is near the
          // viewport, so a serving row four down the form has no
          // `BuildContext` — and `Scrollable.ensureVisible` cannot scroll to
          // a widget that does not exist yet. Every child of this form is
          // constructed on every build anyway; this only makes the elements
          // follow, which is what makes "go to the field" work at all.
          child: SingleChildScrollView(
            key: const Key('food-editor-scroll'),
            controller: _scroll,
            padding: EdgeInsets.all(gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (_showErrors && _problems.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: HearthSpacing.md),
                    child: FormErrorSummary(problems: _problems),
                  ),
                if (_saveError != null) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _saveError!,
                      style: context.text.body.copyWith(color: colors.error),
                    ),
                  ),
                  const SizedBox(height: HearthSpacing.md),
                ],
                if (IngredientFoodCaptureScope.of(context)
                    case final capture?) ...[
                  IngredientFoodBanner(capture: capture),
                  const SizedBox(height: HearthSpacing.lg),
                ],
                LabelledField(
                  label: 'Name',
                  value: _draft.name,
                  hint: 'Greek yogurt',
                  fieldKey: _nameKey,
                  focusNode: _nameFocus,
                  errorText: _showErrors ? _draft.nameError : null,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (String v) =>
                      setState(() => _draft = _draft.copyWith(name: v)),
                ),
                const SizedBox(height: HearthSpacing.lg),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: LabelledField(
                        // The restaurant *is* the brand — a food from Chipotle is
                        // branded Chipotle, and that one string is what groups a
                        // menu together. Only the label changes, so nothing has to
                        // be re-typed when the switch below is flipped.
                        label: _isRestaurant ? 'Restaurant' : 'Brand',
                        fieldKey: _restaurantKey,
                        focusNode: _restaurantFocus,
                        value: _draft.brand,
                        hint: _isRestaurant ? 'Chipotle' : null,
                        errorText: _showErrors ? _restaurantError : null,
                        textCapitalization: TextCapitalization.words,
                        onChanged: (String v) =>
                            setState(() => _draft = _draft.copyWith(brand: v)),
                      ),
                    ),
                    const SizedBox(width: HearthSpacing.md),
                    Expanded(
                      child: _isRestaurant
                          // Where it sits on their menu, so the builder can lay it
                          // out the way they do rather than A to Z (spec §5.2).
                          // Optional: an unsectioned item is listed last, not
                          // hidden.
                          ? LabelledField(
                              label: 'Menu section',
                              value: _draft.menuGroup,
                              hint: 'Proteins',
                              textCapitalization: TextCapitalization.words,
                              onChanged: (String v) => setState(
                                () => _draft = _draft.copyWith(menuGroup: v),
                              ),
                            )
                          // Nothing to tag with a shop. You do not buy a burrito
                          // bowl's chicken at Costco.
                          : LabelledField(
                              label: 'Store',
                              value: _draft.storeTag,
                              hint: 'Costco',
                              textCapitalization: TextCapitalization.words,
                              onChanged: (String v) => setState(
                                () => _draft = _draft.copyWith(storeTag: v),
                              ),
                            ),
                    ),
                  ],
                ),
                const SizedBox(height: HearthSpacing.sm),
                // The same control the other two food-level answers use, rather
                // than a hand-rolled row: SwitchListTile merges its own semantics,
                // so a screen reader says "From a restaurant, switch, off" as one
                // thing (§6.3).
                SwitchListTile.adaptive(
                  value: _isRestaurant,
                  onChanged: (bool on) => setState(() {
                    _draft = _draft.copyWith(
                      source: on ? FoodSource.restaurant : _wasSource,
                      // A shop tag means nothing on a menu item, and leaving one
                      // behind would group a burrito bowl under Costco.
                      storeTag: on ? '' : null,
                      // And a deduction is a menu row. Left set, it would be a
                      // switch nobody can see — the one below is gated on this —
                      // on a food nothing in the app can reach.
                      isModifier: on && _draft.isModifier,
                    );
                  }),
                  title: Text('From a restaurant', style: context.text.body),
                  subtitle: Text(
                    'Never matched into a recipe you cook — your chicken breast '
                    'and their chicken are not the same food. Shows up when you '
                    'build a meal you ate out.',
                    style: context.text.metadata.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                  contentPadding: EdgeInsets.zero,
                ),
                const SizedBox(height: HearthSpacing.lg),
                // Only on a restaurant food. A deduction is a menu row — "make it
                // a lettuce wrap" — and there is nothing in a household's own
                // pantry that takes calories away.
                if (_isRestaurant) ...<Widget>[
                  SwitchListTile.adaptive(
                    value: _draft.isModifier,
                    onChanged: (bool on) => setState(
                      () => _draft = _draft.copyWith(isModifier: on),
                    ),
                    title: Text(
                      'This takes away rather than adds',
                      style: context.text.body,
                    ),
                    subtitle: Text(
                      '"Make it a lettuce wrap", −180 calories. Enter the numbers '
                      'with their minus signs, as the sheet prints them. A '
                      'deduction is only ever picked in the eat-out builder, '
                      'against something you actually ordered.',
                      style: context.text.metadata.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                    contentPadding: EdgeInsets.zero,
                  ),
                  const SizedBox(height: HearthSpacing.lg),
                ],
                // Only when there is something to confirm. A food with real
                // numbers on it has no zeros to vouch for, and offering the
                // question anyway would invite somebody to answer it wrongly.
                if (_draft.looksZeroCalorie) ...<Widget>[
                  SwitchListTile.adaptive(
                    value: _draft.isZeroCalorie,
                    onChanged: (bool on) => setState(
                      () => _draft = _draft.copyWith(isZeroCalorie: on),
                    ),
                    title: Text(
                      'This really is 0 calories',
                      style: context.text.body,
                    ),
                    subtitle: Text(
                      'Black coffee, sparkling water, a zero-calorie sweetener. '
                      'Without this, a food with nothing on it is treated as one '
                      'whose numbers are missing.',
                      style: context.text.metadata.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                    contentPadding: EdgeInsets.zero,
                  ),
                  const SizedBox(height: HearthSpacing.lg),
                ],
                // A standing choice, not a one-off correction. Marking it here
                // rather than from the library is deliberate: this is the screen
                // where you have just decided what this food *is*.
                SwitchListTile.adaptive(
                  value: _draft.isDefault,
                  onChanged: (bool on) =>
                      setState(() => _draft = _draft.copyWith(isDefault: on)),
                  title: Text('Use this by default', style: context.text.body),
                  subtitle: Text(
                    'Recipes calling for this will match it on their own. Several '
                    'kinds of one thing can each be a default — whole and 2% milk '
                    'both — and a recipe that does not say which will ask.',
                    style: context.text.metadata.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                  contentPadding: EdgeInsets.zero,
                ),
                const SizedBox(height: HearthSpacing.lg),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: HearthSpacing.sm,
                  children: <Widget>[
                    Text('Serving sizes', style: context.text.sectionHeader),
                    // §5.5's fallback chain ends at manual entry, and this is
                    // manual entry with the typing removed. It leads because it
                    // is the faster path for anything with a panel on it, and
                    // because it is the only thing here that can produce a weight
                    // and a volume for the same portion — the pair a recipe line
                    // measured in cups needs from a food sold by weight.
                    if (canReadLabels(ref))
                      TextButton.icon(
                        onPressed: _readLabel,
                        icon: const Icon(
                          Icons.document_scanner_outlined,
                          size: 18,
                        ),
                        label: const Text('Read label'),
                      ),
                    TextButton.icon(
                      onPressed: () => setState(
                        () => _draft = _draft.copyWith(
                          servings: <ServingDraft>[
                            ..._draft.servings,
                            // A stable id from the moment the row exists, not
                            // invented later by `toFood` -- a package/nutrition
                            // relationship (spec R9-R11) the user links to this
                            // row has to keep pointing at it through every
                            // rebuild between now and Save.
                            ServingDraft(id: const Uuid().v4()),
                          ],
                        ),
                      ),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add'),
                    ),
                  ],
                ),
                if (_showErrors && _draft.servingsError != null)
                  Padding(
                    key: _servingsKey,
                    padding: const EdgeInsets.only(bottom: HearthSpacing.sm),
                    child: Text(
                      _draft.servingsError!,
                      style: context.text.metadata.copyWith(
                        color: colors.error,
                      ),
                    ),
                  ),
                // Shown whether or not Save has been pressed. The hosted database
                // refuses a negative outright and nothing local does, so a save
                // that looked fine would sit in the queue and fail on the way up
                // — better to say so beside the number that caused it.
                if (_draft.macrosError case final String message)
                  Padding(
                    padding: const EdgeInsets.only(bottom: HearthSpacing.sm),
                    child: Text(
                      message,
                      style: context.text.metadata.copyWith(
                        color: colors.error,
                      ),
                    ),
                  ),
                const SizedBox(height: HearthSpacing.sm),
                for (int i = 0; i < _draft.servings.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: HearthSpacing.md),
                    child: _ServingRow(
                      // Keyed by the row's own id, so its state -- the minor
                      // nutrient disclosure, and the unit dropdown's initial
                      // value -- follows the row rather than its position. An
                      // unkeyed row left the first position showing the
                      // starter's unit after a read replaced it (spec R11).
                      key: ValueKey<String>(_draft.servings[i].id ?? 'row-$i'),
                      serving: _draft.servings[i],
                      units: _servingUnits,
                      // The row carries its own anchor and cursor, so a
                      // refused save can take somebody to the amount that
                      // refused it rather than to the section it is in.
                      amountKey: _keyForServing(
                        _draft.servings[i].id ?? 'row-$i',
                      ),
                      amountFocus: _focusForServing(
                        _draft.servings[i].id ?? 'row-$i',
                      ),
                      amountError: _showErrors
                          ? _draft.servings[i].isTouched
                                ? _draft.servings[i].amountProblem
                                : null
                          : null,
                      canRemove: _draft.servings.length > 1,
                      onChanged: (ServingDraft updated) => setState(() {
                        final List<ServingDraft> next = <ServingDraft>[
                          ..._draft.servings,
                        ];
                        next[i] = updated;
                        _draft = _draft.copyWith(servings: next);
                      }),
                      onRemove: () => setState(() {
                        final List<ServingDraft> next = <ServingDraft>[
                          ..._draft.servings,
                        ]..removeAt(i);
                        _draft = _draft.copyWith(servings: next);
                      }),
                    ),
                  ),

                const SizedBox(height: HearthSpacing.lg),
                // Optional, and skippable for most foods. Filling it in is what
                // turns "Take it shopping" from a search into a basket (§5.7).
                Text('Buying it at Walmart', style: context.text.label),
                const SizedBox(height: HearthSpacing.xs),
                Text(
                  'Paste a product link or read one from a screenshot. Hearth remembers which product this '
                  'is, so "Take it shopping" can fill a basket rather than open '
                  'a search.',
                  style: context.text.metadata.copyWith(
                    color: context.colors.textMuted,
                  ),
                ),
                const SizedBox(height: HearthSpacing.sm),
                LabelledField(
                  label: 'Walmart link or item number',
                  value: _draft.walmartItemId,
                  hint: 'walmart.com/ip/…/10450479',
                  onChanged: (String v) => setState(() {
                    _draft = _draft.copyWith(walmartItemId: v);
                    _lastWalmartReading = const WalmartLinkReading.notFound();
                  }),
                ),
                const SizedBox(height: HearthSpacing.sm),
                WalmartLinkActions(
                  value: _draft.walmartItemId,
                  reading: _lastWalmartReading,
                  canRead: ref.watch(walmartLinkReaderProvider) != null,
                  onRead: _readWalmartLink,
                  onReplace: () => setState(() {
                    _draft = _draft.withWalmartLink(
                      _lastWalmartReading,
                      replace: true,
                    );
                  }),
                  onKeep: () => setState(() {
                    _lastWalmartReading = const WalmartLinkReading.notFound();
                  }),
                ),
                if (_draft.walmartItemId.trim().isNotEmpty &&
                    !WalmartProduct.looksValid(
                      _draft.walmartItemId,
                    )) ...<Widget>[
                  const SizedBox(height: HearthSpacing.xs),
                  // Said here rather than discovered at the shop: an id that does
                  // not parse is stored as nothing, and a basket that silently
                  // omits this food is the first anyone would know about it.
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(
                        Icons.info_outline,
                        size: 16,
                        color: context.colors.textMuted,
                      ),
                      const SizedBox(width: HearthSpacing.sm),
                      Expanded(
                        child: Text(
                          'No item number in that. Paste the whole product link, '
                          'or just the number from the end of it.',
                          style: context.text.metadata.copyWith(
                            color: context.colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: HearthSpacing.xl),
                // Shared with shopping and nutrition (spec R10): one field for
                // how much comes in a package, not a copy each screen edits
                // independently.
                Text('Package & nutrition', style: context.text.sectionHeader),
                const SizedBox(height: HearthSpacing.xs),
                Text(
                  'How much a package holds and how that '
                  'relates to a nutrition serving above. Package and serving '
                  'labels keep their own printed units either way.',
                  style: context.text.metadata.copyWith(
                    color: context.colors.textMuted,
                  ),
                ),
                const SizedBox(height: HearthSpacing.sm),
                LabelledField(
                  label: 'Package amount',
                  value: _draft.packSize,
                  hint: '10 oz',
                  onChanged: (String v) =>
                      setState(() => _draft = _draft.copyWith(packSize: v)),
                ),
                const SizedBox(height: HearthSpacing.md),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    LabelledField(
                      label: 'Servings per package',
                      value: _draft.servingsPerPackage,
                      hint: '2',
                      keyboardType: TextInputType.text,
                      onChanged: (String v) => setState(
                        () => _draft = _draft.withPackageField(
                          servingsPerPackage: v,
                        ),
                      ),
                    ),
                    const SizedBox(height: HearthSpacing.md),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Nutrition serving',
                          style: context.text.metadata.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: HearthSpacing.xs),
                        DropdownButtonFormField<String>(
                          key: ValueKey(
                            'package-serving-${_draft.packageServingId}',
                          ),
                          initialValue:
                              _draft.servings.any(
                                (ServingDraft s) =>
                                    s.id == _draft.packageServingId &&
                                    s.unit.kind == UnitKind.volume,
                              )
                              ? _draft.packageServingId
                              : null,
                          isExpanded: true,
                          style: context.text.body.copyWith(
                            color: colors.textPrimary,
                          ),
                          dropdownColor: colors.surfaceElevated,
                          hint: const Text('Choose a serving'),
                          items: <DropdownMenuItem<String>>[
                            for (final ServingDraft serving in _draft.servings)
                              if (serving.id != null &&
                                  Units.byId(serving.unitId)?.kind ==
                                      UnitKind.volume)
                                DropdownMenuItem<String>(
                                  value: serving.id,
                                  child: Text(
                                    serving.label.isEmpty
                                        ? 'serving'
                                        : serving.label,
                                  ),
                                ),
                          ],
                          onChanged: (String? value) => setState(
                            () => _draft = _draft.withPackageField(
                              packageServingId: value,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: HearthSpacing.sm),
                CheckboxListTile.adaptive(
                  value: _draft.packageServingsApproximate,
                  onChanged: (bool? on) => setState(
                    () => _draft = _draft.withPackageField(
                      packageServingsApproximate: on ?? false,
                    ),
                  ),
                  title: Text(
                    'About (an approximate printed count)',
                    style: context.text.body,
                  ),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                ),
                if (_draft.packageNutritionPreview
                    case final String preview) ...<Widget>[
                  const SizedBox(height: HearthSpacing.xs),
                  Text(
                    _draft.packageServingsApproximate
                        ? '$preview  ·  approximate conversion from package '
                              'label'
                        : preview,
                    style: context.text.body.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
                if (_draft.packageNutritionUnitPreview
                    case final String equivalence)
                  Text(
                    equivalence,
                    style: context.text.body.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                // Not held back until Save: a field nobody can act on is
                // worth saying so about while it is still on screen.
                if (_draft.packageNutritionError case final String message)
                  Padding(
                    padding: const EdgeInsets.only(top: HearthSpacing.xs),
                    child: Text(
                      message,
                      style: context.text.metadata.copyWith(
                        color: colors.error,
                      ),
                    ),
                  ),
                // The review step, said plainly and done here rather than as a
                // side effect of Save (spec R10). Until it is pressed, what is
                // typed is not what the food uses.
                if (_draft.packageNutritionNeedsConfirmation ||
                    (_draft.hasStalePackageNutrition &&
                        _draft.packageNutritionError == null)) ...<Widget>[
                  const SizedBox(height: HearthSpacing.xs),
                  Text(
                    key: _packageKey,
                    _showErrors
                        ? 'Not used yet - confirm these package servings, or '
                              'remove the link, before saving.'
                        : 'Not used yet - confirm these package servings to '
                              'use them.',
                    style: context.text.metadata.copyWith(color: colors.error),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonal(
                      onPressed: () {
                        final FoodDraft confirmed = _draft
                            .confirmPackageNutrition();
                        if (identical(confirmed, _draft)) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'These package details cannot form a conversion. Correct the amounts or remove the link.',
                              ),
                            ),
                          );
                          return;
                        }
                        setState(() {
                          _draft = confirmed;
                          _showErrors = false;
                        });
                      },
                      child: Text(
                        _draft.originalPackageNutrition == null
                            ? 'Use package servings'
                            : 'Confirm package servings',
                      ),
                    ),
                  ),
                ] else if (_draft.originalPackageNutrition?.isValid == true &&
                    !_draft.hasStalePackageNutrition)
                  Padding(
                    padding: const EdgeInsets.only(top: HearthSpacing.xs),
                    child: Text(
                      _isDirty
                          ? 'Package servings confirmed. Save to apply.'
                          : 'Package servings in use.',
                      style: context.text.metadata.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                  ),
                if (_draft.packageNutritionNeedsConfirmation)
                  Text(
                    'Confirm here, then Save the food to apply changes.',
                    style: context.text.metadata.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                // Both facts are kept as entered; this only says they differ.
                if (_draft.packageDensityConflictNote case final String note)
                  Padding(
                    padding: const EdgeInsets.only(top: HearthSpacing.xs),
                    child: Text(
                      note,
                      style: context.text.metadata.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                if (_draft.hasStalePackageNutrition) ...<Widget>[
                  const SizedBox(height: HearthSpacing.xs),
                  Text(
                    'Check package servings -- the package or serving has '
                    'changed since this was confirmed.',
                    style: context.text.metadata.copyWith(color: colors.error),
                  ),
                ],
                for (final String note in _draft.packageReviewNotes)
                  Padding(
                    padding: const EdgeInsets.only(top: HearthSpacing.xs),
                    child: Text(
                      note,
                      style: context.text.metadata.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                  ),
                if (_draft.packageReviewNotes.any(
                  (String n) => n.contains('needs manual confirmation'),
                ))
                  CheckboxListTile.adaptive(
                    value: _draft.packageBasisAcknowledged,
                    onChanged: (bool? on) => setState(
                      () => _draft = _draft.copyWith(
                        packageBasisAcknowledged: on ?? false,
                      ),
                    ),
                    title: Text(
                      'The package and this serving describe the same '
                      'preparation',
                      style: context.text.body,
                    ),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                  ),
                if (_draft.originalPackageNutrition != null ||
                    _draft.hasEnteredPackageFields)
                  Padding(
                    padding: const EdgeInsets.only(top: HearthSpacing.xs),
                    child: TextButton(
                      onPressed: () => setState(
                        () => _draft = _draft.clearPackageNutrition(),
                      ),
                      child: const Text('Remove package/nutrition link'),
                    ),
                  ),
                const SizedBox(height: HearthSpacing.xxl),
                const SizedBox(height: HearthSpacing.lg),
                Text(
                  'Weight display',
                  style: context.text.metadata.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: HearthSpacing.xs),
                DropdownButtonFormField<MassDisplayMode>(
                  initialValue: _draft.massDisplayMode,
                  isExpanded: true,
                  style: context.text.body.copyWith(color: colors.textPrimary),
                  dropdownColor: colors.surfaceElevated,
                  items: const <DropdownMenuItem<MassDisplayMode>>[
                    DropdownMenuItem<MassDisplayMode>(
                      value: MassDisplayMode.automatic,
                      child: Text('Automatic'),
                    ),
                    DropdownMenuItem<MassDisplayMode>(
                      value: MassDisplayMode.ounces,
                      child: Text('Ounces'),
                    ),
                    DropdownMenuItem<MassDisplayMode>(
                      value: MassDisplayMode.weight,
                      child: Text('Weight (oz/lb)'),
                    ),
                  ],
                  onChanged: (MassDisplayMode? value) {
                    if (value == null) return;
                    setState(
                      () => _draft = _draft.copyWith(massDisplayMode: value),
                    );
                  },
                ),
                const SizedBox(height: HearthSpacing.xs),
                Text(
                  'Used for recipe and shopping totals. Package labels keep '
                  'their own units.',
                  style: context.text.metadata.copyWith(
                    color: colors.textMuted,
                  ),
                ),
                const SizedBox(height: HearthSpacing.lg),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    // Otherwise the debounce outlives the screen: harmless on a phone, and a
    // pending-timer failure in every widget test that opens this editor.
    _draftTimer?.cancel();
    _scroll.dispose();
    _nameFocus.dispose();
    _restaurantFocus.dispose();
    for (final FocusNode node in _servingFocus.values) {
      node.dispose();
    }
    super.dispose();
  }

  /// Writes what is in the editor down, shortly.
  ///
  /// Only when there is something to lose: a clean editor has nothing worth
  /// recovering, and writing one would mean offering to restore a food
  /// somebody opened and read.
  void _rememberDraft() {
    _draftTimer?.cancel();
    if (!_isDirty) return;
    _draftTimer = Timer(const Duration(seconds: 2), () async {
      if (!_sameAccount || !_isDirty) return;
      await ref
          .read(editorDraftStoreProvider)
          .save(
            EditorDraft(
              kind: 'food',
              targetId: widget.foodId,
              sourceUpdatedAt: _sourceUpdatedAt,
              payload: _draft.toJson(),
            ),
            at: DateTime.now().toUtc(),
          );
    });
  }

  /// Offers a draft back, once, if one outlived the last session.
  Future<void> _offerDraft() async {
    if (_draftAsked) return;
    _draftAsked = true;

    final drafts = ref.read(editorDraftStoreProvider);
    final EditorDraft? draft = await drafts.find(
      kind: 'food',
      targetId: widget.foodId,
    );
    if (!mounted || !_canReturnFood || draft == null) return;

    final bool stale =
        _sourceUpdatedAt != null &&
        draft.sourceUpdatedAt != null &&
        _sourceUpdatedAt!.isAfter(draft.sourceUpdatedAt!);

    final bool restore = await UnsavedWorkGuard.offerDraft(
      context,
      what: 'food',
      stale: stale,
    );
    if (!_canReturnFood) return;
    if (restore) {
      setState(() {
        _draft = FoodDraft.fromJson(draft.payload);
        // Not clean: work recovered is still work unsaved, and treating it as
        // the baseline would lose it again on the way out without asking.
        _restored = true;
      });
    } else {
      await drafts.clear(kind: 'food', targetId: widget.foodId);
    }
  }

  /// Leaves the editor, asking first if there is anything to lose.
  ///
  /// Routed through the same question the system back gesture asks: two ways
  /// out that disagree is one way out that silently protects nothing.
  Future<void> _cancel() async {
    if (!_isDirty) {
      Navigator.of(context).pop();
      return;
    }
    final NavigatorState navigator = Navigator.of(context);
    if (await UnsavedWorkGuard.confirm(context, 'food')) navigator.pop();
  }
}

class _ServingRow extends StatefulWidget {
  const _ServingRow({
    super.key,
    required this.serving,
    required this.units,
    required this.canRemove,
    required this.onChanged,
    required this.onRemove,
    this.amountKey,
    this.amountFocus,
    this.amountError,
  });

  final ServingDraft serving;
  final Map<String, List<Unit>> units;
  final bool canRemove;
  final ValueChanged<ServingDraft> onChanged;
  final VoidCallback onRemove;

  /// Where this row's amount is, and what is wrong with it (review F01/F02).
  ///
  /// Owned by the editor rather than by the row, because the thing that needs
  /// to reach into a row is the save that just refused — and a row cannot
  /// scroll itself into view from inside a parent that has not finished
  /// laying out.
  final GlobalKey? amountKey;
  final FocusNode? amountFocus;
  final String? amountError;

  @override
  State<_ServingRow> createState() => _ServingRowState();
}

class _ServingRowState extends State<_ServingRow> {
  /// Whether the three minor nutrients are showing (spec §5.6).
  ///
  /// Open whenever any of them has a value, so a food that knows its sodium
  /// never hides the fact behind a tap — and closed otherwise, costing no
  /// height at all, because the toggle lives in a row that already exists.
  late bool _minorOpen = _hasMinor;

  bool get _hasMinor =>
      widget.serving.fiber.trim().isNotEmpty ||
      widget.serving.sodium.trim().isNotEmpty ||
      widget.serving.cholesterol.trim().isNotEmpty;

  @override
  void didUpdateWidget(_ServingRow old) {
    super.didUpdateWidget(old);
    // A label read into this serving fills them in from underneath.
    if (_hasMinor && !_minorOpen) _minorOpen = true;
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final ServingDraft serving = widget.serving;
    final Map<String, List<Unit>> units = widget.units;
    final bool canRemove = widget.canRemove;
    final ValueChanged<ServingDraft> onChanged = widget.onChanged;
    final VoidCallback onRemove = widget.onRemove;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(HearthRadius.md),
        border: Border.all(color: colors.outline),
      ),
      child: Padding(
        padding: const EdgeInsets.all(HearthSpacing.md),
        child: Column(
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Expanded(
                  flex: 2,
                  child: LabelledField(
                    label: 'Amount',
                    value: serving.amount,
                    fieldKey: widget.amountKey,
                    focusNode: widget.amountFocus,
                    errorText: widget.amountError,
                    // A plain number pad on iOS offers digits and nothing
                    // else — no "." and no "/" — so a serving of 2/3 cup or
                    // 1.5 tsp simply could not be typed. There is no numeric
                    // keyboard carrying both, so this takes the full one and
                    // filters it down to what an amount can contain.
                    keyboardType: TextInputType.text,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.allow(amountCharacters),
                    ],
                    onChanged: (String v) =>
                        onChanged(serving.copyWith(amount: v)),
                  ),
                ),
                const SizedBox(width: HearthSpacing.md),
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Unit',
                        style: context.text.metadata.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: HearthSpacing.xs),
                      DropdownButtonFormField<String>(
                        // Re-seeded when the row's unit changes underneath
                        // it: initialValue is read once per field state, so
                        // without this a row filled in from a photo could go
                        // on displaying the unit it used to have.
                        key: ValueKey<String>(
                          'unit-${serving.id ?? ''}-${serving.unitId}',
                        ),
                        initialValue: serving.unitId,
                        isExpanded: true,
                        style: context.text.body.copyWith(
                          color: colors.textPrimary,
                        ),
                        dropdownColor: colors.surfaceElevated,
                        items: <DropdownMenuItem<String>>[
                          for (final MapEntry<String, List<Unit>> group
                              in units.entries) ...<DropdownMenuItem<String>>[
                            // A heading, not a choice — disabled so it cannot
                            // be picked, and skipped by the keyboard for the
                            // same reason.
                            DropdownMenuItem<String>(
                              enabled: false,
                              child: Text(
                                group.key,
                                style: context.text.metadata.copyWith(
                                  color: colors.textMuted,
                                ),
                              ),
                            ),
                            for (final Unit unit in group.value)
                              DropdownMenuItem<String>(
                                value: unit.id,
                                child: Text(
                                  unit.label.isEmpty ? 'item' : unit.label,
                                ),
                              ),
                          ],
                        ],
                        onChanged: (String? value) {
                          if (value == null) return;
                          onChanged(serving.copyWith(unitId: value));
                        },
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() => _minorOpen = !_minorOpen),
                  tooltip: _minorOpen
                      ? 'Hide fiber, sodium and cholesterol'
                      : 'Add fiber, sodium and cholesterol',
                  icon: Icon(
                    _minorOpen ? Icons.expand_less : Icons.expand_more,
                    color: _hasMinor ? colors.accent : colors.textMuted,
                  ),
                ),
                if (canRemove)
                  IconButton(
                    onPressed: onRemove,
                    tooltip: 'Remove this serving size',
                    icon: Icon(Icons.close, color: colors.textMuted),
                  ),
              ],
            ),
            const SizedBox(height: HearthSpacing.md),
            Row(
              children: <Widget>[
                Expanded(
                  child: LabelledField(
                    label: 'kcal',
                    value: serving.kcal,
                    keyboardType: decimalKeyboard,
                    onChanged: (String v) =>
                        onChanged(serving.copyWith(kcal: v)),
                  ),
                ),
                const SizedBox(width: HearthSpacing.sm),
                Expanded(
                  child: LabelledField(
                    label: 'Protein',
                    value: serving.protein,
                    keyboardType: decimalKeyboard,
                    onChanged: (String v) =>
                        onChanged(serving.copyWith(protein: v)),
                  ),
                ),
                const SizedBox(width: HearthSpacing.sm),
                Expanded(
                  child: LabelledField(
                    label: 'Carbs',
                    value: serving.carbs,
                    keyboardType: decimalKeyboard,
                    onChanged: (String v) =>
                        onChanged(serving.copyWith(carbs: v)),
                  ),
                ),
                const SizedBox(width: HearthSpacing.sm),
                Expanded(
                  child: LabelledField(
                    label: 'Fat',
                    value: serving.fat,
                    keyboardType: decimalKeyboard,
                    onChanged: (String v) =>
                        onChanged(serving.copyWith(fat: v)),
                  ),
                ),
              ],
            ),
            if (_minorOpen) ...<Widget>[
              const SizedBox(height: HearthSpacing.md),
              // Their own rows rather than beside the four: seven fields
              // across overflows at 3x text, which is how the export sheet
              // broke.
              Row(
                children: <Widget>[
                  Expanded(
                    child: LabelledField(
                      label: 'Fiber (g)',
                      value: serving.fiber,
                      keyboardType: decimalKeyboard,
                      onChanged: (String v) =>
                          onChanged(serving.copyWith(fiber: v)),
                    ),
                  ),
                  const SizedBox(width: HearthSpacing.sm),
                  Expanded(
                    child: LabelledField(
                      label: 'Sodium (mg)',
                      value: serving.sodium,
                      keyboardType: decimalKeyboard,
                      onChanged: (String v) =>
                          onChanged(serving.copyWith(sodium: v)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: HearthSpacing.sm),
              LabelledField(
                label: 'Cholesterol (mg)',
                value: serving.cholesterol,
                keyboardType: decimalKeyboard,
                onChanged: (String v) =>
                    onChanged(serving.copyWith(cholesterol: v)),
              ),
              const SizedBox(height: HearthSpacing.xs),
              Text(
                'Leave blank if you do not know. A 0 says it has none.',
                style: context.text.metadata.copyWith(color: colors.textMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The three ways out of the duplicate warning (review N05).
@immutable
class _DuplicateChoice {
  const _DuplicateChoice.goBack() : existingId = null, isGoBack = true;
  const _DuplicateChoice.saveAnyway() : existingId = null, isGoBack = false;
  const _DuplicateChoice.existing(String id)
    : existingId = id,
      isGoBack = false;

  /// The food to use instead, when that is the answer.
  final String? existingId;

  final bool isGoBack;
}

/// One food you already have, and the offer to use it.
///
/// It shows the serving and the calories as well as the name and the brand,
/// because the decision is whether this really is the same thing and a name
/// cannot answer that — N05's own safety note says two foods with similar
/// names may have different servings or macros.
class _DuplicateRow extends StatelessWidget {
  const _DuplicateRow({required this.food, required this.onUse});

  final Food food;

  /// Null while editing, where using a different food would throw the edit
  /// away and answer with the wrong id.
  final VoidCallback? onUse;

  String get _title => food.brand == null || food.brand!.isEmpty
      ? food.name
      : '${food.name}  ·  ${food.brand}';

  /// Its first serving and what that comes to, or the honest absence.
  String get _detail {
    if (food.defaultServing case final ServingOption serving) {
      return '${ServingFormat.describe(serving)}  ·  '
          '${serving.macros.kcal.round()} kcal';
    }
    return 'no serving recorded';
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    // The button under the food rather than beside it. Side by side, a name,
    // a brand, a serving, a calorie figure and "Use this one" overflowed a
    // 320-point phone by 27 points at three times the text — and it belongs
    // to the food above it either way, which reads better than a column of
    // buttons down the right (spec §6.3).
    return Padding(
      padding: const EdgeInsets.only(bottom: HearthSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            _title,
            style: context.text.body.copyWith(color: colors.textSecondary),
          ),
          Text(
            _detail,
            style: context.text.metadata.copyWith(color: colors.textMuted),
          ),
          if (onUse case final VoidCallback onUse)
            TextButton(onPressed: onUse, child: const Text('Use this one')),
        ],
      ),
    );
  }
}
