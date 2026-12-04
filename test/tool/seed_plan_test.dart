import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../tool/seeder/batch.dart';
import '../../tool/seeder/build_food.dart';
import '../../tool/seeder/plan.dart';
import '../support/seed_fixtures.dart';

/// Nothing in the library is wiped.
///
/// `upsert_food` overwrites every column from `excluded.*` and deletes a
/// food's serving rows before re-inserting them, so writing to an existing id
/// replaces that food wholesale. There is no partial write and no undo, which
/// is why each of these is a guard rather than an intention.
void main() {
  const String household = SeedFixtures.household;

  SeedFood corn({
    double kcal = 60,
    RowDecision decision = RowDecision.approved,
    String? replaces,
  }) => SeedFood(
    name: 'Whole Kernel Corn, 50% Less Sodium',
    brand: 'Harvest Table',
    barcode: '09900000001',
    packAmount: 15.25,
    packUnitId: 'oz',
    category: SeedFixtures.cornRow(name: 'x', barcode: 'y').category,
    servingsPerPackage: 3.5,
    decision: decision,
    replaces: replaces,
    servings: <SeedServing>[
      SeedServing(
        label: '1/2 cup',
        amount: 0.5,
        unitId: 'cup',
        kcal: kcal,
        proteinG: 1,
        carbG: 13,
        fatG: 0.5,
        fiberG: 2,
        sodiumMg: 180,
      ),
    ],
  );

  SeedBatch batchOf(SeedFood row) =>
      SeedBatch(name: 'test', foods: <SeedFood>[row]);

  Food builtFrom(SeedFood row) =>
      SeedFoodBuilder.build(row, householdId: household).food!;

  group('a run against an empty library', () {
    test('creates, and nothing else', () {
      final WritePlan plan = SeedPlanner.plan(
        batchOf(corn()),
        existing: const <Food>[],
        householdId: household,
      );

      expect(plan.rows.single.action, WriteAction.create);
      expect(plan.touchesExisting, isFalse);
    });
  });

  group('re-running the same batch', () {
    test('sends nothing when nothing changed', () {
      final Food live = builtFrom(corn());

      final WritePlan plan = SeedPlanner.plan(
        batchOf(corn()),
        existing: <Food>[live],
        householdId: household,
        lastWritten: <String, String>{live.id: SeedPlanner.fingerprint(live)},
      );

      expect(plan.rows.single.action, WriteAction.unchanged);
      expect(plan.writes, isEmpty);
    });

    test('updates its own row when a value really changed', () {
      final Food live = builtFrom(corn());

      final WritePlan plan = SeedPlanner.plan(
        batchOf(corn(kcal: 70)),
        existing: <Food>[live],
        householdId: household,
        lastWritten: <String, String>{live.id: SeedPlanner.fingerprint(live)},
      );

      expect(plan.rows.single.action, WriteAction.update);
    });

    test('holds a row corrected on a device since it was written', () {
      // The case that matters most. The seeder wrote this food; somebody
      // then fixed its name or its macros on a phone. §4 says user
      // overrides win, so a re-run must not quietly revert that.
      final Food asWritten = builtFrom(corn());
      final Food asCorrected = Food(
        id: asWritten.id,
        householdId: asWritten.householdId,
        name: 'Corn (checked against the can)',
        servingOptions: asWritten.servingOptions,
        source: asWritten.source,
        barcode: asWritten.barcode,
        packSize: asWritten.packSize,
        massDisplayMode: asWritten.massDisplayMode,
        packageNutrition: asWritten.packageNutrition,
      );

      final WritePlan plan = SeedPlanner.plan(
        batchOf(corn()),
        existing: <Food>[asCorrected],
        householdId: household,
        lastWritten: <String, String>{
          asWritten.id: SeedPlanner.fingerprint(asWritten),
        },
      );

      expect(plan.rows.single.action, WriteAction.held);
      expect(plan.rows.single.reason, contains('corrected somewhere else'));
      expect(plan.writes, isEmpty);
    });

    test('and the fingerprint ignores when a row was last synced', () {
      // Including `updated_at` would make every row look changed, and a
      // guard that always fires is a guard nobody keeps.
      final Food a = builtFrom(corn());
      final Food b = Food(
        id: a.id,
        householdId: a.householdId,
        name: a.name,
        brand: a.brand,
        barcode: a.barcode,
        packSize: a.packSize,
        servingOptions: a.servingOptions,
        source: a.source,
        massDisplayMode: a.massDisplayMode,
        packageNutrition: a.packageNutrition,
        updatedAt: DateTime.utc(2030),
      );

      expect(SeedPlanner.fingerprint(a), SeedPlanner.fingerprint(b));
    });
  });

  group('a food the seeder did not write', () {
    Food appFood({required String name, String? barcode}) => Food(
      // A uuid4, as `gen_random_uuid()` makes.
      id: 'b9c2f1e4-7a3d-4c58-9f21-0d6e4c2b7f90',
      householdId: household,
      name: name,
      barcode: barcode,
      servingOptions: <ServingOption>[
        ServingOption(
          id: 'serving-1',
          label: '1 cup',
          amount: Quantity.of(1, Units.cup),
          macros: const Macros(kcal: 120),
        ),
      ],
      source: FoodSource.manual,
    );

    test('is never overwritten because it shares a barcode', () {
      final WritePlan plan = SeedPlanner.plan(
        batchOf(corn()),
        existing: <Food>[appFood(name: 'My corn', barcode: '09900000001')],
        householdId: household,
      );

      expect(plan.rows.single.action, WriteAction.held);
      expect(plan.rows.single.reason, contains('same barcode'));
      expect(plan.writes, isEmpty);
    });

    test('nor because it shares a name', () {
      final WritePlan plan = SeedPlanner.plan(
        batchOf(corn()),
        existing: <Food>[appFood(name: 'whole kernel corn, 50% less sodium')],
        householdId: household,
      );

      expect(plan.rows.single.action, WriteAction.held);
      expect(plan.rows.single.reason, contains('near-identical name'));
    });

    test('unless you approved this row to replace that exact food', () {
      final Food mine = appFood(name: 'My corn', barcode: '09900000001');

      final WritePlan plan = SeedPlanner.plan(
        batchOf(corn(replaces: mine.id)),
        existing: <Food>[mine],
        householdId: household,
      );

      final PlannedRow planned = plan.rows.single;
      expect(planned.action, WriteAction.replace);
      expect(planned.food!.id, mine.id);
      expect(
        planned.reason,
        contains('serving row'),
        reason: 'a replacement replaces the serving rows too, and must say so',
      );
    });

    test('and a replacement keeps the relationship that answers "2 cans"', () {
      // Built under the target id rather than renamed afterwards. A
      // relationship naming a serving id that moved would stop answering and
      // say nothing about why.
      final Food mine = appFood(name: 'My corn', barcode: '09900000001');

      final PlannedRow planned = SeedPlanner.plan(
        batchOf(corn(replaces: mine.id)),
        existing: <Food>[mine],
        householdId: household,
      ).rows.single;

      expect(planned.food!.packageNutrition?.isValid, isTrue);
      expect(planned.food!.activePackageCount, isNotNull);
      expect(planned.food!.servingsPerActivePackage, closeTo(3.5, 1e-9));
    });

    test('and naming a food that is not there holds rather than creates', () {
      final WritePlan plan = SeedPlanner.plan(
        batchOf(corn(replaces: 'b9c2f1e4-0000-4c58-9f21-0d6e4c2b7f90')),
        existing: const <Food>[],
        householdId: household,
      );

      expect(plan.rows.single.action, WriteAction.held);
      expect(plan.rows.single.reason, contains('not in the library'));
    });
  });

  group('the review file is the gate', () {
    test('a pending row is held', () {
      final WritePlan plan = SeedPlanner.plan(
        batchOf(corn(decision: RowDecision.pending)),
        existing: const <Food>[],
        householdId: household,
      );

      expect(plan.rows.single.action, WriteAction.held);
      expect(plan.rows.single.reason, contains('not reviewed yet'));
    });

    test('a rejected row writes nothing', () {
      final WritePlan plan = SeedPlanner.plan(
        batchOf(corn(decision: RowDecision.rejected)),
        existing: const <Food>[],
        householdId: household,
      );

      expect(plan.rows.single.action, WriteAction.rejected);
      expect(plan.writes, isEmpty);
    });
  });

  group('no plan can delete anything', () {
    test('there is no delete action to reach', () {
      // Stated as a test so that adding one has to come past this.
      expect(WriteAction.values.map((WriteAction a) => a.name), <String>[
        'create',
        'update',
        'replace',
        'unchanged',
        'held',
        'rejected',
      ]);
    });

    test('and nothing planned is ever marked deleted', () {
      final WritePlan plan = SeedPlanner.plan(
        SeedBatch(
          name: 'test',
          foods: <SeedFood>[
            corn(),
            corn(decision: RowDecision.rejected),
          ],
        ),
        existing: const <Food>[],
        householdId: household,
      );

      for (final PlannedRow row in plan.rows) {
        expect(row.food?.isDeleted ?? false, isFalse);
      }
    });
  });
}
