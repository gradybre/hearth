import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/context_strip.dart';
import '../../app/widgets/screen_title.dart';
import '../../domain/foods/restaurant_menu.dart';
import '../../domain/models/food.dart';
import '../../domain/models/recipe.dart';
import '../plan/logging_intent.dart';
import 'eat_out_args.dart';
import 'restaurant_orders.dart';

/// Every saved restaurant order, under the restaurant it came from (S36).
///
/// Reached from the restaurant flow, where "Saved orders" is a destination
/// beside the restaurants themselves — repeating a usual is the fastest
/// restaurant meal there is, and the review found it buried one menu deep
/// behind choosing the restaurant first.
class RestaurantOrdersScreen extends ConsumerStatefulWidget {
  const RestaurantOrdersScreen({this.intent, super.key});

  final LoggingIntent? intent;

  @override
  ConsumerState<RestaurantOrdersScreen> createState() =>
      _RestaurantOrdersScreenState();
}

class _RestaurantOrdersScreenState
    extends ConsumerState<RestaurantOrdersScreen> {
  final TextEditingController _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  /// Matches the order's own name or the restaurant's, because people look
  /// for both: "the Chipotle one" and "my chicken bowl" are the same search.
  List<RestaurantOrders> _narrow(List<RestaurantOrders> groups) {
    final String query = _query.text.trim().toLowerCase();
    if (query.isEmpty) return groups;
    final List<RestaurantOrders> found = <RestaurantOrders>[];
    for (final RestaurantOrders group in groups) {
      if (group.restaurant.toLowerCase().contains(query)) {
        found.add(group);
        continue;
      }
      final List<Recipe> orders = <Recipe>[
        for (final Recipe order in group.orders)
          if (order.title.toLowerCase().contains(query)) order,
      ];
      if (orders.isNotEmpty) {
        found.add(
          RestaurantOrders(restaurant: group.restaurant, orders: orders),
        );
      }
    }
    return found;
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final List<Recipe> recipes =
        ref.watch(recipeLibraryProvider).value ?? const <Recipe>[];
    final Map<String, Food> foods = <String, Food>{
      for (final Food food
          in ref.watch(foodLibraryProvider).value ?? const <Food>[])
        food.id: food,
    };
    final List<RestaurantOrders> all = RestaurantMenu.groupOrders(
      recipes: recipes,
      foods: foods,
      favourites:
          ref.watch(favoriteRecipeIdsProvider).value ?? const <String>{},
    );
    final List<RestaurantOrders> groups = _narrow(all);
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
      body: SafeArea(
        child: ListView(
          key: const Key('saved-orders-list'),
          padding: EdgeInsets.fromLTRB(gutter, gutter, gutter, gutter * 3),
          children: <Widget>[
            const ScreenTitle('Restaurant orders'),
            const SizedBox(height: HearthSpacing.xs),
            Row(
              children: <Widget>[
                ExcludeSemantics(
                  child: Icon(
                    Icons.people_outline,
                    size: 18,
                    color: colors.textMuted,
                  ),
                ),
                const SizedBox(width: HearthSpacing.xs),
                Flexible(
                  child: Text(
                    'Shared with your household',
                    style: context.text.metadata.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                ),
              ],
            ),
            if (widget.intent case final LoggingIntent intent) ...<Widget>[
              const SizedBox(height: HearthSpacing.md),
              ContextStrip.forMeal(date: intent.date, slot: intent.slot),
            ],
            const SizedBox(height: HearthSpacing.lg),
            if (all.isNotEmpty) ...<Widget>[
              TextField(
                key: const Key('saved-orders-search'),
                controller: _query,
                onChanged: (String _) => setState(() {}),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search, size: 20),
                  hintText: 'Search saved orders or restaurants',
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
            ],
            if (all.isEmpty)
              Text(
                'No saved orders yet. Building an order from a menu saves '
                'one you can repeat.',
                style: context.text.body.copyWith(color: colors.textSecondary),
              )
            else if (groups.isEmpty)
              Text(
                'No saved order or restaurant matches '
                '"${_query.text.trim()}".',
                style: context.text.body.copyWith(color: colors.textSecondary),
              ),
            for (final RestaurantOrders group in groups)
              RestaurantOrderGroup(group: group, intent: widget.intent),
            const SizedBox(height: HearthSpacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                height: HearthTouch.minTarget,
                child: TextButton.icon(
                  key: const Key('build-new-order'),
                  onPressed: () => context.push<void>(
                    '/recipe/eat-out',
                    extra: EatOutArgs(intent: widget.intent),
                  ),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Build a new restaurant order'),
                ),
              ),
            ),
            const SizedBox(height: HearthSpacing.sm),
            Text(
              'Customizations save as a new variation. Current menu changes '
              'are reviewed before logging.',
              style: context.text.metadata.copyWith(color: colors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
