import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/local/food_store.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/data/mappers/food_payload.dart';
import 'package:hearth/data/mappers/stated_nutrients_codec.dart';
import 'package:hearth/data/mappers/sync_payload.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

/// Phase 2a contracts 1 and 3, both ways through storage and transport.
///
/// Both columns are nullable and absent means "as today" — which is the
/// property worth testing, because the alternative is a column that
/// reinterprets data already on two phones.
void main() {
  late HearthDatabase db;
  late FoodStore store;
  final DateTime now = DateTime.utc(2026, 12, 10, 12);

  setUp(() {
    db = HearthDatabase.forTesting(NativeDatabase.memory());
    store = FoodStore(db);
  });

  tearDown(() => db.close());

  ServingOption serving(
    String id,
    double grams, {
    Set<StatedNutrient>? stated,
  }) => ServingOption(
    id: id,
    label: '$grams g',
    amount: Quantity.of(grams, Units.gram),
    macros: const Macros(kcal: 100, proteinG: 5),
    statedNutrients: stated,
  );

  Food beans({
    String? preferred,
    Set<StatedNutrient>? stated,
    List<ServingOption>? options,
  }) => Food(
    id: 'food-beans',
    householdId: 'household-1',
    name: 'Black beans',
    source: FoodSource.manual,
    preferredServingId: preferred,
    servingOptions:
        options ??
        <ServingOption>[
          serving('serving-100g', 100, stated: stated),
          serving('serving-can', 400),
        ],
  );

  group('contract 1 · which serving to lead with', () {
    test('null means the first one, which is today', () async {
      await store.upsert(beans(), updatedAt: now);
      final Food read = (await store.all(householdId: 'household-1')).single;

      expect(read.preferredServingId, isNull);
      expect(read.preferredServing?.id, 'serving-100g');
      expect(read.defaultServing?.id, 'serving-100g');
    });

    test('a preference leads, and the denominator does not move', () async {
      await store.upsert(beans(preferred: 'serving-can'), updatedAt: now);
      final Food read = (await store.all(householdId: 'household-1')).single;

      expect(read.preferredServing?.id, 'serving-can');
      // The whole point of keeping them apart: plan and repeat maths divide
      // by this, and expressing a display preference must not change it.
      expect(read.defaultServing?.id, 'serving-100g');
    });

    test('a preference naming a serving that is gone falls back', () {
      // Stale, not broken. A food with no portions is a different thing.
      final Food stale = beans(preferred: 'serving-deleted');

      expect(stale.preferredServing?.id, 'serving-100g');
    });
  });

  group('contract 3 · which majors were stated', () {
    test('null round-trips as null, not as an empty set', () async {
      // The distinction the whole contract rests on. Null is "no record
      // kept", read as all four stated; an empty set is a row claiming it
      // states none of them.
      await store.upsert(beans(), updatedAt: now);
      final Food read = (await store.all(householdId: 'household-1')).single;

      expect(read.servingOptions.first.statedNutrients, isNull);
      expect(
        read.servingOptions.first.statesNutrient(StatedNutrient.kcal),
        isTrue,
      );
    });

    test('an empty set round-trips as an empty set', () async {
      await store.upsert(
        beans(stated: const <StatedNutrient>{}),
        updatedAt: now,
      );
      final Food read = (await store.all(householdId: 'household-1')).single;

      expect(read.servingOptions.first.statedNutrients, isEmpty);
      expect(
        read.servingOptions.first.statesNutrient(StatedNutrient.kcal),
        isFalse,
      );
    });

    test('a partial record keeps exactly what was stated', () async {
      await store.upsert(
        beans(
          stated: const <StatedNutrient>{
            StatedNutrient.kcal,
            StatedNutrient.protein,
          },
        ),
        updatedAt: now,
      );
      final ServingOption read = (await store.all(householdId: 'household-1'))
          .single
          .servingOptions
          .first;

      expect(read.statesNutrient(StatedNutrient.kcal), isTrue);
      expect(read.statesNutrient(StatedNutrient.protein), isTrue);
      expect(read.statesNutrient(StatedNutrient.carb), isFalse);
      expect(read.statesNutrient(StatedNutrient.fat), isFalse);
    });

    test('the values themselves are untouched by any of this', () async {
      // A zero entered in March stays a declared zero. Presence is recorded
      // beside the figures and never instead of them.
      await store.upsert(
        beans(stated: const <StatedNutrient>{StatedNutrient.kcal}),
        updatedAt: now,
      );
      final ServingOption read = (await store.all(householdId: 'household-1'))
          .single
          .servingOptions
          .first;

      expect(read.macros.kcal, 100);
      expect(read.macros.proteinG, 5);
    });
  });

  group('the codec', () {
    test('writes a stable order, whatever order the set came in', () {
      // Two equal sets must not produce two different strings, or a value
      // looks changed when nothing changed and a pointless row goes up the
      // outbox.
      expect(
        encodeStatedNutrients(const <StatedNutrient>{
          StatedNutrient.fat,
          StatedNutrient.kcal,
        }),
        encodeStatedNutrients(const <StatedNutrient>{
          StatedNutrient.kcal,
          StatedNutrient.fat,
        }),
      );
    });

    test('skips a name a newer build invented rather than failing', () {
      // This device has met data from a newer build. Refusing the whole row
      // would hide a food rather than one claim about it.
      expect(
        decodeStatedNutrients('kcal,vitamin_q,fat'),
        const <StatedNutrient>{StatedNutrient.kcal, StatedNutrient.fat},
      );
    });

    test('null in, null out', () {
      expect(encodeStatedNutrients(null), isNull);
      expect(decodeStatedNutrients(null), isNull);
    });
  });

  group('transport keeps the presence rule', () {
    test('an older payload saying nothing preserves what is stored', () {
      // Key presence decides, never the value. A build that has never heard
      // of the field omits it, and its ordinary edits must not clear a
      // preference expressed on the other phone.
      final Food stored = beans(preferred: 'serving-can');
      final Food merged = SyncPayload.food(<String, Object?>{
        'id': 'food-beans',
        'name': 'Black beans',
      }, existing: stored);

      expect(merged.preferredServingId, 'serving-can');
    });

    test('an explicit null is a clearing, and is honoured', () {
      final Food stored = beans(preferred: 'serving-can');
      final Food merged = SyncPayload.food(<String, Object?>{
        'id': 'food-beans',
        'name': 'Black beans',
        'preferred_serving_id': null,
      }, existing: stored);

      expect(merged.preferredServingId, isNull);
    });

    test('and the outgoing payload states both keys', () {
      final Map<String, Object?> payload = FoodPayload.build(
        beans(
          preferred: 'serving-can',
          stated: const <StatedNutrient>{StatedNutrient.kcal},
        ),
        updatedAt: now,
      );

      expect(payload['preferred_serving_id'], 'serving-can');
      final List<Object?> options =
          payload['serving_options']! as List<Object?>;
      expect(
        (options.first! as Map<String, Object?>)['stated_nutrients'],
        'kcal',
      );
      expect(
        (options.last! as Map<String, Object?>)['stated_nutrients'],
        isNull,
      );
    });
  });
}
