import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../domain/foods/restaurant_menu.dart';
import '../../domain/foods/usual_order_projection.dart';
import '../../domain/format/quantity_format.dart';
import '../../domain/models/food.dart';
import '../../domain/models/recipe.dart';
import '../../domain/parsing/amount_parser.dart';
import '../plan/log_sheet.dart';
import '../plan/logging_intent.dart';
import 'usual_order_destination_sheet.dart';

/// Logging a saved restaurant order, from wherever it is offered.
///
/// Lifted out of the restaurant builder when the saved orders gained a
/// screen of their own (S36). Everything here is a guard somebody earned:
/// the menu can change while a chooser is open, a component can be retired
/// out from under an order, and a deduction can be left with nothing to come
/// off. A second copy of this on the library's side would be a second copy
/// of all of that, and the one that fell behind would be the one logging the
/// wrong number.

/// One sentence, where the tap happened, in words rather than a colour.
void sayOnScreen(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
}

/// Why this order cannot be logged as it stands, or null when it can.
String? usualOrderRefusal(UsualOrderProjection base, Map<String, Food> foods) {
  if (base.nutrition.total.isBelowNothing) {
    return 'That comes to less than nothing. Review the saved order in '
        'Details before logging.';
  }
  if (usualOrderModifierProblem(base.recipe, foods) case final String problem) {
    return problem;
  }
  if (base.picks.any((MenuPick p) => p.isRemoval || p.food.isModifier) &&
      !base.picks.any((MenuPick p) => !p.food.isModifier && p.count > 0)) {
    return 'Keep a menu item for the adjustments to apply to. Review this '
        'order in Details.';
  }
  return null;
}

/// The sheet that shows what current menu facts cannot restore, or what has
/// changed under an order while it was being chosen.
///
/// Returns true when the person accepted what it showed. An order with
/// nothing to say skips it.
Future<bool> reviewUsualComponents(
  BuildContext context,
  UsualOrderProjection base, {
  bool changed = false,
}) async {
  if (!changed && base.unresolved.isEmpty) return true;
  return await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        backgroundColor: context.colors.background,
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        builder: (BuildContext context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(HearthSpacing.lg),
            children: <Widget>[
              Text(
                changed ? 'Review current order' : 'Review saved components',
                style: context.text.sectionHeader,
              ),
              Text(
                changed
                    ? 'This order or its menu portions changed while you were choosing. '
                          'Check the current quantities before continuing.'
                    : 'Current menu facts cannot restore every saved component. '
                          'The original lines stay in the recipe; missing nutrition '
                          'is not filled in.',
                style: context.text.body,
              ),
              if (changed)
                Text(
                  'Whole order · ${writeAmount(base.recipe.servings)} '
                  '${base.recipe.servings == 1 ? 'serving' : 'servings'}',
                  style: context.text.metadata,
                ),
              for (final UsualOrderComponent component
                  in changed ? base.components : base.unresolved)
                Padding(
                  padding: const EdgeInsets.only(top: HearthSpacing.md),
                  child: Text(
                    '${changed && component.ingredient.quantity != null ? '${QuantityFormat.formatAsAuthored(component.ingredient.quantity!)} ' : ''}'
                    '${component.ingredient.name}'
                    '${component.reason == null ? '' : ': ${component.reason}'}'
                    '${changed && component.pick != null ? ' · ${writeAmount(component.pick!.count)} × current menu portion' : ''}',
                    style: context.text.body,
                  ),
                ),
              const SizedBox(height: HearthSpacing.md),
              FilledButton(
                key: const Key('usual-continue-review'),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text(
                  'Continue to review',
                  textAlign: TextAlign.center,
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ) ??
      false;
}

/// Logs a saved order against current menu facts, reviewing anything that
/// changed first.
///
/// [intent] is the meal this started from, when it started from one. Without
/// it the day and meal are asked for, because a library order has no diary
/// destination and inheriting one from another visit is how a Tuesday lunch
/// becomes tonight's dinner.
Future<void> logUsualOrder(
  BuildContext context,
  WidgetRef ref, {
  required String restaurant,
  required String orderId,
  LoggingIntent? intent,
}) async {
  Map<String, Food> currentFoods() => <String, Food>{
    for (final Food food in ref.read(foodLibraryProvider).value ?? <Food>[])
      food.id: food,
  };

  Recipe? currentOrder() {
    for (final Recipe recipe
        in ref.read(recipeLibraryProvider).value ?? <Recipe>[]) {
      if (recipe.id == orderId && !recipe.isDeleted) return recipe;
    }
    return null;
  }

  FocusScope.of(context).unfocus();
  final Recipe? current = currentOrder();
  if (current == null) {
    sayOnScreen(context, 'This saved order is no longer available.');
    return;
  }
  UsualOrderProjection accepted = UsualOrderProjection.resolve(
    recipe: current,
    restaurant: restaurant,
    foods: currentFoods(),
  );
  if (usualOrderRefusal(accepted, currentFoods()) case final String why) {
    sayOnScreen(context, why);
    return;
  }
  if (!await reviewUsualComponents(context, accepted) || !context.mounted) {
    return;
  }
  final LoggingIntent? destination =
      intent ?? await showUsualOrderDestination(context);
  if (destination == null || !context.mounted) return;

  // A chooser or review can stay open while another device changes the
  // recipe/menu. Each accepted review covers only the evidence it showed.
  // Recheck after every await; the portion sheet then owns its live guard.
  while (true) {
    if (!context.mounted) return;
    final Recipe? latest = currentOrder();
    if (latest == null) {
      sayOnScreen(context, 'This saved order is no longer available.');
      return;
    }
    final UsualOrderProjection now = UsualOrderProjection.resolve(
      recipe: latest,
      restaurant: restaurant,
      foods: currentFoods(),
    );
    if (usualOrderRefusal(now, currentFoods()) case final String why) {
      sayOnScreen(context, why);
      return;
    }
    if (!accepted.hasSamePortionBasis(now)) {
      final bool again = await reviewUsualComponents(
        context,
        now,
        changed: true,
      );
      if (!again || !context.mounted) return;
      accepted = now;
      continue;
    }
    await showLogSheet(
      context,
      date: destination.date,
      slot: destination.slot,
      initialRecipeId: latest.id,
      initialIntent: destination,
    );
    return;
  }
}
