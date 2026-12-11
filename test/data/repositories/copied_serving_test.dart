import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/data/local/pending_write_store.dart';
import 'package:hearth/data/local/plan_store.dart';
import 'package:hearth/data/repositories/plan_repository.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/planning/week_template.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:hearth/features/plan/entry_resolver.dart';

import '../../support/fixtures.dart';

/// A copied meal keeps the serving it was planned in (review N01).
///
/// `copyDay` carried slot, type, ref and a servings *count* and nothing else,
/// while its own single-entry sibling `copyAsPlanned` carried the serving id.
/// So one pot of yogurt copied to Friday arrived as one of whatever the food
/// lists first — 170 g became 100 g, and the number on the day was wrong in a
/// way nobody would catch, because "1" was still "1".
///
/// The same hole ran through week templates, which are copies that survive a
/// reload: `TemplateEntry` had no serving at all.
void main() {
  late HearthDatabase db;
  late PlanRepository repository;
  DateTime clock = DateTime.utc(2026, 8, 27, 18, 30);
  int nextId = 0;

  // Thursday.
  final DateTime today = DateTime(2026, 8, 27);
  final DateTime tomorrow = today.add(const Duration(days: 1));

  setUp(() {
    clock = DateTime.utc(2026, 8, 27, 18, 30);
    nextId = 0;
    db = HearthDatabase.forTesting(NativeDatabase.memory());
    repository = PlanRepository(
      database: db,
      store: PlanStore(db),
      queue: PendingWriteStore(db),
      userId: 'user-1',
      clock: () => clock,
      idFactory: () => 'id-${nextId++}',
    );
  });

  tearDown(() => db.close());

  Future<void> seedPot() async {
    await repository.add(
      date: today,
      slot: MealSlot.breakfast,
      refType: PlanRefType.food,
      refId: 'yogurt',
      servings: 1,
      // The 170 g pot, not the 100 g the food happens to list first.
      servingOptionId: 'pot-170',
    );
  }

  group('copy day', () {
    test('carries the serving the meal was planned in', () async {
      await seedPot();

      await repository.copyDay(from: today, to: <DateTime>[tomorrow]);

      final List<MealPlanEntry> copies = await repository.entriesFor(tomorrow);
      expect(copies, hasLength(1));
      expect(copies.single.servingOptionId, 'pot-170');
      expect(copies.single.servings, 1);
    });

    test('and leaves the default alone where there was one', () async {
      await repository.add(
        date: today,
        slot: MealSlot.lunch,
        refType: PlanRefType.recipe,
        refId: 'chilli',
        servings: 2,
      );

      await repository.copyDay(from: today, to: <DateTime>[tomorrow]);

      final List<MealPlanEntry> copies = await repository.entriesFor(tomorrow);
      expect(
        copies.single.servingOptionId,
        isNull,
        reason: 'null means the default serving, and must not be invented',
      );
      expect(copies.single.servings, 2);
    });

    test('across several destination days', () async {
      await seedPot();
      final DateTime dayAfter = today.add(const Duration(days: 2));

      await repository.copyDay(from: today, to: <DateTime>[tomorrow, dayAfter]);

      for (final DateTime day in <DateTime>[tomorrow, dayAfter]) {
        expect(
          (await repository.entriesFor(day)).single.servingOptionId,
          'pot-170',
          reason: 'every destination, not just the first',
        );
      }
    });
  });

  group('week templates', () {
    test('a saved week remembers the serving', () async {
      await seedPot();

      final WeekTemplate? saved = await repository.saveWeekAsTemplate(
        anchor: today,
        name: 'Ordinary week',
      );

      expect(saved, isNotNull);
      expect(saved!.entries.single.servingOptionId, 'pot-170');
    });

    test('and gives it back when applied', () async {
      await seedPot();
      final WeekTemplate saved = (await repository.saveWeekAsTemplate(
        anchor: today,
        name: 'Ordinary week',
      ))!;

      // A different week, so nothing can be read off the source day.
      final DateTime nextWeek = today.add(const Duration(days: 7));
      await repository.applyTemplate(template: saved, anchor: nextWeek);

      final List<MealPlanEntry> applied = await repository.entriesFor(nextWeek);
      expect(applied, hasLength(1));
      expect(applied.single.servingOptionId, 'pot-170');
    });

    test('it survives the JSON the template is stored as', () async {
      await seedPot();
      await repository.saveWeekAsTemplate(anchor: today, name: 'Ordinary');

      // Read back through the stored text rather than the object in hand:
      // the column is what has to carry it to the other phone.
      final List<WeekTemplate> reloaded = await repository.templates();
      expect(reloaded.single.entries.single.servingOptionId, 'pot-170');
    });

    test('a template written before this field still reads', () async {
      // Absent means the documented legacy meaning — the default serving —
      // and never an invented one. Every template saved up to now is this.
      final TemplateEntry? legacy = TemplateEntry.fromJson(
        const <String, Object?>{
          'weekday': 4,
          'slot': 'breakfast',
          'ref_type': 'food',
          'ref_id': 'yogurt',
          'servings': 1,
        },
      );

      expect(legacy, isNotNull);
      expect(legacy!.servingOptionId, isNull);
    });

    test('and a blank one is read as absent, not as a serving', () async {
      final TemplateEntry? blank = TemplateEntry.fromJson(
        const <String, Object?>{
          'weekday': 4,
          'slot': 'breakfast',
          'ref_type': 'food',
          'ref_id': 'yogurt',
          'servings': 1,
          'serving_option_id': '',
        },
      );

      expect(blank?.servingOptionId, isNull);
    });
  });

  group('a serving that is gone', () {
    test('resolves to nothing rather than to the default', () async {
      // The copy carries the id faithfully; the food is what changed. A
      // silent fall-back to the first serving would turn a 170 g pot into a
      // 100 g one and show a confident wrong number, so the entry resolves
      // to nothing and the day shows it as unreadable (review N01).
      final Food yogurt = aFood(
        'Greek yogurt',
        id: 'yogurt',
        servingOptions: <ServingOption>[
          aServing(
            id: 'tub-500',
            amount: 500,
            unit: Units.gram,
            macros: const Macros(kcal: 300),
          ),
        ],
      );

      expect(
        EntryResolver.servingForEntry(yogurt, 'pot-170'),
        isNull,
        reason: 'the pot was deleted; the tub is not a substitute for it',
      );
      expect(
        EntryResolver.servingForEntry(yogurt, null),
        isNotNull,
        reason: 'an entry that never named one still means the default',
      );
    });
  });
}
