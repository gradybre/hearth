import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/data/local/pending_write_store.dart';
import 'package:hearth/data/local/plan_store.dart';
import 'package:hearth/data/repositories/plan_repository.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/planning/week_template.dart';

/// A saved week can be renamed, and a deleted one can come back (review N06).
///
/// `saveWeekAsTemplate` reads a week and mints a new id, which is right for
/// saving and wrong for both of these: a rename through it would orphan the
/// original, and an undone delete would be a copy rather than the same saved
/// week. `putTemplate` writes what it is given, id included.
void main() {
  late HearthDatabase db;
  late PlanRepository repository;
  DateTime clock = DateTime.utc(2026, 12, 11, 9);
  int nextId = 0;

  final DateTime monday = DateTime(2026, 12, 7);

  setUp(() {
    clock = DateTime.utc(2026, 12, 11, 9);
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

  Future<WeekTemplate> savedWeek() async {
    await repository.add(
      date: monday,
      slot: MealSlot.dinner,
      refType: PlanRefType.recipe,
      refId: 'chilli',
      servings: 2,
    );
    return (await repository.saveWeekAsTemplate(
      anchor: monday,
      name: 'Ordinary week',
    ))!;
  }

  test('a rename keeps the same saved week', () async {
    final WeekTemplate saved = await savedWeek();

    final WeekTemplate renamed = await repository.putTemplate(
      WeekTemplate(
        id: saved.id,
        name: 'Quiet week',
        entries: saved.entries,
        updatedAt: saved.updatedAt,
      ),
    );

    final List<WeekTemplate> all = await repository.templates();
    expect(all, hasLength(1), reason: 'renamed, not duplicated');
    expect(all.single.id, saved.id);
    expect(all.single.name, 'Quiet week');
    expect(renamed.entries, hasLength(saved.entries.length));
  });

  test(
    'and it keeps the meals, which is the whole point of the week',
    () async {
      final WeekTemplate saved = await savedWeek();

      await repository.putTemplate(
        WeekTemplate(
          id: saved.id,
          name: 'Quiet week',
          entries: saved.entries,
          updatedAt: saved.updatedAt,
        ),
      );

      final WeekTemplate back = (await repository.templates()).single;
      expect(back.entries.single.refId, 'chilli');
      expect(back.entries.single.servings, 2);
    },
  );

  test('a deleted week comes back as the same week', () async {
    final WeekTemplate saved = await savedWeek();
    await repository.deleteTemplate(saved.id);
    expect(await repository.templates(), isEmpty);

    await repository.putTemplate(saved);

    final List<WeekTemplate> back = await repository.templates();
    expect(back, hasLength(1));
    expect(back.single.id, saved.id, reason: 'the same week, not a copy');
    expect(back.single.name, 'Ordinary week');
    expect(back.single.entries, hasLength(1));
  });

  test('and the restore is told to the other phone, not inferred', () async {
    // §7.1: a row that was deleted and is written again has to come back
    // rather than stay a tombstone.
    final WeekTemplate saved = await savedWeek();
    await repository.deleteTemplate(saved.id);
    await repository.putTemplate(saved);

    final List<PendingWriteRow> queued = await db
        .select(db.pendingWrites)
        .get();
    expect(queued.last.payload, contains('"is_deleted":false'));
  });

  test('a blank name is trimmed, not stored as spaces', () async {
    final WeekTemplate saved = await savedWeek();

    await repository.putTemplate(
      WeekTemplate(
        id: saved.id,
        name: '  Quiet week  ',
        entries: saved.entries,
        updatedAt: saved.updatedAt,
      ),
    );

    expect((await repository.templates()).single.name, 'Quiet week');
  });
}
