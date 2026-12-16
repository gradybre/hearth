import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/adapters/ai_measure_source.dart';
import '../data/adapters/archive_file_share.dart';
import '../data/adapters/archive_photo_reader.dart';
import '../data/adapters/data_export.dart';
import '../data/adapters/edge_function_ai_measure.dart';
import '../data/adapters/edge_function_label_reader.dart';
import '../data/adapters/edge_function_menu_reader.dart';
import '../data/adapters/edge_function_recipe_ai.dart';
import '../data/adapters/edge_function_recipe_icon.dart';
import '../data/adapters/edge_function_shopping_assistant.dart';
import '../data/adapters/edge_function_thermostat.dart';
import '../data/adapters/food_data_archive.dart';
import '../data/adapters/image_picker_photos.dart';
import '../data/adapters/kitchen_devices.dart';
import '../data/adapters/label_reader.dart';
import '../data/adapters/library_nutrition_source.dart';
import '../data/adapters/menu_reader.dart';
import '../data/adapters/nutrition_lookup.dart';
import '../data/adapters/nutrition_source.dart';
import '../data/adapters/open_food_facts_source.dart';
import '../data/adapters/pdf_pages.dart';
import '../data/adapters/pdfx_pages.dart';
import '../data/adapters/photo_picker.dart';
import '../data/adapters/platform_kitchen_devices.dart';
import '../data/adapters/platform_shared_content.dart';
import '../data/adapters/published_measure_lookup.dart';
import '../data/adapters/recipe_ai.dart';
import '../data/adapters/recipe_icon.dart';
import '../data/adapters/share_plus_file_share.dart';
import '../data/adapters/shared_content.dart';
import '../data/adapters/shopping_assistant.dart';
import '../data/adapters/thermostat.dart';
import '../data/adapters/usda_nutrition_source.dart';
import '../data/adapters/usda_portion_lookup.dart';
import '../data/auth/account_cache.dart';
import '../data/auth/auth_gateway.dart';
import '../data/auth/local_auth_gateway.dart';
import '../data/auth/password_recovery.dart';
import '../data/auth/supabase_auth_gateway.dart';
import '../data/house/ha_credentials.dart';
import '../data/house/ha_repository.dart';
import '../data/local/collection_store.dart';
import '../data/local/cook_session_store.dart';
import '../data/local/cook_timer_store.dart';
import '../data/local/editor_draft_store.dart';
import '../data/local/food_profile_store.dart';
import '../data/local/food_store.dart';
import '../data/local/hearth_database.dart';
import '../data/local/ingredient_match_store.dart';
import '../data/local/measurement_store.dart';
import '../data/local/pending_write_store.dart';
import '../data/local/pinned_food_store.dart';
import '../data/local/plan_store.dart';
import '../data/local/preference_store.dart';
import '../data/local/recipe_photo_store.dart';
import '../data/local/recipe_store.dart';
import '../data/local/shopping_store.dart';
import '../data/remote/photo_storage.dart';
import '../data/remote/remote_gateway.dart';
import '../data/remote/supabase_photo_storage.dart';
import '../data/remote/supabase_remote_gateway.dart';
import '../data/repositories/collection_repository.dart';
import '../data/repositories/food_merge_repository.dart';
import '../data/repositories/food_profile_repository.dart';
import '../data/repositories/food_repository.dart';
import '../data/repositories/ingredient_match_repository.dart';
import '../data/repositories/menu_import_repository.dart';
import '../data/repositories/pinned_food_repository.dart';
import '../data/repositories/plan_repository.dart';
import '../data/repositories/recipe_repository.dart';
import '../data/repositories/shopping_repository.dart';
import '../data/sync/library_sync.dart';
import '../data/sync/photo_sync.dart';
import '../data/sync/record_sync.dart';
import '../data/sync/remote_rows.dart';
import '../data/sync/sync_checkpoints.dart';
import '../data/sync/sync_engine.dart';
import '../data/sync/sync_scope.dart';
import '../domain/cooking/cook_session.dart';
import '../domain/foods/food_merge.dart';
import '../domain/foods/food_query.dart';
import '../domain/foods/menu_provenance.dart';
import '../domain/foods/no_match_rule.dart';
import '../domain/measurement/measurement_choice.dart';
import '../domain/measurement/measurement_review.dart';
import '../domain/models/food.dart';
import '../domain/models/food_profile.dart';
import '../domain/models/macros.dart';
import '../domain/models/recipe.dart';
import '../domain/planning/day_progress.dart';
import '../domain/planning/meal_plan.dart';
import '../domain/planning/recent_log.dart';
import '../domain/planning/target_schedule.dart';
import '../domain/planning/week.dart';
import '../domain/planning/week_template.dart';
import '../domain/recipes/ingredient_matcher.dart';
import '../domain/recipes/macro_calculator.dart';
import '../domain/recipes/recipe_query.dart';
import '../domain/recipes/repair_queue.dart';
import '../domain/text/text_normaliser.dart';
import '../domain/units/portion_measure.dart';
import '../features/plan/week_view_preference.dart';
import 'cook_timers.dart';
import 'shell/launch_target.dart';
import 'shell/sections.dart';
import 'sync_controller.dart';
import 'theme/theme_choice.dart';

/// The app's object graph.
///
/// Features read repositories from here and never touch Drift or Supabase
/// directly (CLAUDE.md layering rule). Tests override the leaves — the
/// database and the household — and get the real wiring above them.

/// The local cache. Overridden in tests with an in-memory database.
final Provider<HearthDatabase> databaseProvider = Provider<HearthDatabase>((
  Ref ref,
) {
  final HearthDatabase db = HearthDatabase();
  ref.onDispose(db.close);
  return db;
});

final Provider<RecipeStore> recipeStoreProvider = Provider<RecipeStore>(
  (Ref ref) => RecipeStore(ref.watch(databaseProvider)),
);

final Provider<PendingWriteStore> pendingWriteStoreProvider =
    Provider<PendingWriteStore>(
      (Ref ref) => PendingWriteStore(ref.watch(databaseProvider)),
    );

/// The household whose library is on screen.
///
/// Comes from the signed-in account. Falls back to the fixed local id while
/// the account is still loading and in unconfigured builds — the same id the
/// app used before accounts existed, so a device used offline keeps its
/// library when it first signs in.
final Provider<String> currentHouseholdIdProvider = Provider<String>(
  (Ref ref) =>
      ref.watch(accountProvider).value?.householdId ??
      LocalAuthGateway.account.householdId,
);

final Provider<RecipeRepository> recipeRepositoryProvider =
    Provider<RecipeRepository>(
      (Ref ref) => RecipeRepository(
        database: ref.watch(databaseProvider),
        store: ref.watch(recipeStoreProvider),
        queue: ref.watch(pendingWriteStoreProvider),
        householdId: ref.watch(currentHouseholdIdProvider),
      ),
    );

/// The household's recipes, re-emitted whenever the local cache changes.
final StreamProvider<List<Recipe>> recipeLibraryProvider =
    StreamProvider<List<Recipe>>(
      (Ref ref) => ref.watch(recipeRepositoryProvider).watchAll(),
    );

/// One recipe by id, including soft-deleted ones so a past log still resolves.
// Type left to inference: Riverpod's family provider type names are internal
// and have moved between majors.
final recipeByIdProvider = FutureProvider.family<Recipe?, String>((
  Ref ref,
  String id,
) async {
  // Re-read when the library changes so an edit shows up here too.
  ref.watch(recipeLibraryProvider);
  return ref.watch(recipeRepositoryProvider).byId(id);
});

final Provider<FoodStore> foodStoreProvider = Provider<FoodStore>(
  (Ref ref) => FoodStore(ref.watch(databaseProvider)),
);

final Provider<FoodProfileStore> foodProfileStoreProvider =
    Provider<FoodProfileStore>(
      (Ref ref) => FoodProfileStore(ref.watch(databaseProvider)),
    );

final Provider<FoodProfileRepository> foodProfileRepositoryProvider =
    Provider<FoodProfileRepository>(
      (Ref ref) => FoodProfileRepository(
        database: ref.watch(databaseProvider),
        store: ref.watch(foodProfileStoreProvider),
        queue: ref.watch(pendingWriteStoreProvider),
        userId: ref.watch(currentUserIdProvider),
      ),
    );

/// The user's own food profile, never null (spec §5.8 makes it skippable).
final StreamProvider<FoodProfile> foodProfileProvider =
    StreamProvider<FoodProfile>(
      (Ref ref) => ref.watch(foodProfileRepositoryProvider).watchMine(),
    );

final Provider<FoodRepository> foodRepositoryProvider =
    Provider<FoodRepository>(
      (Ref ref) => FoodRepository(
        database: ref.watch(databaseProvider),
        store: ref.watch(foodStoreProvider),
        queue: ref.watch(pendingWriteStoreProvider),
        householdId: ref.watch(currentHouseholdIdProvider),
      ),
    );

/// The household's foods plus the global catalogue, re-emitted on any local
/// change.
final StreamProvider<List<Food>> foodLibraryProvider =
    StreamProvider<List<Food>>(
      (Ref ref) => ref.watch(foodRepositoryProvider).watchAll(),
    );

/// One food by id, including soft-deleted ones so a past log still resolves.
final foodByIdProvider = FutureProvider.family<Food?, String>((
  Ref ref,
  String id,
) async {
  ref.watch(foodLibraryProvider);
  return ref.watch(foodRepositoryProvider).byId(id);
});

final Provider<IngredientMatchStore> ingredientMatchStoreProvider =
    Provider<IngredientMatchStore>(
      (Ref ref) => IngredientMatchStore(ref.watch(databaseProvider)),
    );

/// Remembered ingredient answers, queued for the household (spec §5.3, §7.1).
///
/// The store writes locally; this is what makes the answer reach the other
/// phone. Everything that records one goes through here — a correction made
/// on one device is a correction made for the kitchen, not for a handset.
final Provider<IngredientMatchRepository> ingredientMatchRepositoryProvider =
    Provider<IngredientMatchRepository>(
      (Ref ref) => IngredientMatchRepository(
        database: ref.watch(databaseProvider),
        store: ref.watch(ingredientMatchStoreProvider),
        queue: ref.watch(pendingWriteStoreProvider),
        householdId: ref.watch(currentHouseholdIdProvider),
      ),
    );

/// Every remembered ingredient-string to food mapping for this household,
/// keyed by normalised string (spec §5.3).
final FutureProvider<Map<String, String>> rememberedMatchesProvider =
    FutureProvider<Map<String, String>>((Ref ref) {
      // Re-read when the food library changes, so a deleted food stops being
      // suggested.
      ref.watch(foodLibraryProvider);
      return ref.watch(ingredientMatchRepositoryProvider).allFor();
    });

/// What this household says needs no food at all — salt, pepper, a spice
/// (spec §5.3).
///
/// Combines its own rows with the seasonings Hearth ships knowing about, and
/// with the ones it has disagreed with. Nothing is written into anybody's data
/// to make the built-ins work; a row only appears when somebody says something.
final FutureProvider<NoMatchRules> noMatchRulesProvider =
    FutureProvider<NoMatchRules>(
      (Ref ref) => ref.watch(ingredientMatchRepositoryProvider).noMatchRules(),
    );

/// The food most often matched to each ingredient name, across every recipe
/// in the library (spec §5.3's "previously-used" tier, applied household-wide
/// rather than within one recipe — see [IngredientMatcher.mostUsedByName]).
final Provider<Map<String, String>> mostUsedFoodsProvider =
    Provider<Map<String, String>>((Ref ref) {
      final List<Recipe> recipes =
          ref.watch(recipeLibraryProvider).value ?? const <Recipe>[];
      return IngredientMatcher.mostUsedByName(<(String, String?)>[
        for (final Recipe recipe in recipes)
          for (final RecipeIngredient ingredient in recipe.allIngredients)
            (ingredient.name, ingredient.foodId),
      ]);
    });

/// The person whose plan and logs are on screen.
///
/// Plans, logs, and targets are user-scoped, not household-scoped: two people
/// share a library but never a diary (spec §4). Auth fills this in; until then
/// it is a fixed local id.
/// The signed-in user. User-scoped data — plans, logs, targets, favourites —
/// hangs off this (spec §8.2).
final Provider<String> currentUserIdProvider = Provider<String>(
  (Ref ref) =>
      ref.watch(accountProvider).value?.userId ??
      LocalAuthGateway.account.userId,
);

final Provider<PlanStore> planStoreProvider = Provider<PlanStore>(
  (Ref ref) => PlanStore(ref.watch(databaseProvider)),
);

final Provider<PlanRepository> planRepositoryProvider =
    Provider<PlanRepository>(
      (Ref ref) => PlanRepository(
        database: ref.watch(databaseProvider),
        store: ref.watch(planStoreProvider),
        queue: ref.watch(pendingWriteStoreProvider),
        userId: ref.watch(currentUserIdProvider),
      ),
    );

/// The day the planner is showing. Defaults to today.
final NotifierProvider<SelectedDate, DateTime> selectedDateProvider =
    NotifierProvider<SelectedDate, DateTime>(SelectedDate.new);

class SelectedDate extends Notifier<DateTime> {
  @override
  DateTime build() => dayKey(DateTime.now());

  void select(DateTime date) => state = dayKey(date);

  void shiftDays(int days) =>
      state = DateTime(state.year, state.month, state.day + days);

  void today() => state = dayKey(DateTime.now());
}

/// Emits whenever the local plan changes, so day and week views refresh.
final StreamProvider<void> planChangesProvider = StreamProvider<void>(
  (Ref ref) => ref.watch(planRepositoryProvider).watchChanges(),
);

/// The entries on the selected day.
/// The weeks worth having again (spec §5.6).
///
/// A future that gets invalidated, not a live stream — the same shape as
/// [dayEntriesProvider]. A sqlite subscription cannot be driven by the fake
/// async a widget test runs on, so it stays open at teardown and hangs the
/// whole run; and templates change only when somebody saves or forgets one,
/// which is exactly when an invalidate is easy to write.
final FutureProvider<List<WeekTemplate>> weekTemplatesProvider =
    FutureProvider<List<WeekTemplate>>(
      (Ref ref) => ref.watch(planRepositoryProvider).templates(),
    );

final FutureProvider<List<MealPlanEntry>> dayEntriesProvider =
    FutureProvider<List<MealPlanEntry>>((Ref ref) {
      ref.watch(planChangesProvider);
      return ref
          .watch(planRepositoryProvider)
          .entriesFor(ref.watch(selectedDateProvider));
    });

/// Both exact-week and ongoing changes refresh the planner, including pulls
/// from another device that leave the meal entries untouched.
final StreamProvider<int> targetChangesProvider = StreamProvider<int>(
  (Ref ref) => ref.watch(planRepositoryProvider).watchTargetChanges(),
);

/// A captured week keeps its own resolution while the selected day moves.
final targetResolutionProvider =
    FutureProvider.family<ResolvedTargets, DateTime>((Ref ref, DateTime date) {
      ref.watch(targetChangesProvider);
      return ref.watch(planRepositoryProvider).targetResolutionFor(date);
    });

final FutureProvider<ResolvedTargets> dayTargetResolutionProvider =
    FutureProvider<ResolvedTargets>((Ref ref) {
      return ref.watch(
        targetResolutionProvider(ref.watch(selectedDateProvider)).future,
      );
    });

/// The macro targets covering the selected day's week, or null when unset.
final FutureProvider<MacroTargets?> dayTargetsProvider =
    FutureProvider<MacroTargets?>(
      (Ref ref) async =>
          (await ref.watch(dayTargetResolutionProvider.future)).targets,
    );

// ── Shopping (spec §5.7) ─────────────────────────────────────────────────────

final Provider<ShoppingRepository> shoppingRepositoryProvider =
    Provider<ShoppingRepository>(
      (Ref ref) => ShoppingRepository(
        database: ref.watch(databaseProvider),
        store: ShoppingStore(ref.watch(databaseProvider)),
        queue: PendingWriteStore(ref.watch(databaseProvider)),
        householdId: ref.watch(currentHouseholdIdProvider),
      ),
    );

/// The range the list currently covers.
///
/// Adjustable, and deliberately not a week: the shop happens on a Friday for a
/// stretch covering the weekend and the week after (spec §5.7).
class ShoppingRange extends Notifier<({DateTime from, DateTime to})> {
  /// Whether the dates on screen are the user's rather than the list's.
  ///
  /// Once they have chosen, the list must stop speaking for them — see the
  /// listener below.
  bool _chosen = false;

  @override
  ({DateTime from, DateTime to}) build() {
    // A different household is a different list, and a range chosen for the
    // old one means nothing against it. Watched, so signing in rebuilds this;
    // the flag is cleared here because Riverpod reuses the notifier object
    // across rebuilds, so a stale `true` would outlive the state it was about
    // and pin the range for good.
    ref.watch(currentHouseholdIdProvider);
    _chosen = false;

    // The list's own range, rather than "today plus six" regardless. Build a list on Friday covering the weekend and the week
    // after, open the app on Sunday, and the dates on screen used to describe
    // a different stretch from the one the lines came from — and rebuilding
    // then moved the list to match the label rather than the other way round.
    //
    // Listened to rather than watched. Watching would rebuild this notifier
    // every time anything about the list changed — ticking an item is a
    // change — and each rebuild would discard dates the user had just chosen.
    //
    // No `fireImmediately`: a listener that fires inside `build` assigns
    // `state` and then `build` returns over the top of it, silently. That is
    // not a hypothetical — it is what the first version of this did, and it
    // left the fix working in a test and not on the phone, because the screen
    // only builds its body once the list has loaded and so always hit the
    // already-loaded case.
    ref.listen(shoppingListProvider, (
      AsyncValue<ShoppingListSnapshot?>? _,
      AsyncValue<ShoppingListSnapshot?> next,
    ) {
      if (_chosen) return;
      if (next.value case final ShoppingListSnapshot saved) {
        state = (from: saved.from, to: saved.to);
      }
    });

    // The list as it already stands, which on the screen's own path is the
    // usual case rather than the exception.
    if (ref.read(shoppingListProvider).value
        case final ShoppingListSnapshot saved) {
      return (from: saved.from, to: saved.to);
    }

    // No list yet: today, and the week that follows it.
    return ref.read(shoppingRepositoryProvider).defaultRange();
  }

  void set({DateTime? from, DateTime? to}) {
    _chosen = true;
    final DateTime start = from ?? state.from;
    final DateTime end = to ?? state.to;
    // A range that ends before it starts is a mis-tap, not an instruction.
    state = end.isBefore(start)
        ? (from: start, to: start)
        : (from: start, to: end);
  }
}

final NotifierProvider<ShoppingRange, ({DateTime from, DateTime to})>
shoppingRangeProvider =
    NotifierProvider<ShoppingRange, ({DateTime from, DateTime to})>(
      ShoppingRange.new,
    );

/// Whether spices are pulled from recipes. Off by default (spec §5.7).
final NotifierProvider<ShoppingSeasonings, bool> shoppingSeasoningsProvider =
    NotifierProvider<ShoppingSeasonings, bool>(ShoppingSeasonings.new);

class ShoppingSeasonings extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;
}

/// Editing the list by asking (spec §5.7).
///
/// Nullable for the same reason as the other AI surfaces: the key lives in an
/// Edge Function, so an unconfigured build has no way to, and the panel hides
/// itself rather than failing on send.
final Provider<ShoppingAssistant?> shoppingAssistantProvider =
    Provider<ShoppingAssistant?>(
      (Ref ref) => ref.watch(supabaseReadyProvider)
          ? EdgeFunctionShoppingAssistant(Supabase.instance.client)
          : null,
    );

final StreamProvider<void> shoppingChangesProvider = StreamProvider<void>(
  (Ref ref) => ref.watch(shoppingRepositoryProvider).watchChanges(),
);

/// The list as it stands, or null when none has been built.
final FutureProvider<ShoppingListSnapshot?> shoppingListProvider =
    FutureProvider<ShoppingListSnapshot?>((Ref ref) {
      ref.watch(shoppingChangesProvider);
      return ref.watch(shoppingRepositoryProvider).current();
    });

/// The plan across the shopping range, which is what the list is built from.
final FutureProvider<Map<DateTime, List<MealPlanEntry>>> shoppingPlanProvider =
    FutureProvider<Map<DateTime, List<MealPlanEntry>>>((Ref ref) {
      ref.watch(planChangesProvider);
      final ({DateTime from, DateTime to}) range = ref.watch(
        shoppingRangeProvider,
      );
      return ref
          .watch(planRepositoryProvider)
          .entriesBetween(range.from, range.to);
    });

/// Things logged recently, for one-tap repeat (spec §5.6).
final FutureProvider<List<RecentLog>> recentLogsProvider =
    FutureProvider<List<RecentLog>>((Ref ref) {
      ref.watch(planChangesProvider);
      return ref.watch(planRepositoryProvider).recentLogs();
    });

/// The same quick repeats, preferring the portion used for this meal slot.
/// All recents remains separate so switching scope preserves its ordering.
final mealRecentLogsProvider = FutureProvider.family<List<RecentLog>, MealSlot>(
  (Ref ref, MealSlot slot) {
    ref.watch(planChangesProvider);
    return ref.watch(planRepositoryProvider).recentLogs(preferredSlot: slot);
  },
);

/// Which planner view is showing: the day, or the week summary.
///
/// The day is the default because daily logging is the loop the app is judged
/// on; the week is where you step back and look.
/// The recipe showing in the library's detail pane, where there is one.
///
/// Null is the pane's empty state, and the state the library opens in: a
/// window wide enough for two columns is not a reason to open a recipe
/// nobody asked for. Below `HearthLayout.detailPaneBreakpoint` there is no
/// pane and this is not read — opening a recipe pushes, as it always has.
final NotifierProvider<SelectedRecipe, String?> selectedRecipeIdProvider =
    NotifierProvider<SelectedRecipe, String?>(SelectedRecipe.new);

class SelectedRecipe extends Notifier<String?> {
  @override
  String? build() => null;

  void show(String? recipeId) => state = recipeId;
}

/// The recipe the pane is actually showing.
///
/// [selectedRecipeIdProvider] is what somebody chose; this is what is on
/// screen. They differ in two cases, and both come from board B, where the
/// reader is never empty.
///
/// A window wide enough for two columns used to open with "Choose a
/// recipe" in the right-hand half — half the screen spent asking a
/// question whose answer was in the other half. Brendan authorised the
/// board's treatment in the November handoff: with nothing chosen, the
/// pane reads the first recipe in the list.
///
/// And a filter that hides the chosen recipe hands the pane back to the
/// first of what is left, rather than leaving the reader on a recipe the
/// list no longer contains.
///
/// It is derived, never written. Falling back by calling `show()` would
/// make the app look as though somebody had picked that recipe — the
/// difference matters for anything that ever treats a selection as an
/// action, and for the back behaviour of a deep link. A link to
/// `/recipe/:id` is unaffected either way: that is a route, not a
/// selection.
final Provider<String?> shownRecipeIdProvider = Provider<String?>((Ref ref) {
  final List<Recipe> visible =
      ref.watch(filteredRecipesProvider).value ?? const <Recipe>[];
  if (visible.isEmpty) return null;
  final String? chosen = ref.watch(selectedRecipeIdProvider);
  final bool stillVisible =
      chosen != null && visible.any((Recipe r) => r.id == chosen);
  return stillVisible ? chosen : visible.first.id;
});

enum PlanView { day, week }

final NotifierProvider<PlanViewMode, PlanView> planViewProvider =
    NotifierProvider<PlanViewMode, PlanView>(PlanViewMode.new);

final NotifierProvider<WeekViewPreference, WeekViewPreferenceState>
weekViewPreferenceProvider =
    NotifierProvider<WeekViewPreference, WeekViewPreferenceState>(
      WeekViewPreference.new,
    );

class PlanViewMode extends Notifier<PlanView> {
  @override
  PlanView build() => PlanView.day;

  void show(PlanView view) => state = view;
}

/// Every entry in the selected day's week, keyed by day.
final FutureProvider<Map<DateTime, List<MealPlanEntry>>> weekEntriesProvider =
    FutureProvider<Map<DateTime, List<MealPlanEntry>>>((Ref ref) {
      ref.watch(planChangesProvider);
      final List<DateTime> days = weekOf(ref.watch(selectedDateProvider));
      return ref
          .watch(planRepositoryProvider)
          .entriesBetween(days.first, days.last);
    });

// ── Favourites and collections (spec §5.2) ───────────────────────────────────

final Provider<CollectionStore> collectionStoreProvider =
    Provider<CollectionStore>(
      (Ref ref) => CollectionStore(ref.watch(databaseProvider)),
    );

final Provider<CollectionRepository> collectionRepositoryProvider =
    Provider<CollectionRepository>(
      (Ref ref) => CollectionRepository(
        database: ref.watch(databaseProvider),
        store: ref.watch(collectionStoreProvider),
        queue: ref.watch(pendingWriteStoreProvider),
        householdId: ref.watch(currentHouseholdIdProvider),
        userId: ref.watch(currentUserIdProvider),
      ),
    );

/// Foods this person keeps to hand (review N13).
///
/// Its own store and repository rather than a flag on [foodRepositoryProvider]
/// because a pin is personal and a food is the household's. N13 asks for
/// pinned foods and household ingredient defaults to stay apart; two scopes
/// sharing one repository is how they would quietly converge.
final Provider<PinnedFoodStore> pinnedFoodStoreProvider =
    Provider<PinnedFoodStore>(
      (Ref ref) => PinnedFoodStore(ref.watch(databaseProvider)),
    );

final Provider<PinnedFoodRepository> pinnedFoodRepositoryProvider =
    Provider<PinnedFoodRepository>(
      (Ref ref) => PinnedFoodRepository(
        database: ref.watch(databaseProvider),
        store: ref.watch(pinnedFoodStoreProvider),
        queue: ref.watch(pendingWriteStoreProvider),
        userId: ref.watch(currentUserIdProvider),
      ),
    );

/// This person's pinned foods, in their order. Personal — never the
/// household's.
final StreamProvider<List<PinnedFood>> pinnedFoodsProvider =
    StreamProvider<List<PinnedFood>>(
      (Ref ref) => ref.watch(pinnedFoodRepositoryProvider).watchPins(),
    );

/// The recipes this user has hearted. Personal — never the household's.
final StreamProvider<Set<String>> favoriteRecipeIdsProvider =
    StreamProvider<Set<String>>(
      (Ref ref) => ref.watch(collectionRepositoryProvider).watchFavoriteIds(),
    );

/// The household's cookbooks, each with the recipes in it.
final StreamProvider<List<CollectionSummary>> collectionsProvider =
    StreamProvider<List<CollectionSummary>>(
      (Ref ref) => ref.watch(collectionRepositoryProvider).watchCollections(),
    );

/// Which collections each recipe belongs to, for filtering in one pass.
final StreamProvider<Map<String, Set<String>>> recipeCollectionsProvider =
    StreamProvider<Map<String, Set<String>>>(
      (Ref ref) => ref.watch(collectionRepositoryProvider).watchMembership(),
    );

/// The food library's search text, filter chips, and sort.
///
/// A provider for the same reason as the recipe one below: opening a food and
/// coming back should not silently reset what you were looking at.
final NotifierProvider<FoodFilterController, FoodFilter> foodFilterProvider =
    NotifierProvider<FoodFilterController, FoodFilter>(
      FoodFilterController.new,
    );

class FoodFilterController extends Notifier<FoodFilter> {
  @override
  FoodFilter build() => FoodFilter.none;

  void search(String text) => state = state.copyWith(text: text);
  void toggleSource(FoodSource source) => state = state.toggleSource(source);
  void toggleStoreTag(String tag) => state = state.toggleStoreTag(tag);
  void toggleNeedsAttention() =>
      state = state.copyWith(needsAttention: !state.needsAttention);
  void toggleHasBarcode() =>
      state = state.copyWith(hasBarcode: !state.hasBarcode);
  void toggleDefaults() => state = state.copyWith(isDefault: !state.isDefault);
  void setSort(FoodSort sort) => state = state.copyWith(sort: sort);

  /// Keeps the typed text and the sort, for the same reasons as the recipe
  /// library: the search box is a separate control, and the sort hides
  /// nothing so clearing filters must not reorder the list.
  void clearChips() => state = FoodFilter(text: state.text, sort: state.sort);
}

/// The food library as the screen shows it: filtered and sorted.
final Provider<AsyncValue<List<Food>>> filteredFoodsProvider =
    Provider<AsyncValue<List<Food>>>((Ref ref) {
      final AsyncValue<List<Food>> library = ref.watch(foodLibraryProvider);
      final FoodFilter filter = ref.watch(foodFilterProvider);
      return library.whenData(
        (List<Food> foods) => FoodSearch.apply(foods, filter),
      );
    });

/// The library's live search text and filter chips.
///
/// Held in a provider rather than the screen's state so it survives navigating
/// into a recipe and back — losing your filters every time you look at
/// something is the kind of small tax that stops a library being browsed.
final NotifierProvider<RecipeFilterController, RecipeFilter>
recipeFilterProvider = NotifierProvider<RecipeFilterController, RecipeFilter>(
  RecipeFilterController.new,
);

class RecipeFilterController extends Notifier<RecipeFilter> {
  @override
  RecipeFilter build() => RecipeFilter.none;

  void search(String text) => state = state.copyWith(text: text);
  void toggleFavoritesOnly() =>
      state = state.copyWith(favoritesOnly: !state.favoritesOnly);

  /// Sets the favourites narrowing outright.
  ///
  /// The library's All / Favourites tabs are two states of one control, not
  /// one control tapped twice: pressing the tab you are already on has to
  /// leave you where you are. A toggle there would make "All" mean
  /// "favourites" on every second press.
  void setFavoritesOnly(bool value) =>
      state = state.copyWith(favoritesOnly: value);

  /// Which half of the library is shown — set, never toggled, for the same
  /// reason [setFavoritesOnly] is: pressing the scope you are already on has
  /// to leave you where you are.
  void chooseScope(RecipeScope value) => state = state.copyWith(scope: value);
  void toggleTag(String tag) => state = state.toggleTag(tag);
  void toggleCuisine(String cuisine) => state = state.toggleCuisine(cuisine);
  void toggleCollection(String id) => state = state.toggleCollection(id);

  /// Null clears the chip — it is a single-choice dimension, so choosing the
  /// lit value again turns it off.
  void setMaxTotalTime(Duration? value) => state = value == null
      ? state.copyWith(clearMaxTotalTime: true)
      : state.copyWith(maxTotalTime: value);

  void setMaxKcal(double? value) => state = value == null
      ? state.copyWith(clearMaxKcal: true)
      : state.copyWith(maxKcalPerServing: value);

  void setMinProtein(double? value) => state = value == null
      ? state.copyWith(clearMinProtein: true)
      : state.copyWith(minProteinPerServing: value);

  void setSort(RecipeSort sort) => state = state.copyWith(sort: sort);

  /// Clears the chips but keeps what was typed — they are separate controls,
  /// and wiping the search box out from under the cursor is startling.
  ///
  /// The sort is kept for the same reason: it hides nothing, so clearing
  /// filters has no business reordering the list under the user.
  void clearChips() => state = RecipeFilter(text: state.text, sort: state.sort);

  /// Clears the narrowings and leaves the rest.
  ///
  /// Sort survives because it hides nothing, and the scope because it is
  /// where you are rather than something you applied — being thrown back
  /// into homemade by a button labelled "Clear search and filters" would be
  /// the control doing something its words do not say.
  void clearAll() => state = RecipeFilter(sort: state.sort, scope: state.scope);
}

/// The library as the screen shows it: filtered, and favourites first.
final Provider<AsyncValue<List<Recipe>>> filteredRecipesProvider =
    Provider<AsyncValue<List<Recipe>>>((Ref ref) {
      final AsyncValue<List<Recipe>> library = ref.watch(recipeLibraryProvider);
      final RecipeFilter filter = ref.watch(recipeFilterProvider);
      final Set<String> favorites =
          ref.watch(favoriteRecipeIdsProvider).value ?? const <String>{};
      final Map<String, Set<String>> membership =
          ref.watch(recipeCollectionsProvider).value ??
          const <String, Set<String>>{};
      final Map<String, Food> foods = <String, Food>{
        for (final Food food
            in ref.watch(foodLibraryProvider).value ?? <Food>[])
          food.id: food,
      };

      return library.whenData(
        (List<Recipe> recipes) => RecipeSearch.apply(
          recipes,
          filter,
          contextOf: (Recipe recipe) => RecipeContext(
            isFavorite: favorites.contains(recipe.id),
            collectionIds: membership[recipe.id] ?? const <String>{},
            perServing: _perServingIfComplete(recipe, foods),
          ),
        ),
      );
    });

/// Where each restaurant's menu came from (review N08).
final Provider<MenuImportRepository> menuImportRepositoryProvider =
    Provider<MenuImportRepository>(
      (Ref ref) => MenuImportRepository(
        database: ref.watch(databaseProvider),
        queue: ref.watch(pendingWriteStoreProvider),
        householdId: ref.watch(currentHouseholdIdProvider),
      ),
    );

/// Every menu's provenance, keyed by the normalised restaurant.
final StreamProvider<Map<String, MenuProvenance>> menuProvenanceProvider =
    StreamProvider<Map<String, MenuProvenance>>(
      (Ref ref) => ref
          .watch(menuImportRepositoryProvider)
          .watchAll()
          .map(
            (List<MenuProvenance> all) => <String, MenuProvenance>{
              for (final MenuProvenance one in all)
                normaliseKey(one.restaurant): one,
            },
          ),
    );

/// Merging two foods that are the same thing (review N05).
final Provider<FoodMergeRepository> foodMergeRepositoryProvider =
    Provider<FoodMergeRepository>(
      (Ref ref) => FoodMergeRepository(
        database: ref.watch(databaseProvider),
        foods: ref.watch(foodRepositoryProvider),
        recipes: ref.watch(recipeRepositoryProvider),
        matches: ref.watch(ingredientMatchRepositoryProvider),
        plan: ref.watch(planRepositoryProvider),
        shopping: ref.watch(shoppingRepositoryProvider),
        queue: ref.watch(pendingWriteStoreProvider),
      ),
    );

/// Foods that look like the same thing, for the merge screen.
///
/// The same test the duplicate warning uses, so what the screen offers and
/// what the editor warns about cannot come to disagree.
final Provider<AsyncValue<List<List<Food>>>> duplicateFoodsProvider =
    Provider<AsyncValue<List<List<Food>>>>(
      (Ref ref) => ref
          .watch(foodLibraryProvider)
          .whenData(
            (List<Food> foods) =>
                duplicateGroups(foods, normalise: normaliseKey),
          ),
    );

/// Everything in the library that is not finished (review N04).
///
/// Both libraries at once, because the two halves answer each other: a recipe
/// line that cannot be counted is usually a food that has not been matched,
/// and a food that cannot be logged is usually why.
final Provider<AsyncValue<RepairQueue>> repairQueueProvider =
    Provider<AsyncValue<RepairQueue>>((Ref ref) {
      final AsyncValue<List<Recipe>> recipes = ref.watch(recipeLibraryProvider);
      final AsyncValue<List<Food>> foods = ref.watch(foodLibraryProvider);

      // Both or neither: a queue built while the foods are still loading
      // would report every matched line as unmatched, which is the one thing
      // a repair list must never do.
      //
      // An error travels rather than being read as "not yet". The screen
      // draws `loading` as a spinner with no words, so a food store that
      // threw — a corrupt row, a migration that did not land — would have
      // spun there until the app was killed, saying nothing.
      return switch ((recipes, foods)) {
        (
          AsyncError<List<Recipe>>(
            :final Object error,
            :final StackTrace stackTrace,
          ),
          _,
        ) =>
          AsyncValue<RepairQueue>.error(error, stackTrace),
        (
          _,
          AsyncError<List<Food>>(
            :final Object error,
            :final StackTrace stackTrace,
          ),
        ) =>
          AsyncValue<RepairQueue>.error(error, stackTrace),
        (
          AsyncData<List<Recipe>>(value: final List<Recipe> all),
          AsyncData<List<Food>>(value: final List<Food> library),
        ) =>
          AsyncValue<RepairQueue>.data(
            RepairQueue.build(
              recipes: all,
              foods: <String, Food>{for (final Food f in library) f.id: f},
            ),
          ),
        _ => const AsyncValue<RepairQueue>.loading(),
      };
    });

/// A recipe's per-serving macros, but only when every ingredient counted.
///
/// A recipe with unmatched ingredients has a number that is missing part of
/// itself. Filtering "under 600 kcal" on that would hand back a 900 kcal dish
/// because half of it was invisible — so an incomplete recipe reports no
/// macros at all and the macro chips exclude it (spec §5.3's flag-don't-guess).
Macros? _perServingIfComplete(Recipe recipe, Map<String, Food> foods) {
  if (recipe.allIngredients.isEmpty) return null;
  final RecipeMacros macros = MacroCalculator.forRecipe(recipe, foods: foods);
  return macros.isIncomplete ? null : macros.perServing;
}

// ── Cook-along (spec §5.2) ───────────────────────────────────────────────────

/// Keeps the screen awake while cooking.
///
/// A provider so a widget test can swap in the no-op and exercise cook mode
/// without a platform channel.
final Provider<ScreenKeeper> screenKeeperProvider = Provider<ScreenKeeper>(
  (Ref ref) => PlatformScreenKeeper(),
);

/// Cook-timer alerts that outlive the app being backgrounded.
final Provider<TimerAlerts> timerAlertsProvider = Provider<TimerAlerts>(
  (Ref ref) => PlatformTimerAlerts(),
);

final Provider<CookTimerStore> cookTimerStoreProvider =
    Provider<CookTimerStore>(
      (Ref ref) => CookTimerStore(ref.watch(databaseProvider)),
    );

/// Running cook timers, app-wide and persisted — see [CookTimersNotifier] for
/// why they do not live in the cook-along screen.
final AsyncNotifierProvider<CookTimersNotifier, List<CookTimer>>
cookTimersProvider = AsyncNotifierProvider<CookTimersNotifier, List<CookTimer>>(
  CookTimersNotifier.new,
);

final Provider<PreferenceStore> preferenceStoreProvider =
    Provider<PreferenceStore>(
      (Ref ref) => PreferenceStore(ref.watch(databaseProvider)),
    );

/// This installation's Home Assistant connection (spec §11).
///
/// One per Hearth user, household and connection id. The scope is what makes
/// signing in as somebody else, or changing household, reach a different
/// credential rather than inheriting one — §5.2 of the Home Assistant handoff
/// requires exactly that, and a provider that ignored the identity would
/// quietly hand one person's house to another.
///
/// The connection id is fixed for now because §2 allows one connection per
/// active user and household on an installation. It is a field rather than a
/// constant inside the key so that replacing a token can write the new one
/// under a new id and keep the old until the new one proves itself.
final Provider<HaCredentialScope> haScopeProvider = Provider<HaCredentialScope>(
  (Ref ref) => HaCredentialScope(
    userId: ref.watch(currentUserIdProvider),
    householdId: ref.watch(currentHouseholdIdProvider),
    connectionId: 'primary',
  ),
);

/// Reading and writing that connection.
///
/// Nothing above this ever holds the token: the repository proves an address
/// and a token, stores them, and opens connections from what it stored. There
/// is deliberately no way to read the credential back out.
final Provider<HaRepository> haRepositoryProvider = Provider<HaRepository>(
  (Ref ref) => HaRepository(
    preferences: ref.watch(preferenceStoreProvider),
    credentials: HaCredentialStore(),
    scope: ref.watch(haScopeProvider),
  ),
);

/// Whether this installation has a Home Assistant to talk to.
///
/// Watched by the House section so the Devices tab can say "connect" rather
/// than drawing an empty dashboard somebody cannot explain.
final FutureProvider<bool> haConfiguredProvider = FutureProvider<bool>(
  (Ref ref) => ref.watch(haRepositoryProvider).isConfigured,
);

/// Whether cook-along shows every step at once.
///
/// Remembered across launches: a cook who prefers the whole list should not
/// have to say so every time they open a recipe.
final AsyncNotifierProvider<CookStepViewNotifier, bool>
cookShowAllStepsProvider = AsyncNotifierProvider<CookStepViewNotifier, bool>(
  CookStepViewNotifier.new,
);

class CookStepViewNotifier extends AsyncNotifier<bool> {
  PreferenceStore get _store => ref.read(preferenceStoreProvider);

  @override
  Future<bool> build() => _store.readFlag(PreferenceStore.cookShowAllSteps);

  Future<void> toggle() async {
    final bool wanted = !(state.value ?? false);
    state = AsyncValue<bool>.data(wanted);
    await _store.writeFlag(PreferenceStore.cookShowAllSteps, value: wanted);
  }
}

/// Whether the getting-started card is still worth showing (review N19).
///
/// A card, not a questionnaire: nothing in it is required, and the app logs
/// a meal without any of it. §12 keeps targets and the food profile
/// optional, and this must not quietly turn either into a step.
final AsyncNotifierProvider<GettingStartedNotifier, bool>
gettingStartedProvider = AsyncNotifierProvider<GettingStartedNotifier, bool>(
  GettingStartedNotifier.new,
);

class GettingStartedNotifier extends AsyncNotifier<bool> {
  PreferenceStore get _store => ref.read(preferenceStoreProvider);

  /// True while the card should show.
  @override
  Future<bool> build() async =>
      !await _store.readFlag(PreferenceStore.gettingStartedDismissed);

  Future<void> dismiss() async {
    state = const AsyncValue<bool>.data(false);
    await _store.writeFlag(
      PreferenceStore.gettingStartedDismissed,
      value: true,
    );
  }
}

/// Light, dark, or whatever the device is doing (spec §6.1).
///
/// Device-local, like every other preference in this store: a theme is a
/// statement about the screen in front of you, and pushing it to a partner
/// would change their app for a reason they could not see.
final AsyncNotifierProvider<ThemeChoiceNotifier, ThemeChoice>
themeChoiceProvider = AsyncNotifierProvider<ThemeChoiceNotifier, ThemeChoice>(
  ThemeChoiceNotifier.new,
);

/// The theme already read off the device before the first frame, by
/// `bootstrap`.
///
/// Null in anything that did not come through `main` — widget tests, mostly —
/// where the notifier reads it itself and the first frame or two follow the
/// device instead.
final Provider<ThemeChoice?> launchThemeChoiceProvider = Provider<ThemeChoice?>(
  (Ref ref) => null,
);

/// The destination last open in each section, so leaving and coming back
/// lands where you were (spec §6.2, U08).
///
/// Session-only and deliberately not stored: where you were three days ago is
/// not where you want to be on a cold start, and the launch choice is what
/// answers that question. Cleared when the account changes, because which
/// screen someone was reading is theirs.
final NotifierProvider<LastDestination, Map<String, String>>
lastDestinationProvider =
    NotifierProvider<LastDestination, Map<String, String>>(LastDestination.new);

class LastDestination extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() {
    // A different account is a different set of screens. Watched rather than
    // read so that signing in clears what the last person was looking at.
    ref.watch(currentUserIdProvider);
    return const <String, String>{};
  }

  void remember({required String section, required String path}) {
    if (state[section] == path) return;
    state = <String, String>{...state, section: path};
  }

  /// Where to go for [section], or its first destination if nowhere yet.
  String pathFor(BuiltSection section) => state[section.id] ?? section.path;
}

/// Whether the day's summary is showing its rings and bars (spec §5.6).
///
/// Compact by default. The rings are the better picture of a day and the
/// worse first screen: at ordinary text they push the first meal below the
/// fold, and the meals are what the day is for.
final AsyncNotifierProvider<DaySummaryExpanded, bool>
daySummaryExpandedProvider = AsyncNotifierProvider<DaySummaryExpanded, bool>(
  DaySummaryExpanded.new,
);

/// The summary layout already read off the device before the first frame, by
/// `bootstrap`.
///
/// Null in anything that did not come through `main` — widget tests, mostly —
/// where the notifier reads it itself and the first frame or two follow the
/// device instead.
final Provider<bool?> bootDaySummaryExpandedProvider = Provider<bool?>(
  (Ref ref) => null,
);

class DaySummaryExpanded extends AsyncNotifier<bool> {
  PreferenceStore get _store => ref.read(preferenceStoreProvider);

  @override
  FutureOr<bool> build() {
    // Synchronously when the app came through main(). A value that arrives a
    // frame later is about 170 points of layout jumping under the thumb of
    // somebody who opened the app to log a meal.
    final bool? atLaunch = ref.read(bootDaySummaryExpandedProvider);
    if (atLaunch != null) return atLaunch;
    return _store.readFlag(PreferenceStore.daySummaryExpanded);
  }

  /// Changes the layout, and rethrows if the change could not be stored.
  ///
  /// Taken back on failure rather than left optimistic — the same reasoning
  /// as the theme two providers up: a write that failed and was never undone
  /// leaves the card expanded now and compact at the next launch, with
  /// nothing ever said about why.
  Future<void> set({required bool expanded}) async {
    final AsyncValue<bool> previous = state;
    state = AsyncValue<bool>.data(expanded);
    try {
      await _store.writeFlag(
        PreferenceStore.daySummaryExpanded,
        value: expanded,
      );
    } on Object {
      state = previous;
      rethrow;
    }
  }
}

class ThemeChoiceNotifier extends AsyncNotifier<ThemeChoice> {
  PreferenceStore get _store => ref.read(preferenceStoreProvider);

  @override
  FutureOr<ThemeChoice> build() {
    // Synchronously when the app came through main(), because the answer was
    // read before anything was painted. Reading it here instead costs a Drift
    // open and a query, and until those returned the app painted
    // ThemeMode.system — a light flash on every cold start for anyone who had
    // asked for dark.
    final ThemeChoice? atLaunch = ref.read(launchThemeChoiceProvider);
    if (atLaunch != null) return atLaunch;
    return _store.read(PreferenceStore.themeChoice).then(ThemeChoice.parse);
  }

  /// Changes the theme, and rethrows if the change could not be stored.
  ///
  /// The caller is expected to await it and say so. An optimistic write that
  /// failed and was never taken back is the worst of both: the app stays dark
  /// until the next launch and is quietly light after it, with nothing ever
  /// said about why.
  Future<void> choose(ThemeChoice choice) async {
    // Repaint first, write second. Recolouring the whole app is the entire
    // point of the tap, and it has no business waiting on a disk write.
    final ThemeChoice previous = state.value ?? ThemeChoice.system;
    state = AsyncValue<ThemeChoice>.data(choice);
    try {
      await _store.write(PreferenceStore.themeChoice, choice.stored);
    } on Object {
      // Back to what is actually on the device, so what is on screen and what
      // the next launch will do are the same thing again.
      state = AsyncValue<ThemeChoice>.data(previous);
      rethrow;
    }
  }
}

/// Which screen Hearth opens on (spec §6.2).
///
/// Device-local, like the theme and for a sharper reason: one person choosing
/// to land in Nutrition must not decide where their partner's app opens.
final AsyncNotifierProvider<LaunchTargetNotifier, LaunchTarget>
launchTargetProvider =
    AsyncNotifierProvider<LaunchTargetNotifier, LaunchTarget>(
      LaunchTargetNotifier.new,
    );

/// The launch target already read off the device before the first frame, by
/// `bootstrap`.
///
/// Null in anything that did not come through `main` — the router falls back to
/// the home screen, and widget tests say what they want explicitly.
final Provider<LaunchTarget?> bootLaunchTargetProvider =
    Provider<LaunchTarget?>((Ref ref) => null);

class LaunchTargetNotifier extends AsyncNotifier<LaunchTarget> {
  PreferenceStore get _store => ref.read(preferenceStoreProvider);

  @override
  FutureOr<LaunchTarget> build() {
    // Synchronously when the app came through main(). The router is built with
    // a starting route, so a value that arrives a frame later is not a flash of
    // the wrong colour — it is a flash of the wrong screen.
    final LaunchTarget? atLaunch = ref.read(bootLaunchTargetProvider);
    if (atLaunch != null) return atLaunch;
    return _store.read(PreferenceStore.launchTarget).then(LaunchTarget.parse);
  }

  /// Changes where the app opens, and rethrows if the change could not be
  /// stored.
  ///
  /// Nothing on screen moves when this is chosen — the whole of it happens on
  /// the next launch — so unlike the theme there is no repaint worth being
  /// optimistic for. The tick still moves first, because a settings row that
  /// waits on sqlite before acknowledging a tap reads as broken.
  Future<void> choose(LaunchTarget target) async {
    final LaunchTarget previous = state.value ?? LaunchTarget.home;
    state = AsyncValue<LaunchTarget>.data(target);
    try {
      await _store.write(PreferenceStore.launchTarget, target.stored);
    } on Object {
      // Back to what is actually on the device, so the tick and the next
      // launch agree again.
      state = AsyncValue<LaunchTarget>.data(previous);
      rethrow;
    }
  }
}

final Provider<CookSessionStore> cookSessionStoreProvider =
    Provider<CookSessionStore>(
      (Ref ref) => CookSessionStore(ref.watch(databaseProvider)),
    );

// ── Taking your data with you (spec §7.4) ────────────────────────────────────

/// When this device and the server were last in step (handoff §12.3).
///
/// Re-read whenever the sync status changes, which is what makes it move
/// without a timer: a pass that finishes writes the fact, and finishing is
/// itself a status change.
final FutureProvider<DateTime?> lastFullSyncProvider =
    FutureProvider<DateTime?>((Ref ref) {
      ref.watch(syncControllerProvider);
      return ref.watch(syncCheckpointsProvider).lastFullPass();
    });

/// Work in progress in an editor, kept across an interruption (review N01).
///
/// Scoped to whoever is signed in, so a sign-out and a sign-in does not offer
/// one person the other's half-written recipe.
final Provider<EditorDraftStore> editorDraftStoreProvider =
    Provider<EditorDraftStore>(
      (Ref ref) => EditorDraftStore(
        ref.watch(databaseProvider),
        userId: ref.watch(currentUserIdProvider),
      ),
    );

final Provider<DataExport> dataExportProvider = Provider<DataExport>(
  (Ref ref) => DataExport(
    database: ref.watch(databaseProvider),
    recipes: RecipeStore(ref.watch(databaseProvider)),
    foods: FoodStore(ref.watch(databaseProvider)),
  ),
);

/// Handing the file to the OS, behind an interface so a widget test can watch
/// it happen without a share sheet (rule 7).
final Provider<FileShare> fileShareProvider = Provider<FileShare>(
  (Ref ref) => const SharePlusFileShare(),
);

final Provider<FoodDataArchive> foodDataArchiveProvider =
    Provider<FoodDataArchive>(
      (Ref ref) => FoodDataArchive(
        dataExport: ref.watch(dataExportProvider),
        photos: StoredArchivePhotoReader(
          database: ref.watch(databaseProvider),
          photos: ref.watch(recipePhotoStoreProvider),
          storage: ref.watch(photoStorageProvider),
        ),
      ),
    );

final Provider<ArchiveFileShare> archiveFileShareProvider =
    Provider<ArchiveFileShare>((Ref ref) => const SharePlusFileShare());

// ── Recipe photos (spec §5.2) ────────────────────────────────────────────────

final Provider<PhotoPicker> photoPickerProvider = Provider<PhotoPicker>(
  (Ref ref) => ImagePickerPhotos(),
);

/// Turning a PDF's pages into pictures, for reading a menu off one (§5.2).
final Provider<PdfPages> pdfPagesProvider = Provider<PdfPages>(
  (Ref ref) => const PdfxPages(),
);

final Provider<RecipePhotoStore> recipePhotoStoreProvider =
    Provider<RecipePhotoStore>(
      (Ref ref) => RecipePhotoStore(
        ref.watch(databaseProvider),
        directory: getApplicationSupportDirectory,
      ),
    );

/// Every recipe's photo file name, so the library can show thumbnails without
/// a query per card.
final StreamProvider<Map<String, String>> recipePhotoNamesProvider =
    StreamProvider<Map<String, String>>(
      (Ref ref) => ref.watch(recipePhotoStoreProvider).watchAll(),
    );

/// Photos in the household's bucket (spec §5.2, rule 7).
///
/// Null when there is no backend, matching every other remote provider — and
/// the honest state of a build with none configured.
final Provider<PhotoStorage?> photoStorageProvider = Provider<PhotoStorage?>(
  (Ref ref) => ref.watch(supabaseReadyProvider)
      ? SupabasePhotoStorage(Supabase.instance.client)
      : null,
);

/// The photo half of a sync pass. Null for the same reason as above.
final Provider<PhotoSync?> photoSyncProvider = Provider<PhotoSync?>((Ref ref) {
  final PhotoStorage? storage = ref.watch(photoStorageProvider);
  if (storage == null) return null;
  return PhotoSync(
    database: ref.watch(databaseProvider),
    photos: ref.watch(recipePhotoStoreProvider),
    recipes: ref.watch(recipeRepositoryProvider),
    storage: storage,
  );
});

/// How much photo work is waiting, so adding one nudges a sync.
///
/// A Drift stream, like [pendingWriteCountProvider], and under the same
/// standing warning: nothing may invalidate it by hand.
final StreamProvider<int> pendingPhotoWorkProvider = StreamProvider<int>(
  (Ref ref) => ref.watch(recipePhotoStoreProvider).watchPendingWork(),
);

/// What a photo's sharing state is, for the one recipe on screen.
///
/// Watched rather than read: an upload finishing should update the line
/// without the user touching anything.
final recipePhotoRowProvider = StreamProvider.family<RecipePhotoRow?, String>(
  (Ref ref, String recipeId) =>
      ref.watch(recipePhotoStoreProvider).watchRow(recipeId),
);

/// The directory photos are resolved against.
final FutureProvider<Directory> recipePhotoDirectoryProvider =
    FutureProvider<Directory>(
      (Ref ref) => ref.watch(recipePhotoStoreProvider).photosDirectory(),
    );

// ── Accounts (spec §5.1, §8.3) ───────────────────────────────────────────────

/// Whether this build came up with a Supabase connection.
///
/// Overridden at startup by [bootstrap]. False in tests and in any build with
/// no `config/local.json`, which is a supported way to run — offline, alone.
final Provider<bool> supabaseReadyProvider = Provider<bool>((Ref ref) => false);

/// Whether a recovery link has opened a session that has not set a password
/// yet (spec §8.3).
///
/// Its own provider so the gate in `main.dart` and the screen that clears it
/// are looking at one fact rather than two copies of it.
final Provider<PasswordRecovery> passwordRecoveryProvider =
    Provider<PasswordRecovery>((Ref ref) {
      final PasswordRecovery recovery = PasswordRecovery();
      ref.onDispose(recovery.dispose);
      return recovery;
    });

/// Whether recovery is pending, as a stream the gate can rebuild on.
final StreamProvider<bool> passwordRecoveryPendingProvider =
    StreamProvider<bool>((Ref ref) {
      final PasswordRecovery recovery = ref.watch(passwordRecoveryProvider);
      // Subscribed *before* the current value is read, which is the whole
      // shape of this. An async generator that yielded `isPending` and then
      // subscribed leaves a gap: the stream is a broadcast one, so an event
      // arriving in that gap goes to nobody, and the value already read was
      // the one from before it. A recovery link handled during startup is
      // exactly when that gap is open, and the cost of losing it is the gate
      // never closing — the meal plan, on a session minted by an email.
      final StreamController<bool> pending = StreamController<bool>();
      final StreamSubscription<bool> sub = recovery.watch().listen(pending.add);
      pending.add(recovery.isPending);
      ref.onDispose(() {
        unawaited(sub.cancel());
        unawaited(pending.close());
      });
      return pending.stream;
    });

/// Where a recovery link should land.
///
/// Empty is the shipped default and means the project's own page: a
/// `redirectTo` the Supabase dashboard has not been told to allow produces a
/// link that looks right and goes nowhere, which is worse than one that
/// plainly goes elsewhere. Setting it is two changes that have to happen
/// together — this value, and the allow-list entry — and
/// `docs/SUPABASE_SETUP.md` says so.
const String recoveryRedirect = String.fromEnvironment(
  'SUPABASE_RECOVERY_REDIRECT',
);

final Provider<AuthGateway> authGatewayProvider = Provider<AuthGateway>((
  Ref ref,
) {
  if (!ref.watch(supabaseReadyProvider)) return LocalAuthGateway();
  final SupabaseAuthGateway gateway = SupabaseAuthGateway(
    Supabase.instance.client,
    // Lets a cold start with no signal get in on a session that is already in
    // the Keychain (spec §5.1's offline-first promise).
    cache: AccountCache(ref.watch(preferenceStoreProvider)),
    recovery: ref.watch(passwordRecoveryProvider),
    recoveryRedirect: recoveryRedirect.isEmpty ? null : recoveryRedirect,
  );
  ref.onDispose(gateway.dispose);
  return gateway;
});

/// The signed-in account, or null when nobody is.
final StreamProvider<HearthAccount?> accountProvider =
    StreamProvider<HearthAccount?>(
      (Ref ref) => ref.watch(authGatewayProvider).watchAccount(),
    );

// ── Sync (spec §7.1) ─────────────────────────────────────────────────────────

final Provider<RemoteGateway?> remoteGatewayProvider = Provider<RemoteGateway?>(
  (Ref ref) => ref.watch(supabaseReadyProvider)
      ? SupabaseRemoteGateway(Supabase.instance.client)
      : null,
);

final Provider<SyncEngine> syncEngineProvider = Provider<SyncEngine>((Ref ref) {
  final RemoteGateway? gateway = ref.watch(remoteGatewayProvider);
  if (gateway == null) {
    throw StateError('Sync needs a configured Supabase connection.');
  }
  return SyncEngine(
    queue: ref.watch(pendingWriteStoreProvider),
    gateway: gateway,
  );
});

/// How many writes are waiting to go up. Also the signal that something was
/// written locally, which is one of the things that triggers a sync.
final StreamProvider<int> pendingWriteCountProvider = StreamProvider<int>(
  (Ref ref) => ref.watch(pendingWriteStoreProvider).watchCount(),
);

final NotifierProvider<SyncController, SyncStatus> syncControllerProvider =
    NotifierProvider<SyncController, SyncStatus>(SyncController.new);

/// Whose data a sync pass is for, read fresh on every use.
///
/// `ref.read` rather than `ref.watch` at the call site: a pass in flight has
/// to be able to notice that this changed underneath it, which it cannot do
/// if the value was captured when the sync object was built.
final Provider<SyncScope> syncScopeProvider = Provider<SyncScope>(
  (Ref ref) => SyncScope(
    userId: ref.watch(currentUserIdProvider),
    householdId: ref.watch(currentHouseholdIdProvider),
  ),
);

/// The checkpoint store, for the one caller outside sync that needs it: an
/// explicit sign-out, which forgets them all.
final Provider<SyncCheckpoints> syncCheckpointsProvider =
    Provider<SyncCheckpoints>(
      (Ref ref) => SyncCheckpoints(
        preferences: ref.watch(preferenceStoreProvider),
        scope: () => ref.read(syncScopeProvider),
      ),
    );

final Provider<LibrarySync> librarySyncProvider = Provider<LibrarySync>(
  (Ref ref) => LibrarySync(
    engine: ref.watch(syncEngineProvider),
    recipes: ref.watch(recipeStoreProvider),
    foods: ref.watch(foodStoreProvider),
    queue: ref.watch(pendingWriteStoreProvider),
    preferences: ref.watch(preferenceStoreProvider),
    scope: () => ref.read(syncScopeProvider),
  ),
);

final Provider<RemoteRows> remoteRowsProvider = Provider<RemoteRows>(
  (Ref ref) => RemoteRows(ref.watch(databaseProvider)),
);

final Provider<RecordSync> recordSyncProvider = Provider<RecordSync>(
  (Ref ref) => RecordSync(
    engine: ref.watch(syncEngineProvider),
    rows: ref.watch(remoteRowsProvider),
    queue: ref.watch(pendingWriteStoreProvider),
    preferences: ref.watch(preferenceStoreProvider),
    scope: () => ref.read(syncScopeProvider),
  ),
);

// ── Food lookup (spec §5.5) ──────────────────────────────────────────────────

/// The lookup chain, in the order §5.5 sets: the household's own library
/// first, then Open Food Facts, then USDA.
///
/// External sources are only in the chain when there is a backend to reach.
/// An unconfigured build still looks things up — it just finds only what the
/// household already knows, which is the honest answer offline.
/// Whether a camera is available to scan with.
///
/// Windows has none that mobile_scanner speaks to, and asking for one produces
/// a permission prompt that can never be satisfied. macOS is included because
/// the package ships a real implementation there and every Mac has a webcam —
/// which also makes the detector testable without a phone.
///
/// A provider rather than a bare platform check so a test can drive the
/// typed-barcode path — the whole flow apart from the detector itself —
/// without hardware.
final Provider<bool> cameraScanningAvailableProvider = Provider<bool>(
  (Ref ref) => switch (defaultTargetPlatform) {
    TargetPlatform.iOS ||
    TargetPlatform.android ||
    TargetPlatform.macOS => true,
    _ => false,
  },
);

/// Recipe import and generation (spec §5.3, §5.4).
///
/// Null when there is no backend to reach: the Claude API key lives in an Edge
/// Function, so an unconfigured build has no way to import or generate and the
/// screens say so rather than failing at the moment of use.
final Provider<RecipeAiSource?> recipeAiProvider = Provider<RecipeAiSource?>(
  (Ref ref) => ref.watch(supabaseReadyProvider)
      ? EdgeFunctionRecipeAi(Supabase.instance.client)
      : null,
);

/// A model's opinion about one ingredient's weight (spec §5.3, packet §5).
///
/// Nullable like every other AI source here, and the button that uses it
/// hides itself when there is nothing to reach. This is the only AI path in
/// Hearth that a person has to ask for by name on each use — nothing calls it
/// from a search, a keystroke, opening a recipe, or a recalculation.
final Provider<AiMeasureSource?> aiMeasureProvider = Provider<AiMeasureSource?>(
  (Ref ref) => ref.watch(supabaseReadyProvider)
      ? EdgeFunctionAiMeasure(Supabase.instance.client)
      : null,
);

/// The household's thermostat (spec §11).
///
/// Null when there is no backend to reach: the Google client secret and the
/// household's refresh token both live server-side, so an unconfigured build
/// has no way to reach the house and the screen says so rather than drawing a
/// dial that cannot move.
final Provider<ThermostatGateway?> thermostatProvider =
    Provider<ThermostatGateway?>(
      (Ref ref) => ref.watch(supabaseReadyProvider)
          ? EdgeFunctionThermostat(Supabase.instance.client)
          : null,
    );

/// Reading a nutrition label off a photo (spec §5.5).
///
/// Nullable for the same reason as [recipeAiProvider], and the buttons that
/// use it hide themselves rather than failing on tap: offering a camera that
/// cannot lead anywhere is worse than not offering one.
final Provider<LabelReader?> labelReaderProvider = Provider<LabelReader?>(
  (Ref ref) => ref.watch(supabaseReadyProvider)
      ? EdgeFunctionLabelReader(Supabase.instance.client)
      : null,
);

/// Draws a recipe's little sketch icon (spec §5.2, §6.1).
///
/// Null without a backend, like the readers above — and unlike them, nothing
/// says so. An icon is decoration: a build that cannot draw one simply has
/// recipes without pictures, which is what every recipe starts as.
final Provider<RecipeIconSource?> recipeIconProvider =
    Provider<RecipeIconSource?>(
      (Ref ref) => ref.watch(supabaseReadyProvider)
          ? EdgeFunctionRecipeIcon(Supabase.instance.client)
          : null,
    );

/// Reads a restaurant's nutrition table off pictures of it (spec §5.2).
///
/// Null without a backend, the same way the label reader is: the screens that
/// offer it hide the button rather than failing on tap.
final Provider<MenuReader?> menuReaderProvider = Provider<MenuReader?>(
  (Ref ref) => ref.watch(supabaseReadyProvider)
      ? EdgeFunctionMenuReader(Supabase.instance.client)
      : null,
);

/// Where content shared from another app arrives (spec §5.3).
///
/// Only iOS has a share sheet Hearth is part of; everywhere else the honest
/// implementation is one that never emits, so nothing above has to ask which
/// platform it is on before listening.
final Provider<SharedContentSource> sharedContentSourceProvider =
    Provider<SharedContentSource>((Ref ref) {
      if (!PlatformSharedContent.isSupported) return const NoSharedContent();
      final PlatformSharedContent source = PlatformSharedContent();
      return source;
    });

/// Everything shared into Hearth, whether it arrived while the app was open
/// or was waiting on disk before it started.
///
/// The two cases are genuinely different — a share extension runs in its own
/// process and often while Hearth is not running at all — and neither is the
/// special one, so both come down the same stream.
final StreamProvider<SharedContent> sharedContentProvider =
    StreamProvider<SharedContent>((Ref ref) async* {
      final SharedContentSource source = ref.watch(sharedContentSourceProvider);
      if (await source.pending() case final SharedContent waiting) {
        yield waiting;
      }
      yield* source.incoming;
    });

final Provider<NutritionLookup> nutritionLookupProvider =
    Provider<NutritionLookup>((Ref ref) {
      final bool connected = ref.watch(supabaseReadyProvider);
      return NutritionLookup(<NutritionSource>[
        LibraryNutritionSource(
          store: ref.watch(foodStoreProvider),
          householdId: ref.watch(currentHouseholdIdProvider),
        ),
        OpenFoodFactsSource(),
        if (connected) UsdaNutritionSource(Supabase.instance.client),
      ]);
    });

/// Documented portions for a chosen USDA record, fetched once (packet §1b).
final Provider<UsdaPortionLookup> usdaPortionLookupProvider =
    Provider<UsdaPortionLookup>(
      (Ref ref) => UsdaPortionLookup(Supabase.instance.client),
    );

/// A published weight for a line nothing in the kitchen can answer.
///
/// Composed here rather than inside the screen because it needs both halves
/// of the catalogue — search to find the record, portions to ask what it
/// weighs — and neither is useful alone for this question.
final Provider<PublishedMeasureSource> publishedMeasureLookupProvider =
    Provider<PublishedMeasureSource>(
      (Ref ref) => PublishedMeasureLookup(
        catalogue: UsdaNutritionSource(Supabase.instance.client),
        portions: ref.watch(usdaPortionLookupProvider),
      ),
    );

/// The local half of recorded measurement decisions.
final Provider<MeasurementStore> measurementStoreProvider =
    Provider<MeasurementStore>(
      (Ref ref) => MeasurementStore(ref.watch(databaseProvider)),
    );

/// What one recipe still does not know the weight of (spec §5.2).
///
/// Keyed by recipe rather than built for the whole library, because this is
/// read when somebody opens a recipe and the household's rules have to be
/// fetched per matched food. The repair queue stays the library-wide view.
final measurementReviewProvider =
    FutureProvider.family<MeasurementReview, String>((
      Ref ref,
      String recipeId,
    ) async {
      final List<Recipe> recipes = await ref.watch(
        recipeLibraryProvider.future,
      );
      final Recipe? recipe = recipes
          .where((Recipe r) => r.id == recipeId)
          .firstOrNull;
      if (recipe == null) {
        return const MeasurementReview(rows: <MeasurementReviewRow>[]);
      }

      final List<Food> foods = await ref.watch(foodLibraryProvider.future);
      final String householdId = ref.watch(currentHouseholdIdProvider);
      final MeasurementStore store = ref.watch(measurementStoreProvider);

      final Map<String, MeasurementChoice> reviewed = await store.forRecipe(
        householdId: householdId,
        recipeId: recipeId,
      );

      // One lookup per distinct matched food, not per line: a recipe using
      // the same food twice asks the same question twice otherwise.
      final Set<String> matched = <String>{
        for (final RecipeIngredient line in recipe.allIngredients)
          if (line.foodId != null) line.foodId!,
      };
      final Map<String, List<PortionMeasure>> rules =
          <String, List<PortionMeasure>>{};
      for (final String foodId in matched) {
        final List<PortionMeasure> found = await store.householdRulesFor(
          householdId: householdId,
          foodId: foodId,
        );
        if (found.isNotEmpty) rules[foodId] = found;
      }

      return MeasurementReview.forRecipe(
        recipe: recipe,
        foods: <String, Food>{for (final Food f in foods) f.id: f},
        reviewed: reviewed,
        householdRules: rules,
      );
    });
