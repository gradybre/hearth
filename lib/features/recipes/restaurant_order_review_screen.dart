import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/amount_action.dart';
import '../../app/widgets/context_strip.dart';
import '../../app/widgets/identity_line.dart';
import '../../app/widgets/labelled_field.dart';
import '../../app/widgets/screen_title.dart';
import '../../domain/format/quantity_format.dart';
import '../../domain/models/food.dart';
import '../../domain/models/macros.dart';
import '../../domain/models/recipe.dart';
import '../../domain/planning/meal_plan.dart';
import '../../domain/recipes/macro_calculator.dart';
import '../plan/log_sheet.dart';
import '../plan/logging_intent.dart';
import 'recipe_draft.dart';
import 'variation_photo.dart';

/// What was ordered, before any of it is written (S20).
///
/// The restaurant builder used to hand its picks to the recipe editor, which
/// asked for a yield, a prep time, cooking steps and a photograph — none of
/// which a chain's bowl has (review F15, F16). This is the same review with
/// the questions a restaurant order actually answers: what to call it, what
/// the whole order comes to, and what is in it.
///
/// Nothing is written until the button at the foot (CLAUDE.md rule 4), and
/// saving the reusable order is still not the same act as logging a portion
/// of it — the portion is confirmed afterwards, in the sheet that owns
/// portions (S30).
class RestaurantOrderReviewScreen extends ConsumerStatefulWidget {
  const RestaurantOrderReviewScreen({
    required this.draft,
    required this.restaurant,
    this.intent,
    this.variationOf,
    this.variationPhotoUrl,
    this.variationSourceRecipeId,
    super.key,
  });

  final RecipeDraft draft;
  final String restaurant;

  /// The meal this was built for, when it was built for one.
  final LoggingIntent? intent;

  /// The saved order this changes, when it is a variation of one. The usual
  /// itself is never touched: "no rice" is a different meal, not an edit.
  final String? variationOf;
  final String? variationPhotoUrl;
  final String? variationSourceRecipeId;

  @override
  ConsumerState<RestaurantOrderReviewScreen> createState() =>
      _RestaurantOrderReviewScreenState();
}

class _RestaurantOrderReviewScreenState
    extends ConsumerState<RestaurantOrderReviewScreen> {
  late String _name = widget.draft.title.trim().isEmpty
      ? widget.restaurant
      : widget.draft.title;
  bool _showErrors = false;
  bool _saving = false;
  String? _saveError;
  bool _photoFailed = false;

  /// Whether the saved usual this came from has a picture to inherit.
  ///
  /// Looked up rather than assumed: a variation of an order nobody has
  /// photographed must not promise a photograph. Asked once, on the way in,
  /// because the answer cannot change while this screen is open — the order
  /// being copied is not editable from here.
  bool _keepsPhoto = false;

  /// The recipe this screen has already written, if it has.
  ///
  /// A save that lands and then fails on the way to the meal must be
  /// retryable without minting a second copy of the same order (spec §8.3).
  String? _savedId;
  bool _photoRetained = false;

  bool get _isVariation => widget.variationOf != null;

  @override
  void initState() {
    super.initState();
    if (_isVariation) unawaited(_lookUpInheritedPhoto());
  }

  /// Asks whether there is a picture on the order being copied.
  ///
  /// The old path through the recipe editor said "the photo from your saved
  /// usual will be kept" in its artwork section. This screen has no artwork
  /// section — a chain's bowl is not photographed here — and losing the
  /// sentence with it left the retention silent: the variation came back with
  /// a picture nobody had been told about, which is the same surprise in the
  /// other direction.
  Future<void> _lookUpInheritedPhoto() async {
    final bool inherits;
    if (widget.variationSourceRecipeId case final String source) {
      inherits =
          widget.variationPhotoUrl != null ||
          await ref.read(recipePhotoStoreProvider).fileNameFor(source) != null;
    } else {
      inherits = widget.variationPhotoUrl != null;
    }
    if (mounted && inherits) setState(() => _keepsPhoto = true);
  }

  String? get _nameError =>
      _name.trim().isEmpty ? 'Give the order a name' : null;

  Map<String, Food> get _foods => <String, Food>{
    for (final Food food
        in ref.read(foodLibraryProvider).value ?? const <Food>[])
      food.id: food,
  };

  /// The draft as it will be saved.
  ///
  /// A variation is deliberately severed from the order it was copied from
  /// (see [RecipeDraft.asNewRecipe]) — and then, once this screen has saved
  /// it once, re-attached to *its own* record, so a retry after a failed
  /// photo copy writes the same variation rather than a second one.
  RecipeDraft get _draft =>
      (_isVariation ? widget.draft.asNewRecipe() : widget.draft).copyWith(
        title: _name.trim(),
        existingId: _savedId,
      );

  /// Writes the order onto the meal it was built for.
  ///
  /// The nutrition is frozen from the order as reviewed on this screen,
  /// once — the same figures the person just read (CLAUDE.md rule 3).
  /// Returns false when the meal did not land, so the screen stays put with
  /// its button live: staying is the retry, and [_savedId] is what stops
  /// that retry writing a second copy of the order (spec §8.3).
  Future<bool> _landOn(LoggingIntent intent, Recipe order) async {
    final RecipeMacros macros = MacroCalculator.forRecipe(order, foods: _foods);
    try {
      await ref
          .read(planRepositoryProvider)
          .add(
            date: intent.date,
            slot: intent.slot,
            refType: PlanRefType.recipe,
            refId: order.id,
            servings: 1,
            loggedMacros: intent.eaten ? macros.perServing : null,
            loggedCoverage: macros.coverage,
            label: order.title,
          );
      return true;
    } on Object {
      // Object, not Exception: a type error from a malformed payload is an
      // Error, and letting it escape here would leave the screen looking as
      // though it had done nothing at all.
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Saved the order, but could not add it to '
              '${intent.slot.name}. Try again.',
            ),
          ),
        );
      }
      return false;
    }
  }

  Future<void> _save() async {
    if (_nameError != null) {
      setState(() => _showErrors = true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _saveError = null;
      _photoFailed = false;
    });
    try {
      final Recipe order = _draft.toRecipe();
      await ref
          .read(recipeRepositoryProvider)
          .save(order, preserveExistingPhoto: _isVariation && _savedId != null);
      // Remembered before anything else can fail, so a retry is a retry of
      // this order rather than a second one.
      _savedId = order.id;

      if (_isVariation && !_photoRetained) {
        try {
          await retainVariationPhoto(
            ref,
            variationId: order.id,
            sourceId: widget.variationSourceRecipeId,
            photoUrl: widget.variationPhotoUrl,
          );
          _photoRetained = true;
        } on Object {
          if (mounted) setState(() => _photoFailed = true);
          // The order exists. Its retained id makes the next Save a retry of
          // this copy, not another reusable variation.
          return;
        }
      }

      if (!mounted) return;
      // And onto the meal it was built for, if it was built for one. The day
      // and the slot come from the intent that travelled here, never from
      // the clock: a dinner built for last Tuesday must not become
      // tonight's.
      if (widget.intent case final LoggingIntent intent when _isVariation) {
        // A variation is a *second* decision about a saved order, so saving
        // it is not the same act as approving a portion of it: the sheet
        // that owns portions asks (S30). Cancelling it keeps the variation
        // and writes no meal.
        await showLogSheet(
          context,
          date: intent.date,
          slot: intent.slot,
          initialRecipeId: order.id,
          initialIntent: intent,
          savedOrder: true,
        );
      } else if (widget.intent case final LoggingIntent intent) {
        // A freshly composed order is one decision, already reviewed on this
        // screen — one whole order of what was just read back. Sending it
        // through a second sheet would ask the same question twice, and
        // logging speed is the bar this app is judged against.
        if (!await _landOn(intent, order)) return;
      }
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (mounted) {
        setState(
          () => _saveError = 'Could not save this order. Try again. ($error)',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final Map<String, Food> foods = _foods;
    final Recipe preview = _draft.toRecipe();
    final RecipeMacros nutrition = MacroCalculator.forRecipe(
      preview,
      foods: foods,
    );
    final Macros whole = nutrition.total;
    final List<RecipeIngredient> lines = preview.allIngredients;
    final double gutter = MediaQuery.sizeOf(context).width >= 840
        ? HearthSpacing.gutterExpanded
        : HearthSpacing.gutterCompact;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        title: Text('Restaurant', style: context.text.sectionHeader),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceElevated,
          border: Border(top: BorderSide(color: colors.outline)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(HearthSpacing.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AmountAction(
                  key: const Key('save-order'),
                  // The meal is named, not just implied: a build that began
                  // on Tuesday's dinner has to say so at the end of it, or
                  // the only evidence that the slot travelled is the row it
                  // eventually writes. [LoggingIntent.action] is that
                  // wording, shared with the recipe editor — and it is the
                  // only place the difference between logging a meal and
                  // planning a future one is spelled.
                  label: widget.intent?.action ?? 'Save order',
                  busy: _saving,
                  onPressed: _saving ? null : _save,
                ),
                const SizedBox(height: HearthSpacing.xs),
                Text(
                  widget.intent == null
                      ? 'Saves a reusable order. Nothing is added to a meal.'
                      : 'Saves a reusable order. Confirm your personal '
                            'portion next.',
                  style: context.text.metadata.copyWith(
                    color: colors.textMuted,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: ListView(
          key: const Key('order-review'),
          padding: EdgeInsets.fromLTRB(gutter, gutter, gutter, gutter * 2),
          children: <Widget>[
            IdentityLine(icon: Icons.storefront, name: widget.restaurant),
            const SizedBox(height: HearthSpacing.xs),
            const ScreenTitle('Your order'),
            if (widget.intent case final LoggingIntent intent) ...<Widget>[
              const SizedBox(height: HearthSpacing.md),
              ContextStrip.forMeal(date: intent.date, slot: intent.slot),
            ],
            if (widget.variationOf case final String base) ...<Widget>[
              const SizedBox(height: HearthSpacing.md),
              Text('New variation', style: context.text.sectionHeader),
              const SizedBox(height: HearthSpacing.xs),
              Text(
                'Based on $base. Your saved usual stays unchanged.',
                style: context.text.body,
              ),
              if (_keepsPhoto) ...<Widget>[
                const SizedBox(height: HearthSpacing.xs),
                Text(
                  'The photo from your saved usual will be kept.',
                  style: context.text.metadata.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ],
            ],
            const SizedBox(height: HearthSpacing.lg),
            LabelledField(
              fieldKey: const Key('order-name'),
              label: 'Order name',
              hint: 'My chicken bowl',
              value: _name,
              errorText: _showErrors ? _nameError : null,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (String typed) => setState(() => _name = typed),
            ),
            const SizedBox(height: HearthSpacing.lg),
            Divider(height: 1, color: colors.outline),
            const SizedBox(height: HearthSpacing.lg),
            Text(
              'ONE WHOLE ORDER',
              style: context.text.label.copyWith(
                color: colors.accent,
                letterSpacing: 1,
              ),
            ),
            const SizedBox(height: HearthSpacing.xs),
            Text(
              '${whole.kcal.round()} calories',
              style: context.text.screenTitle,
            ),
            const SizedBox(height: HearthSpacing.xs),
            Text(
              'From ${lines.length} selected menu '
              '${lines.length == 1 ? 'component' : 'components'}.'
              '${nutrition.isIncomplete ? ' Some are not counted.' : ''}',
              style: context.text.body.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: HearthSpacing.lg),
            for (final RecipeIngredient line in lines) ...<Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: HearthSpacing.sm),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Text(line.name, style: context.text.ingredient),
                    ),
                    const SizedBox(width: HearthSpacing.md),
                    Text(
                      line.quantity == null
                          ? 'no amount'
                          : QuantityFormat.formatAsAuthored(line.quantity!),
                      style: context.text.metadata.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.outline),
            ],
            const SizedBox(height: HearthSpacing.md),
            Text(
              'Saved under Restaurant orders. No cooking steps, recipe yield '
              'or shopping details to fill in.',
              style: context.text.metadata.copyWith(color: colors.textMuted),
            ),
            const SizedBox(height: HearthSpacing.md),
            if (_photoFailed) ...<Widget>[
              Text(
                'Saved the order, but could not keep its photo. Try again.',
                style: context.text.body,
              ),
              const SizedBox(height: HearthSpacing.md),
            ],
            if (_saveError case final String said) ...<Widget>[
              Semantics(
                liveRegion: true,
                child: Text(
                  said,
                  style: context.text.body.copyWith(color: colors.error),
                ),
              ),
              const SizedBox(height: HearthSpacing.md),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                height: HearthTouch.minTarget,
                child: TextButton(
                  key: const Key('edit-components'),
                  // Back to the builder, which is still underneath with the
                  // picks on it — this review pushes rather than replaces,
                  // so changing your mind costs nothing.
                  onPressed: _saving
                      ? null
                      : () => Navigator.of(context).pop(false),
                  child: const Text('Edit components'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
