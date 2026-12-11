import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/data/local/pending_write_store.dart';
import 'package:hearth/data/local/plan_store.dart';
import 'package:hearth/data/repositories/plan_repository.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/planning/week_template.dart';

/// A fan-out either lands or it does not (review N05).
///
/// Copy day, apply template and meal-prep assignment each wrote one entry at
/// a time, each in its own transaction. A failure on the fourth of six left
/// three meals on two days and nothing on the third — a plan nobody chose,
/// with no record of which half had happened, and a retry that would double
/// the half that had.
///
/// The failure is forced through the id factory, which is called once per
/// entry: cheap, deterministic, and it fails exactly where a real write
/// would, inside the per-entry transaction.
void main() {
  late HearthDatabase db;
  late PlanRepository repository;
  DateTime clock = DateTime.utc(2026, 8, 27, 18, 30);
  int nextId = 0;
  int failOnCall = -1;

  // Thursday.
  final DateTime today = DateTime(2026, 8, 27);
  final DateTime tomorrow = today.add(const Duration(days: 1));
  final DateTime dayAfter = today.add(const Duration(days: 2));
  final DateTime thirdDay = today.add(const Duration(days: 3));

  setUp(() {
    clock = DateTime.utc(2026, 8, 27, 18, 30);
    nextId = 0;
    failOnCall = -1;
    db = HearthDatabase.forTesting(NativeDatabase.memory());
    repository = PlanRepository(
      database: db,
      store: PlanStore(db),
      queue: PendingWriteStore(db),
      userId: 'user-1',
      clock: () => clock,
      idFactory: () {
        final int call = nextId++;
        if (call == failOnCall) {
          throw StateError('the write that fails');
        }
        return 'id-$call';
      },
    );
  });

  tearDown(() => db.close());

  Future<void> seedTwoMeals() async {
    await repository.add(
      date: today,
      slot: MealSlot.breakfast,
      refType: PlanRefType.food,
      refId: 'yogurt',
      servings: 1,
      servingOptionId: 'pot-170',
    );
    await repository.add(
      date: today,
      slot: MealSlot.dinner,
      refType: PlanRefType.recipe,
      refId: 'chilli',
      servings: 2,
    );
  }

  Future<int> plannedAcross(List<DateTime> days) async {
    int total = 0;
    for (final DateTime day in days) {
      total += (await repository.entriesFor(day)).length;
    }
    return total;
  }

  group('copy day', () {
    test('a failure part way through leaves no partial plan', () async {
      await seedTwoMeals();
      // Two entries onto each of three days; the fourth write fails.
      failOnCall = nextId + 3;

      await expectLater(
        repository.copyDay(
          from: today,
          to: <DateTime>[tomorrow, dayAfter, thirdDay],
        ),
        throwsA(isA<StateError>()),
      );

      expect(
        await plannedAcross(<DateTime>[tomorrow, dayAfter, thirdDay]),
        0,
        reason:
            'the first three writes succeeded before the fourth failed — '
            'without one enclosing transaction they stay',
      );
    });

    test('the source day is untouched by the failure', () async {
      await seedTwoMeals();
      failOnCall = nextId + 3;

      await expectLater(
        repository.copyDay(
          from: today,
          to: <DateTime>[tomorrow, dayAfter, thirdDay],
        ),
        throwsA(isA<StateError>()),
      );

      expect(await repository.entriesFor(today), hasLength(2));
    });

    test('and a retry after a failure writes each meal once', () async {
      await seedTwoMeals();
      failOnCall = nextId + 3;
      await expectLater(
        repository.copyDay(
          from: today,
          to: <DateTime>[tomorrow, dayAfter, thirdDay],
        ),
        throwsA(isA<StateError>()),
      );

      failOnCall = -1;
      final List<MealPlanEntry> copied = await repository.copyDay(
        from: today,
        to: <DateTime>[tomorrow, dayAfter, thirdDay],
      );

      expect(copied, hasLength(6));
      expect(
        await plannedAcross(<DateTime>[tomorrow, dayAfter, thirdDay]),
        6,
        reason: 'six, not nine: the failed attempt left nothing to double',
      );
    });

    test('it hands back what it created, for an Undo', () async {
      await seedTwoMeals();

      final List<MealPlanEntry> copied = await repository.copyDay(
        from: today,
        to: <DateTime>[tomorrow, dayAfter],
      );

      expect(copied, hasLength(4));
      // Exactly the rows on the destination days, and none of the source's.
      final Set<String> created = <String>{
        for (final MealPlanEntry e in copied) e.id,
      };
      final Set<String> onDays = <String>{
        for (final DateTime day in <DateTime>[tomorrow, dayAfter])
          for (final MealPlanEntry e in await repository.entriesFor(day)) e.id,
      };
      expect(created, onDays);
      final Set<String> source = <String>{
        for (final MealPlanEntry e in await repository.entriesFor(today)) e.id,
      };
      expect(created.intersection(source), isEmpty);
    });

    test('undoing removes only what that copy added', () async {
      // A day that already had something on it keeps it: the Undo is of one
      // operation, not of the day.
      await seedTwoMeals();
      await repository.add(
        date: tomorrow,
        slot: MealSlot.lunch,
        refType: PlanRefType.food,
        refId: 'soup',
        servings: 1,
      );

      final List<MealPlanEntry> copied = await repository.copyDay(
        from: today,
        to: <DateTime>[tomorrow],
      );
      for (final MealPlanEntry entry in copied) {
        await repository.removeEntry(entry.id);
      }

      final List<MealPlanEntry> left = await repository.entriesFor(tomorrow);
      expect(left, hasLength(1));
      expect(left.single.refId, 'soup');
    });
  });

  group('apply template', () {
    Future<WeekTemplate> savedWeek() async {
      await seedTwoMeals();
      return (await repository.saveWeekAsTemplate(
        anchor: today,
        name: 'Ordinary',
      ))!;
    }

    test('a failure part way through leaves no partial week', () async {
      final WeekTemplate template = await savedWeek();
      final DateTime nextWeek = today.add(const Duration(days: 7));
      failOnCall = nextId + 1;

      await expectLater(
        repository.applyTemplate(template: template, anchor: nextWeek),
        throwsA(isA<StateError>()),
      );

      expect(await repository.entriesFor(nextWeek), isEmpty);
    });

    test('it hands back what it created', () async {
      final WeekTemplate template = await savedWeek();
      final DateTime nextWeek = today.add(const Duration(days: 7));

      final List<MealPlanEntry> added = await repository.applyTemplate(
        template: template,
        anchor: nextWeek,
      );

      expect(added, hasLength(2));
      expect(
        <String>{for (final MealPlanEntry e in added) e.id},
        <String>{
          for (final MealPlanEntry e in await repository.entriesFor(nextWeek))
            e.id,
        },
      );
    });
  });

  group('meal-prep assignment', () {
    test('a failure part way through assigns no days at all', () async {
      failOnCall = nextId + 1;

      await expectLater(
        repository.assignAcrossDays(
          dates: <DateTime>[today, tomorrow, dayAfter],
          slot: MealSlot.dinner,
          refType: PlanRefType.recipe,
          refId: 'chilli',
          servings: 1,
        ),
        throwsA(isA<StateError>()),
      );

      expect(
        await plannedAcross(<DateTime>[today, tomorrow, dayAfter]),
        0,
        reason: 'one batch across three days is one decision, not three',
      );
    });
  });
}
