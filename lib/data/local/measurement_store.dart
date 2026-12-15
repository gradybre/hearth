import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../domain/measurement/measurement_choice.dart';
import '../../domain/units/portion_measure.dart';
import '../mappers/measurement_mapper.dart';
import '../mappers/quantity_mapper.dart';
import 'hearth_database.dart';

/// Reviewed measurements, locally (spec §5.2).
///
/// Ids are **derived, never random**. Both phones in a household can answer
/// the same question independently — one of them measures the lettuce while
/// the other is offline — and two random ids would be two rows the unique
/// index then refuses on whichever device syncs second, permanently. Deriving
/// the id from the thing the uniqueness is *about* means both arrive at the
/// same row and the later write simply updates it. The remembered-match store
/// learned this first; this is the same lesson applied to the same shape of
/// problem.
class MeasurementStore {
  MeasurementStore(this._db);

  final HearthDatabase _db;

  /// The row id for one line of one recipe.
  static String idForLine({
    required String householdId,
    required String recipeId,
    required String ingredientId,
  }) => const Uuid().v5(
    Namespace.url.value,
    'hearth:measurement:line:$householdId:$recipeId:$ingredientId',
  );

  /// The row id for a household rule about a food in a form.
  ///
  /// Keyed on the form as well as the food, because "chopped" and "shredded"
  /// are two different answers that must be able to coexist — a household
  /// that measured both should not have the second quietly overwrite the
  /// first.
  static String idForHouseholdRule({
    required String householdId,
    required String foodId,
    required String? preparation,
    required EdibleBasis basis,
  }) => const Uuid().v5(
    Namespace.url.value,
    'hearth:measurement:household:$householdId:$foodId:'
    '${(preparation ?? '').trim().toLowerCase()}:${basis.name}',
  );

  /// Records a decision for one line, replacing any earlier one for it.
  Future<String> saveForLine({
    required String householdId,
    required String recipeId,
    required MeasurementChoice choice,
    required DateTime updatedAt,
  }) async {
    final String id = idForLine(
      householdId: householdId,
      recipeId: recipeId,
      ingredientId: choice.ingredientId,
    );
    await _upsert(
      id: id,
      householdId: householdId,
      recipeId: recipeId,
      ingredientId: choice.ingredientId,
      choice: choice,
      updatedAt: updatedAt,
    );
    return id;
  }

  /// Remembers a decision for the household, for this food in this form.
  ///
  /// Separate from [saveForLine] rather than a flag on it, because the opt-in
  /// is separate in the UI and must stay separate here: cancelling a review
  /// cannot be allowed to leave a household rule behind, and the surest way
  /// to guarantee that is for the two writes to be two calls.
  Future<String> rememberForHousehold({
    required String householdId,
    required MeasurementChoice choice,
    required DateTime updatedAt,
  }) async {
    final String id = idForHouseholdRule(
      householdId: householdId,
      foodId: choice.foodId,
      preparation: choice.measure.preparation,
      basis: choice.measure.basis,
    );
    await _upsert(
      id: id,
      householdId: householdId,
      recipeId: null,
      ingredientId: null,
      choice: choice,
      updatedAt: updatedAt,
    );
    return id;
  }

  /// Every reviewed decision for a recipe, by ingredient id.
  Future<Map<String, MeasurementChoice>> forRecipe({
    required String householdId,
    required String recipeId,
  }) async {
    final List<IngredientMeasurement> rows =
        await (_db.select(_db.ingredientMeasurements)..where(
              ($IngredientMeasurementsTable t) =>
                  t.householdId.equals(householdId) &
                  t.recipeId.equals(recipeId) &
                  t.isDeleted.equals(false),
            ))
            .get();

    final Map<String, MeasurementChoice> byLine = <String, MeasurementChoice>{};
    for (final IngredientMeasurement row in rows) {
      final String? ingredientId = row.ingredientId;
      if (ingredientId == null) continue;
      final MeasurementChoice? choice = _choiceFrom(row, ingredientId);
      if (choice != null) byLine[ingredientId] = choice;
    }
    return byLine;
  }

  /// What this household has remembered about [foodId].
  Future<List<PortionMeasure>> householdRulesFor({
    required String householdId,
    required String foodId,
  }) async {
    final List<IngredientMeasurement> rows =
        await (_db.select(_db.ingredientMeasurements)..where(
              ($IngredientMeasurementsTable t) =>
                  t.householdId.equals(householdId) &
                  t.foodId.equals(foodId) &
                  t.recipeId.isNull() &
                  t.isDeleted.equals(false),
            ))
            .get();

    return <PortionMeasure>[
      for (final IngredientMeasurement row in rows)
        if (_measureFrom(row) case final PortionMeasure measure) measure,
    ];
  }

  /// Forgets a measurement.
  ///
  /// Soft, never a physical delete: a forgetting has to be able to travel to
  /// the other phone, and an absence cannot (§7.2). Nothing about the recipes
  /// that used it changes — a past log keeps the figure it was saved with.
  Future<void> forget({required String id, required DateTime updatedAt}) async {
    await (_db.update(
      _db.ingredientMeasurements,
    )..where(($IngredientMeasurementsTable t) => t.id.equals(id))).write(
      IngredientMeasurementsCompanion(
        isDeleted: const Value<bool>(true),
        updatedAt: Value<DateTime>(updatedAt),
      ),
    );
  }

  Future<void> _upsert({
    required String id,
    required String householdId,
    required String? recipeId,
    required String? ingredientId,
    required MeasurementChoice choice,
    required DateTime updatedAt,
  }) async {
    final PortionMeasure measure = choice.measure;
    final IngredientMeasurementsCompanion row =
        IngredientMeasurementsCompanion.insert(
          id: id,
          householdId: householdId,
          recipeId: Value<String?>(recipeId),
          ingredientId: Value<String?>(ingredientId),
          foodId: choice.foodId,
          againstPreparation: Value<String?>(choice.againstPreparation),
          portionCanonical: measure.portion.canonicalAmount,
          portionKind: QuantityMapper.kindToSql(measure.portion.kind),
          portionUnit: Value<String?>(measure.portion.preferredUnit?.id),
          grams: measure.grams,
          preparation: Value<String?>(measure.preparation),
          basis: MeasurementMapper.basisToSql(measure.basis),
          sourceKind: MeasurementMapper.sourceKindToSql(measure.source.kind),
          sourceLocator: Value<String?>(measure.source.locator),
          sourceVersion: Value<String?>(measure.source.version),
          sourceDisplayName: Value<String?>(measure.source.displayName),
          isApproximate: Value<bool>(measure.isApproximate),
          reviewedAt: choice.reviewedAt,
          updatedAt: updatedAt,
        );

    await _db
        .into(_db.ingredientMeasurements)
        .insert(
          row,
          onConflict: DoUpdate(
            (_) => row.copyWith(isDeleted: const Value<bool>(false)),
            target: <Column<Object>>[_db.ingredientMeasurements.id],
          ),
        );
  }

  MeasurementChoice? _choiceFrom(
    IngredientMeasurement row,
    String ingredientId,
  ) {
    final PortionMeasure? measure = _measureFrom(row);
    if (measure == null) return null;
    return MeasurementChoice(
      ingredientId: ingredientId,
      foodId: row.foodId,
      measure: measure,
      reviewedAt: row.reviewedAt,
      scope: row.recipeId == null
          ? MeasurementScope.household
          : MeasurementScope.thisRecipe,
      againstPreparation: row.againstPreparation,
    );
  }

  PortionMeasure? _measureFrom(IngredientMeasurement row) =>
      MeasurementMapper.measureFromSql(
        portionCanonical: row.portionCanonical,
        portionKind: row.portionKind,
        portionUnit: row.portionUnit,
        grams: row.grams,
        preparation: row.preparation,
        basis: row.basis,
        sourceKind: row.sourceKind,
        sourceLocator: row.sourceLocator,
        sourceVersion: row.sourceVersion,
        sourceDisplayName: row.sourceDisplayName,
        isApproximate: row.isApproximate,
      );
}
