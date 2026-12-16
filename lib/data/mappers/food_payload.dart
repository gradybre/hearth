import '../../domain/models/food.dart';
import 'quantity_mapper.dart';
import 'stated_nutrients_codec.dart';

/// A food as the `upsert_food` RPC expects it, built without touching Flutter.
///
/// This lives apart from [FoodMapper] for one reason: that class reads and
/// writes drift rows, so it imports `hearth_database.dart`, which imports
/// `drift_flutter`. Anything that reaches it therefore needs a Flutter engine.
/// The seeder in `tool/` is a plain `dart run` entry point and has none — and
/// the one thing it must not do is write its own idea of the payload, because
/// a second shape that drifts from this one is how a column goes quietly
/// missing (the `is_default` lesson in `20260831120000_default_foods.sql`).
///
/// So the shape is built here, from pure domain types, and [FoodMapper]
/// delegates. One implementation, two callers, no drift between them.
abstract final class FoodPayload {
  static const Map<String, FoodSource> _sourceFromSql = <String, FoodSource>{
    'open_food_facts': FoodSource.openFoodFacts,
    'usda': FoodSource.usda,
    'manual': FoodSource.manual,
    'ai_estimate': FoodSource.aiEstimate,
    'restaurant': FoodSource.restaurant,
  };

  static String sourceToSql(FoodSource source) => switch (source) {
    FoodSource.openFoodFacts => 'open_food_facts',
    FoodSource.usda => 'usda',
    FoodSource.manual => 'manual',
    FoodSource.aiEstimate => 'ai_estimate',
    FoodSource.restaurant => 'restaurant',
  };

  static FoodSource sourceFromSql(String value) =>
      _sourceFromSql[value] ?? FoodSource.manual;

  /// The food as a sync payload, matching the shape the remote gateway writes
  /// across the two Supabase tables.
  static Map<String, Object?> build(Food food, {required DateTime updatedAt}) =>
      <String, Object?>{
        'id': food.id,
        'household_id': food.householdId,
        'name': food.name,
        'brand': food.brand,
        'store_tag': food.storeTag,
        'walmart_item_id': food.walmartItemId,
        'pack_canonical': food.packSize?.canonicalAmount,
        'pack_kind': food.packSize?.kind.name,
        'pack_unit': food.packSize?.preferredUnit?.id,
        'barcode': food.barcode,
        'external_ref': food.externalRef,
        'menu_group': food.menuGroup,
        'menu_order': food.menuOrder,
        'grams_per_millilitre': food.gramsPerMillilitre,
        'source': sourceToSql(food.source),
        'macros_overridden': food.macrosOverridden,
        'is_default': food.isDefault,
        'is_zero_calorie': food.isZeroCalorie,
        'is_modifier': food.isModifier,
        'is_deleted': food.isDeleted,
        // Both keys are always stated by this build, and the null matters: the
        // upsert function tells an omitted key (an older client saying nothing,
        // so leave the stored relationship alone) apart from an explicit null
        // (the user having removed it). Writing the key is how this build says
        // which of the two it means (spec R13).
        'mass_display_mode': food.massDisplayMode.toStorage(),
        // Stated for the same reason, and with the same meaning: an omitted
        // key is an older client with nothing to say, an explicit null is
        // somebody having cleared the preference (spec §4, contract 1).
        'preferred_serving_id': food.preferredServingId,
        // A record this build already knows the server would refuse is left out
        // rather than pushed. An absent key means 'nothing to say about this',
        // so the stored relationship is preserved server-side and the rest of
        // the food -- its name, its macros, its servings -- still syncs instead
        // of being retried to the attempt cap behind it. The malformed record
        // stays in the local column, which is what the editor offers for
        // correction (review B4, spec R10, R13).
        if (food.packageNutrition == null || food.packageNutrition!.isSendable)
          'package_nutrition': food.packageNutrition?.toJson(),
        'updated_at': updatedAt.toUtc().toIso8601String(),
        'serving_options': <Map<String, Object?>>[
          for (int i = 0; i < food.servingOptions.length; i++)
            <String, Object?>{
              'id': food.servingOptions[i].id,
              'food_id': food.id,
              'label': food.servingOptions[i].label,
              'amount_canonical': food.servingOptions[i].amount.canonicalAmount,
              'amount_kind': QuantityMapper.kindToSql(
                food.servingOptions[i].amount.kind,
              ),
              'amount_unit': food.servingOptions[i].amount.preferredUnit?.id,
              'kcal': food.servingOptions[i].macros.kcal,
              'protein_g': food.servingOptions[i].macros.proteinG,
              'carb_g': food.servingOptions[i].macros.carbG,
              'fat_g': food.servingOptions[i].macros.fatG,
              'fiber_g': food.servingOptions[i].macros.fiberG,
              'sodium_mg': food.servingOptions[i].macros.sodiumMg,
              'cholesterol_mg': food.servingOptions[i].macros.cholesterolMg,
              'sort_order': i,
              // Null here is "no record kept", which the server stores as
              // null and every build reads as all four stated. It is not the
              // empty string, which would claim the serving states none of
              // them (spec §4, contract 3).
              'stated_nutrients': encodeStatedNutrients(
                food.servingOptions[i].statedNutrients,
              ),
            },
        ],
      };
}
