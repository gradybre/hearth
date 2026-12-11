import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../app/a11y/accessibility.dart';
import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/context_strip.dart';
import '../../app/widgets/error_summary.dart';
import '../../app/widgets/form_section.dart';
import '../../app/widgets/labelled_field.dart';
import '../../app/widgets/unsaved_work_guard.dart';
import '../../data/adapters/label_reader.dart';
import '../../data/local/editor_draft_store.dart';
import '../../domain/format/serving_format.dart';
import '../../domain/models/food.dart';
import '../../domain/planning/meal_plan.dart';
import '../../domain/planning/week.dart';
import '../../domain/shopping/walmart_link_reading.dart';
import '../../domain/shopping/walmart_product.dart';
import '../plan/log_sheet.dart';
import '../plan/logging_intent.dart';
import 'food_draft.dart';
import 'ingredient_food_capture.dart';
import 'package_review_screen.dart';
import 'read_label_sheet.dart';
import 'read_walmart_link_sheet.dart';
import 'serving_and_package_screen.dart';
import 'serving_row.dart';
import 'walmart_link_controller.dart';
import 'walmart_link_field.dart';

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

  /// Whether the preferences fold is open. Starts open when there is
  /// something in it, so a setting already made never hides behind a tap.
  bool? _preferencesOpen;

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
        // To the screen that holds them, not to a key on this one: the
        // package fields moved to "Serving & package" with S06, and a
        // `goTo` pointing at a widget that is never built is a link that
        // silently does nothing.
        goTo: _editServingAndPackage,
      ),
  ];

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
    bool savingWithoutConversion = false;
    // An unconfirmed package relationship is the one problem that is not a
    // field to go back and correct: the figures are all entered, and what is
    // missing is somebody's word that they describe each other. Refusing the
    // save and pointing at an explanation below the fold is F01 exactly, so
    // Save asks the question instead (S34). Both of its answers save.
    if (_draft.isValid &&
        _restaurantError == null &&
        (_draft.packageNutritionNeedsConfirmation ||
            _draft.hasStalePackageNutrition ||
            // And the case where the two amounts cannot be related at all
            // (S09): a "drained" panel against a net weight that includes
            // the packing liquid. The save went through before, quietly
            // dropping the relationship, because `toFood` declines to write
            // one it cannot validate. Quietly is the problem — somebody
            // typed those fields, and nothing said where they went.
            (_draft.hasEnteredPackageFields &&
                _draft.packageNutritionError != null))) {
      final PackageReviewChoice? choice = await Navigator.of(context)
          .push<PackageReviewChoice>(
            MaterialPageRoute<PackageReviewChoice>(
              builder: (BuildContext _) => PackageReviewScreen(draft: _draft),
            ),
          );
      if (!mounted || choice == null) return;
      switch (choice) {
        case PackageReviewChoice.edit:
          await _editServingAndPackage();
          return;
        case PackageReviewChoice.confirm:
          final FoodDraft confirmed = _draft.confirmPackageNutrition();
          // Unchanged means the figures cannot form a conversion after all,
          // which is a thing to correct rather than a thing to save.
          if (identical(confirmed, _draft)) {
            setState(() => _showErrors = true);
            await _editServingAndPackage();
            return;
          }
          setState(() => _draft = confirmed);
        case PackageReviewChoice.saveWithout:
          // Nothing is cleared. An unconfirmed relationship is one `toFood`
          // already declines to write, so the saved food carries its pack
          // size and no conversion either way — and keeping the fields means
          // the half-finished entry survives to be finished later, which is
          // what S32 promises. Clearing them would make declining cost the
          // typing, and the only honest reason to decline is "not now".
          savingWithoutConversion = true;
      }
    }
    if (!_draft.isValid ||
        _restaurantError != null ||
        (!savingWithoutConversion &&
            _draft.packageNutritionNeedsConfirmation)) {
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
      if (savingWithoutConversion) {
        // Against the food's own id, not the "new food" slot: opening it
        // again offers the package work back, and starting an unrelated food
        // does not inherit it (S32).
        if (!mounted || !_canReturnFood) return;
        await drafts.save(
          EditorDraft(
            kind: 'food',
            targetId: food.id,
            sourceUpdatedAt: food.updatedAt,
            // Pointed at the food that now exists: restoring this must
            // finish that food rather than write a second one.
            payload: <String, Object?>{
              ..._draft.toJson(),
              'existing_id': food.id,
            },
          ),
          at: DateTime.now().toUtc(),
        );
      }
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

  /// The nutrition panel, and the one serving every number on it describes
  /// (S06).
  ///
  /// One serving here, not the whole list. The label in your hand states one
  /// amount and the figures underneath it; a column of rows invites somebody
  /// to type the second one's calories into the first. The rest live on
  /// "Serving & package", a tap away, where choosing between them is the
  /// actual task.
  List<Widget> _nutritionOnTheLabel(BuildContext context) {
    final int lead = _leadServingIndex;
    // A food can arrive here with no serving rows at all: reading only the
    // front of a package gives a size and a brand and no nutrition panel,
    // and §5.5 keeps that rather than inventing a 100 g row to hang it on.
    // The panel then has nothing to be the nutrition *of*, and says so
    // instead of indexing a list that is empty.
    final ServingDraft? serving = lead < _draft.servings.length
        ? _draft.servings[lead]
        : null;
    return <Widget>[
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: HearthSpacing.sm,
        children: <Widget>[
          Text('Nutrition on the label', style: context.text.sectionHeader),
          // §5.5's fallback chain ends at manual entry, and this is manual
          // entry with the typing removed. It stays beside the panel it
          // fills in.
          if (canReadLabels(ref))
            TextButton.icon(
              onPressed: _readLabel,
              icon: const Icon(Icons.document_scanner_outlined, size: 18),
              label: const Text('Read label'),
            ),
        ],
      ),
      const SizedBox(height: HearthSpacing.sm),
      // What the figures below are *of*. Without it the panel is four
      // numbers with no denominator, which is how a per-100 g food gets
      // entered as a per-serving one.
      if (serving == null)
        _NoServingYet(onAdd: _editServingAndPackage)
      else
        _ServingBanner(
          serving: serving,
          onEdit: _editServingAndPackage,
          others: _draft.servings.length - 1,
        ),
      if (_showErrors && _draft.servingsError != null)
        Padding(
          key: _servingsKey,
          padding: const EdgeInsets.only(top: HearthSpacing.sm),
          child: Text(
            _draft.servingsError!,
            style: context.text.metadata.copyWith(color: context.colors.error),
          ),
        ),
      // Shown whether or not Save has been pressed. The hosted database
      // refuses a negative outright and nothing local does, so a save that
      // looked fine would sit in the queue and fail on the way up.
      if (_draft.macrosError case final String message)
        Padding(
          padding: const EdgeInsets.only(top: HearthSpacing.sm),
          child: Text(
            message,
            style: context.text.metadata.copyWith(color: context.colors.error),
          ),
        ),
      if (serving != null) ...<Widget>[
        const SizedBox(height: HearthSpacing.sm),
        ServingRow(
          key: ValueKey<String>(serving.id ?? 'row-$lead'),
          serving: serving,
          units: servingUnitsByGroup,
          amountKey: _keyForServing(serving.id ?? 'row-$lead'),
          amountFocus: _focusForServing(serving.id ?? 'row-$lead'),
          amountError: _showErrors && serving.isTouched
              ? serving.amountProblem
              : null,
          // Never from here. Removing the serving the panel describes would
          // leave the panel describing nothing; the screen that holds the
          // whole list is where a row is added or taken away.
          canRemove: false,
          onChanged: (ServingDraft updated) => setState(() {
            final List<ServingDraft> next = <ServingDraft>[..._draft.servings];
            next[lead] = updated;
            _draft = _draft.copyWith(servings: next);
          }),
          onRemove: () {},
        ),
      ],
    ];
  }

  /// The serving the panel above describes.
  ///
  /// The preferred one when there is one and it still exists, and the
  /// baseline otherwise — the same fallback [Food.preferredServing] makes,
  /// for the same reason: a dangling id must degrade to the old behaviour
  /// rather than to an empty screen.
  int get _leadServingIndex {
    final String? id = _draft.preferredServingId;
    if (id != null) {
      final int at = _draft.servings.indexWhere((ServingDraft s) => s.id == id);
      if (at >= 0) return at;
    }
    // Otherwise the first row that actually states something (F09).
    //
    // A lookup that answers with a name and no macros leaves a blank 100 g
    // row, and a label read adds the rows it found *after* it. Leading with
    // the blank one puts an empty panel in front of somebody whose numbers
    // are sitting one screen behind it — the F09 complaint about the 100 g
    // starter, arriving by a different route.
    //
    // Display only. The baseline every recorded portion is divided by is
    // still the first row, and nothing here reorders it.
    final int stated = _draft.servings.indexWhere(
      (ServingDraft s) => s.statesNutrition,
    );
    return stated >= 0 ? stated : 0;
  }

  /// A summary of the package relationship, and the way through to it (S07).
  Widget _packageAndPortions(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      key: const Key('package-and-portions'),
      onTap: _editServingAndPackage,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: HearthSpacing.sm),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Package & other portions',
                    style: context.text.sectionHeader,
                  ),
                  const SizedBox(height: HearthSpacing.xxs),
                  Text(
                    _packageSummary,
                    style: context.text.metadata.copyWith(
                      color: context.colors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: context.colors.textMuted),
          ],
        ),
      ),
    ),
  );

  String get _packageSummary {
    final List<String> parts = <String>[
      if (_draft.packSize.trim().isNotEmpty) _draft.packSize.trim(),
      if (_draft.servings.length > 1) '${_draft.servings.length} serving sizes',
    ];
    if (parts.isEmpty) return 'Not set up. Optional — a serving is enough.';
    final String what = parts.join('  ·  ');
    // Never colour alone (§6.3): the state is in the words.
    if (_draft.packageNutritionNeedsConfirmation ||
        _draft.hasStalePackageNutrition) {
      return '$what  ·  needs review';
    }
    if (_draft.originalPackageNutrition?.isValid == true) {
      return '$what  ·  conversion reviewed';
    }
    return what;
  }

  Future<void> _editServingAndPackage() async {
    final FoodDraft? edited = await Navigator.of(context).push<FoodDraft>(
      MaterialPageRoute<FoodDraft>(
        builder: (BuildContext _) =>
            ServingAndPackageScreen(draft: _draft, showErrors: _showErrors),
      ),
    );
    if (!mounted || edited == null) return;
    setState(() => _draft = edited);
  }

  /// Everything that is about this food rather than about its label.
  ///
  /// Folded by default and opened when any of it is already answered, the
  /// same rule the minor nutrients follow: a setting that has been set never
  /// hides behind a tap.
  List<Widget> _preferences(BuildContext context) => <Widget>[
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
        style: context.text.metadata.copyWith(color: context.colors.textMuted),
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
        onChanged: (bool on) =>
            setState(() => _draft = _draft.copyWith(isModifier: on)),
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
            color: context.colors.textMuted,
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
        onChanged: (bool on) =>
            setState(() => _draft = _draft.copyWith(isZeroCalorie: on)),
        title: Text('This really is 0 calories', style: context.text.body),
        subtitle: Text(
          'Black coffee, sparkling water, a zero-calorie sweetener. '
          'Without this, a food with nothing on it is treated as one '
          'whose numbers are missing.',
          style: context.text.metadata.copyWith(
            color: context.colors.textMuted,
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
        style: context.text.metadata.copyWith(color: context.colors.textMuted),
      ),
      contentPadding: EdgeInsets.zero,
    ),
    const SizedBox(height: HearthSpacing.lg),
    const SizedBox(height: HearthSpacing.lg),
    // Optional, and skippable for most foods. Filling it in is what
    // turns "Take it shopping" from a search into a basket (§5.7).
    Text('Buying it at Walmart', style: context.text.label),
    const SizedBox(height: HearthSpacing.xs),
    Text(
      'Paste a product link or read one from a screenshot. Hearth remembers which product this '
      'is, so "Take it shopping" can fill a basket rather than open '
      'a search.',
      style: context.text.metadata.copyWith(color: context.colors.textMuted),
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
        _draft = _draft.withWalmartLink(_lastWalmartReading, replace: true);
      }),
      onKeep: () => setState(() {
        _lastWalmartReading = const WalmartLinkReading.notFound();
      }),
    ),
    if (_draft.walmartItemId.trim().isNotEmpty &&
        !WalmartProduct.looksValid(_draft.walmartItemId)) ...<Widget>[
      const SizedBox(height: HearthSpacing.xs),
      // Said here rather than discovered at the shop: an id that does
      // not parse is stored as nothing, and a basket that silently
      // omits this food is the first anyone would know about it.
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(Icons.info_outline, size: 16, color: context.colors.textMuted),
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
  ];

  bool get _hasPreferences =>
      _isRestaurant ||
      _draft.isDefault ||
      _draft.isZeroCalorie ||
      _draft.isModifier ||
      _draft.walmartItemId.trim().isNotEmpty;

  String? get _preferencesSummary {
    final List<String> set = <String>[
      if (_isRestaurant) 'restaurant',
      if (_draft.isDefault) 'used by default',
      if (_draft.isZeroCalorie) '0 calories',
      if (_draft.walmartItemId.trim().isNotEmpty) 'Walmart link',
    ];
    return set.isEmpty ? null : set.join(', ');
  }

  /// The day the intent carries, in the words the log sheet uses.
  static String _dayName(DateTime date) {
    final DateTime today = dayKey(DateTime.now());
    final DateTime day = dayKey(date);
    if (day == today) return 'Today';
    if (day == addDays(today, 1)) return 'Tomorrow';
    if (day == addDays(today, -1)) return 'Yesterday';
    return DateFormat('EEEE, MMM d').format(day);
  }

  /// The brand, or the restaurant, which is the same string under a
  /// different word: a food from Chipotle is branded Chipotle, and that one
  /// string is what groups a menu together. Only the label changes, so
  /// nothing has to be re-typed when the switch is flipped.
  Widget _brandField() => LabelledField(
    label: _isRestaurant ? 'Restaurant' : 'Brand',
    fieldKey: _restaurantKey,
    focusNode: _restaurantFocus,
    value: _draft.brand,
    hint: _isRestaurant ? 'Chipotle' : null,
    errorText: _showErrors ? _restaurantError : null,
    textCapitalization: TextCapitalization.words,
    onChanged: (String v) => setState(() => _draft = _draft.copyWith(brand: v)),
  );

  /// Where it sits on their menu, or which shop it comes from. Never both:
  /// you do not buy a burrito bowl's chicken at Costco.
  ///
  /// A menu section is optional — an unsectioned item is listed last on the
  /// builder, not hidden — and it exists so a restaurant's menu can be laid
  /// out the way they lay it out rather than A to Z (spec §5.2).
  Widget _menuOrStoreField() => _isRestaurant
      ? LabelledField(
          label: 'Menu section',
          value: _draft.menuGroup,
          hint: 'Proteins',
          textCapitalization: TextCapitalization.words,
          onChanged: (String v) =>
              setState(() => _draft = _draft.copyWith(menuGroup: v)),
        )
      : LabelledField(
          label: 'Store',
          value: _draft.storeTag,
          hint: 'Costco',
          textCapitalization: TextCapitalization.words,
          onChanged: (String v) =>
              setState(() => _draft = _draft.copyWith(storeTag: v)),
        );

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
      what: 'this food',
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
                // The meal this food is being made for, when it was started
                // from one (S06, S08). Named rather than assumed: a food
                // added to last Tuesday's dinner and one added to this
                // morning's breakfast look identical on this screen
                // otherwise, and only one of them is what somebody meant.
                if (widget.intent case final LoggingIntent intent) ...<Widget>[
                  ContextStrip(
                    facts: <ContextFact>[
                      ContextFact(
                        icon: Icons.calendar_today,
                        label: 'Date',
                        value: _dayName(intent.date),
                      ),
                      ContextFact(
                        icon: Icons.restaurant,
                        label: 'Meal',
                        value: intent.slot.label,
                      ),
                    ],
                  ),
                  const SizedBox(height: HearthSpacing.lg),
                ],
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
                // Side by side at ordinary text, stacked past the reflow
                // threshold (§6.3): half a 320-point phone at three times the
                // setting left "Everyday Pantry" showing "Every" and the shop
                // beside it showing "Co…".
                _TwoUp(first: _brandField(), second: _menuOrStoreField()),
                // S06's order: the task, then the setup. F14 found the
                // opposite — restaurant, default and zero-calorie switches
                // standing between somebody and the nutrition panel they
                // opened this screen to copy.
                const SizedBox(height: HearthSpacing.xl),
                ..._nutritionOnTheLabel(context),
                const SizedBox(height: HearthSpacing.xl),
                _packageAndPortions(context),
                const SizedBox(height: HearthSpacing.xl),
                FormSection(
                  title: 'Shopping & matching preferences',
                  expanded: _preferencesOpen ?? _hasPreferences,
                  onExpandedChanged: (bool open) =>
                      setState(() => _preferencesOpen = open),
                  summary: _preferencesSummary,
                  children: _preferences(context),
                ),
                // What Save does next, when there is a meal waiting. S06 says
                // it on the button; the button here is in the app bar and has
                // to stay short, so it is said where there is room for it.
                if (widget.intent case final LoggingIntent intent) ...<Widget>[
                  const SizedBox(height: HearthSpacing.md),
                  Text(
                    'Saving opens the portion step for '
                    '${intent.slot.label.toLowerCase()}, '
                    '${_dayName(intent.date).toLowerCase()}.',
                    style: context.text.metadata.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                ],
                const SizedBox(height: HearthSpacing.xl),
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
      what: 'this food',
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
    if (await UnsavedWorkGuard.confirm(context, 'this food')) navigator.pop();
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

/// What the nutrition figures above are *of* (S06).
///
/// A sentence rather than a pair of fields, because at this point in the
/// screen the serving is settled: it was read off a label, or carried in from
/// a lookup, or typed on the screen this links to. Stating it keeps the four
/// numbers from being four numbers with no denominator — which is how a
/// per-100 g panel gets entered as a per-serving one.
class _ServingBanner extends StatelessWidget {
  const _ServingBanner({
    required this.serving,
    required this.onEdit,
    required this.others,
  });

  final ServingDraft serving;
  final VoidCallback onEdit;

  /// How many other serving sizes this food has, named so that somebody who
  /// entered three of them can see where the other two went.
  final int others;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final String amount = serving.amountValue == null
        ? 'a serving'
        : serving.label;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.surfaceSunken,
        border: Border(left: BorderSide(color: colors.accent, width: 3)),
      ),
      padding: const EdgeInsets.all(HearthSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'For 1 serving: $amount',
            style: context.text.body.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: HearthSpacing.xxs),
          Text(
            others > 0
                ? 'Every number below describes this amount. '
                      '$others other serving ${others == 1 ? 'size' : 'sizes'} '
                      'on file.'
                : 'Every number below describes this amount.',
            style: context.text.metadata.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: HearthSpacing.xs),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('edit-serving-and-package'),
              onPressed: onEdit,
              child: const Text('Edit serving & package'),
            ),
          ),
        ],
      ),
    );
  }
}

/// A food with a package and no nutrition panel yet (spec §5.5, S32).
///
/// Reading only the front of a packet gives a size and a brand and no
/// numbers. Hearth keeps that rather than inventing a 100 g row to hang it
/// on, so this screen has a package and nothing for its figures to describe
/// — which is worth saying out loud, because the alternative is four empty
/// boxes that look like a form somebody forgot to fill in.
class _NoServingYet extends StatelessWidget {
  const _NoServingYet({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      color: context.colors.surfaceSunken,
      border: Border(left: BorderSide(color: context.colors.accent, width: 3)),
    ),
    padding: const EdgeInsets.all(HearthSpacing.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'No serving size yet',
          style: context.text.body.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: HearthSpacing.xxs),
        Text(
          'Nutrition is entered against a serving. Add one and the figures '
          'go here.',
          style: context.text.metadata.copyWith(
            color: context.colors.textSecondary,
          ),
        ),
        const SizedBox(height: HearthSpacing.xs),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const Key('edit-serving-and-package'),
            onPressed: onAdd,
            child: const Text('Edit serving & package'),
          ),
        ),
      ],
    ),
  );
}

/// Two fields side by side, or stacked when the text is large (§6.3).
///
/// `Expanded` is what makes a Row share its width, and `Expanded` inside a
/// Column in a scroll view asks for a share of an unbounded height — so this
/// is two layouts rather than one with a changing axis.
class _TwoUp extends StatelessWidget {
  const _TwoUp({required this.first, required this.second});

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    if (A11y.scaleOf(context) >= A11y.reflowThreshold) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          first,
          const SizedBox(height: HearthSpacing.md),
          second,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(child: first),
        const SizedBox(width: HearthSpacing.md),
        Expanded(child: second),
      ],
    );
  }
}
