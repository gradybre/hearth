import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../domain/foods/restaurant_menu.dart';
import '../../domain/models/food.dart';
import '../../domain/models/macros.dart';
import '../../domain/models/recipe.dart';
import '../../domain/recipes/macro_calculator.dart';
import '../plan/logging_intent.dart';
import 'eat_out_args.dart';
import 'log_usual_order.dart';

/// What this household has already ordered, grouped by where (S36).
///
/// Two screens show these: the saved-orders destination inside the
/// restaurant flow, and the Restaurant orders half of the recipe library.
/// They are the same list with the same actions, so they are the same
/// widget — a second copy would be the one that forgot to revalidate the
/// menu before logging.
class RestaurantOrderGroup extends ConsumerWidget {
  const RestaurantOrderGroup({
    required this.group,
    required this.intent,
    this.showHeading = true,
    super.key,
  });

  final RestaurantOrders group;

  /// The meal these would be logged into, when this is on the way to one.
  /// Null in the library, where the day and meal are asked for instead.
  final LoggingIntent? intent;

  /// False where the surrounding screen is already about one restaurant.
  final bool showHeading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Map<String, Food> foods = <String, Food>{
      for (final Food food in ref.watch(foodLibraryProvider).value ?? <Food>[])
        food.id: food,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (showHeading) ...<Widget>[
          Text(
            group.restaurant,
            key: Key('orders-at-${group.restaurant}'),
            style: context.text.screenSection,
          ),
          const SizedBox(height: HearthSpacing.sm),
        ],
        for (final Recipe order in group.orders)
          _OrderCard(
            order: order,
            restaurant: group.restaurant,
            intent: intent,
            foods: foods,
          ),
      ],
    );
  }
}

class _OrderCard extends ConsumerWidget {
  const _OrderCard({
    required this.order,
    required this.restaurant,
    required this.intent,
    required this.foods,
  });

  final Recipe order;
  final String restaurant;
  final LoggingIntent? intent;
  final Map<String, Food> foods;

  /// The components, named in the order they were saved in.
  ///
  /// The names the recipe holds, not the foods they matched to: an order
  /// whose component has been retired from the menu still says what was in
  /// it, which is the whole reason the lines are kept (spec §5.2).
  String get _components =>
      order.allIngredients.map((RecipeIngredient line) => line.name).join(', ');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final HearthColors colors = context.colors;
    final RecipeMacros nutrition = MacroCalculator.forRecipe(
      order,
      foods: foods,
    );
    final Macros whole = nutrition.total;
    final String? said =
        nutrition.ingredients.every((IngredientMacros line) => !line.isResolved)
        ? null
        : '${whole.kcal.round()} cal per whole order'
              '${nutrition.isIncomplete ? ' · some components are not counted' : ''}';

    return Padding(
      padding: const EdgeInsets.only(bottom: HearthSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border(left: BorderSide(color: colors.accent, width: 3)),
            ),
            padding: const EdgeInsets.all(HearthSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // The name opens the order, as a title does everywhere else
                // in the library: "Details" below is the same destination
                // named in words, for anyone who does not expect a heading
                // to be a link.
                InkWell(
                  key: Key('usual-open-${order.id}'),
                  onTap: () => context.push('/recipe/${order.id}'),
                  child: Text(order.title, style: context.text.ingredient),
                ),
                if (_components.isNotEmpty) ...<Widget>[
                  const SizedBox(height: HearthSpacing.xxs),
                  Text(
                    _components,
                    style: context.text.metadata.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
                if (said case final String figure) ...<Widget>[
                  const SizedBox(height: HearthSpacing.xxs),
                  Text(
                    figure,
                    style: context.text.metadata.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: HearthSpacing.sm),
          Wrap(
            spacing: HearthSpacing.sm,
            runSpacing: HearthSpacing.sm,
            children: <Widget>[
              Semantics(
                label: order.title,
                child: FilledButton(
                  key: Key('usual-log-${order.id}'),
                  onPressed: () => logUsualOrder(
                    context,
                    ref,
                    restaurant: restaurant,
                    orderId: order.id,
                    intent: intent,
                  ),
                  child: const Text('Log this'),
                ),
              ),
              Semantics(
                label: order.title,
                child: OutlinedButton(
                  key: Key('usual-customize-${order.id}'),
                  onPressed: () => context.push<void>(
                    '/recipe/eat-out',
                    extra: EatOutArgs(
                      intent: intent,
                      restaurant: restaurant,
                      customizeOrderId: order.id,
                    ),
                  ),
                  child: const Text('Customize'),
                ),
              ),
              Semantics(
                label: order.title,
                child: TextButton(
                  key: Key('usual-details-${order.id}'),
                  onPressed: () => context.push('/recipe/${order.id}'),
                  child: const Text('Details'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
