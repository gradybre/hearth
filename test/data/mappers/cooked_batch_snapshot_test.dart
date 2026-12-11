import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/mappers/plan_mapper.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/planning/cooked_batch.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/planning/nutrient_coverage.dart';

/// Review N12, against spec §4: the batch basis is frozen history. It travels
/// with the snapshot, a reader that cannot use it must not delete it, and
/// nothing invents a pot for a meal that was logged by servings.
void main() {
  final DateTime at = DateTime.utc(2026, 12, 11, 18, 30);
  final CookedBatch batch = CookedBatch.tryFrom(
    batchGrams: 1600,
    eatenGrams: 320,
    batchServings: 4,
  )!;

  MacroSnapshot snapshot({CookedBatch? cookedBatch}) => MacroSnapshot(
    macros: const Macros(kcal: 400, proteinG: 25, carbG: 30, fatG: 18),
    servings: 0.8,
    capturedAt: at,
    label: 'Chilli',
    cookedBatch: cookedBatch,
  );

  String stored(MacroSnapshot value) =>
      jsonEncode(PlanMapper.snapshotToJson(value));

  test('the pot travels with the snapshot', () {
    final MacroSnapshot read = PlanMapper.snapshotFromJson(
      stored(snapshot(cookedBatch: batch)),
    )!;

    expect(read.cookedBatch, batch);
    expect(read.cookedBatch!.batchGrams, 1600);
    expect(read.cookedBatch!.eatenGrams, 320);
    expect(
      read.cookedBatch!.batchServings,
      4,
      reason: 'The yield the count was derived through, frozen with it.',
    );
    expect(read.usableCookedBatch, isNotNull);
  });

  test('a meal logged by servings has no pot, and gains none', () {
    final MacroSnapshot read = PlanMapper.snapshotFromJson(stored(snapshot()))!;

    expect(read.cookedBatch, isNull);
    expect(
      jsonDecode(stored(snapshot())),
      isNot(contains('cooked_batch')),
      reason: 'Omitted entirely rather than written as null.',
    );
  });

  test('a snapshot frozen before this existed reads as no pot', () {
    final MacroSnapshot read = PlanMapper.snapshotFromJson(
      jsonEncode(<String, Object?>{
        'kcal': 400.0,
        'protein_g': 25.0,
        'carb_g': 30.0,
        'fat_g': 18.0,
        'servings': 0.8,
        'captured_at': at.toIso8601String(),
        'label': 'Chilli',
      }),
    )!;

    expect(read.cookedBatch, isNull);
  });

  test('a pot this reader cannot use is kept rather than deleted', () {
    // A newer client's record, or a corrupted one. Either way a local portion
    // edit reads the row in and writes it back out, and §4 forbids that round
    // trip destroying another version's evidence of what was eaten.
    final String raw = jsonEncode(<String, Object?>{
      'kcal': 400.0,
      'protein_g': 25.0,
      'carb_g': 30.0,
      'fat_g': 18.0,
      'servings': 0.8,
      'captured_at': at.toIso8601String(),
      'label': 'Chilli',
      'cooked_batch': <String, Object?>{
        'batch_grams': 1600,
        'eaten_grams': 320,
        'batch_servings': 4,
        'measured_with': 'kitchen scale v2',
      },
    });

    final MacroSnapshot read = PlanMapper.snapshotFromJson(raw)!;
    // Readable, because the three fields this version needs are all there.
    expect(read.cookedBatch, batch);

    final String written = jsonEncode(PlanMapper.snapshotToJson(read));
    expect(
      written,
      contains('batch_grams'),
      reason: 'Written back, not dropped.',
    );
  });

  test('an unreadable pot stays opaque through a round trip', () {
    final String raw = jsonEncode(<String, Object?>{
      'kcal': 400.0,
      'servings': 0.8,
      'captured_at': at.toIso8601String(),
      'label': 'Chilli',
      // No yield, so this reader cannot scale it — but it is still somebody's
      // record of a pot.
      'cooked_batch': <String, Object?>{
        'batch_grams': 1600,
        'eaten_grams': 320,
      },
    });

    final MacroSnapshot read = PlanMapper.snapshotFromJson(raw)!;
    expect(read.cookedBatch, isNull);
    expect(
      read.unreadFields,
      contains('cooked_batch'),
      reason: 'Carried so a local edit cannot destroy it.',
    );

    final Map<String, Object?> written = PlanMapper.snapshotToJson(read);
    expect(written['cooked_batch'], <String, Object?>{
      'batch_grams': 1600,
      'eaten_grams': 320,
    });
  });

  test('a corrected portion stops the pot being presented as evidence', () {
    // §4 lets a portion be corrected. The pot that no longer accounts for
    // the count must not keep claiming to.
    final MacroSnapshot corrected = MacroSnapshot(
      macros: const Macros(kcal: 1000),
      servings: 2,
      capturedAt: at,
      label: 'Chilli',
      cookedBatch: batch,
    );

    expect(corrected.cookedBatch, isNotNull);
    expect(
      corrected.usableCookedBatch,
      isNull,
      reason: '0.8 servings was the pot\'s share; 2 is not.',
    );
  });

  group('a correction keeps the pot as invalidated evidence', () {
    test('rather than deriving a gram figure nobody weighed', () {
      const MealPlanEntry planned = MealPlanEntry(
        id: 'e1',
        dayId: 'd1',
        slot: MealSlot.dinner,
        refType: PlanRefType.recipe,
        refId: 'chilli',
        servings: 0.8,
      );
      final MealPlanEntry logged = planned.log(
        liveMacros: const Macros(kcal: 500),
        at: at,
        label: 'Chilli',
        coverage: const NutrientCoverage.notRecorded(),
        cookedBatch: batch,
      );
      expect(logged.macroSnapshot!.cookedBatch, batch);

      // Somebody corrects the portion to two servings.
      final MealPlanEntry corrected = logged.log(
        liveMacros: const Macros(kcal: 500),
        at: at.add(const Duration(hours: 1)),
        label: 'Chilli',
        portion: 2,
        coverage: const NutrientCoverage.notRecorded(),
      );

      expect(
        corrected.macroSnapshot!.cookedBatch,
        isNull,
        reason: 'The pot no longer accounts for the count.',
      );
      expect(
        corrected.macroSnapshot!.unreadFields['cooked_batch'],
        isA<Map<String, Object?>>().having(
          (Map<String, Object?> m) => m['invalidated'],
          'invalidated',
          isTrue,
        ),
        reason: 'Kept, because §4 forbids a round trip destroying evidence.',
      );
    });

    test('and an invalidated record is not read back as live', () {
      // The hole this nearly left: `fromJson` would parse the invalidated
      // record perfectly well, and revive it.
      expect(
        CookedBatch.fromJson(<String, Object?>{
          ...batch.toJson(),
          'invalidated': true,
        }),
        isNull,
      );
      expect(
        CookedBatch.fromJson(<String, Object?>{
          ...batch.toJson(),
          'invalidated': false,
        }),
        batch,
        reason: 'An explicit false is not an invalidation.',
      );
    });

    test('a correction back to the same count does not revive it', () {
      final MealPlanEntry logged =
          const MealPlanEntry(
            id: 'e1',
            dayId: 'd1',
            slot: MealSlot.dinner,
            refType: PlanRefType.recipe,
            refId: 'chilli',
            servings: 0.8,
          ).log(
            liveMacros: const Macros(kcal: 500),
            at: at,
            label: 'Chilli',
            coverage: const NutrientCoverage.notRecorded(),
            cookedBatch: batch,
          );
      final MealPlanEntry away = logged.log(
        liveMacros: const Macros(kcal: 500),
        at: at,
        label: 'Chilli',
        portion: 2,
        coverage: const NutrientCoverage.notRecorded(),
      );
      final MealPlanEntry back = away.log(
        liveMacros: const Macros(kcal: 500),
        at: at,
        label: 'Chilli',
        portion: 0.8,
        coverage: const NutrientCoverage.notRecorded(),
      );

      expect(
        back.macroSnapshot!.cookedBatch,
        isNull,
        reason:
            'Landing on the old number again does not prove the pot was '
            'measured for it — the same rule the portion receipt follows.',
      );
    });
  });

  test('two batches of one recipe freeze different yields', () {
    final MacroSnapshot first = PlanMapper.snapshotFromJson(
      stored(snapshot(cookedBatch: batch)),
    )!;
    final MacroSnapshot second = PlanMapper.snapshotFromJson(
      jsonEncode(
        PlanMapper.snapshotToJson(
          MacroSnapshot(
            macros: const Macros(kcal: 450),
            servings: 0.9,
            capturedAt: at.add(const Duration(days: 7)),
            label: 'Chilli',
            cookedBatch: CookedBatch.tryFrom(
              batchGrams: 1400,
              eatenGrams: 315,
              batchServings: 4,
            ),
          ),
        ),
      ),
    )!;

    expect(first.cookedBatch!.batchGrams, 1600);
    expect(second.cookedBatch!.batchGrams, 1400);
    expect(
      second.usableCookedBatch,
      isNotNull,
      reason: 'A drier pot is a legitimate second batch, not a correction.',
    );
  });
}
