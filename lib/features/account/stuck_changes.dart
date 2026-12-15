import 'package:intl/intl.dart';

import '../../data/local/pending_write_store.dart';

/// What a stuck change was, said the way the person who made it would.
///
/// The confirmation before a discard lists these, and a list of table names
/// would be asking somebody to agree to lose something they cannot
/// recognise. Where the write carries its own name — a recipe's title, a
/// week's date — the line says it, because "a recipe" is not enough to know
/// whether it is the one you spent an evening on.
String describeStuckChange(PendingWrite write) {
  final String thing = _thing(write);
  final String verb = write.operation == WriteOperation.delete
      ? 'Removing'
      : 'Saving';
  return '$verb $thing';
}

/// When it was made, short enough to sit under the line above.
String describeStuckWhen(PendingWrite write) =>
    'From ${DateFormat('MMM d').format(write.queuedAt.toLocal())}';

String _thing(PendingWrite write) {
  final Map<String, Object?> p = write.payload;
  final String? named = _named(p['title']) ?? _named(p['name']);

  switch (write.entityTable) {
    case 'macro_targets':
      final DateTime? week = DateTime.tryParse('${p['week_start_date']}');
      return week == null
          ? 'a week’s macro targets'
          : 'the macro targets for the week of '
                '${DateFormat('MMM d').format(week)}';
    case 'ongoing_macro_targets':
      return 'your ongoing macro targets';
    case 'recipes':
      return named == null ? 'a recipe' : 'the recipe “$named”';
    case 'foods':
      return named == null ? 'a food' : 'the food “$named”';
    case 'collections':
      return named == null ? 'a collection' : 'the collection “$named”';
    case 'plan_templates':
      return named == null ? 'a saved week' : 'the saved week “$named”';
    case 'food_profiles':
      return 'a food’s serving details';
    case 'pinned_foods':
      return 'a pinned food';
    case 'recipe_favorites':
      return 'a favorite';
    case 'recipe_collections':
      return 'a recipe’s place in a collection';
    case 'meal_plan_entries':
      return 'a meal in your plan';
    case 'meal_plan_days':
      return 'a day in your plan';
    case 'shopping_lists':
      return named == null ? 'a shopping list' : 'the shopping list “$named”';
    case 'shopping_list_items':
      return named == null ? 'a shopping list item' : '“$named” on a list';
    case 'ingredient_matches':
      return 'an ingredient match';
    case 'menu_imports':
      return 'a menu import';
    default:
      // A table added after this list was written. Vague beats wrong, and
      // the count in the dialog's title is still right.
      return 'a change';
  }
}

String? _named(Object? value) {
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}
