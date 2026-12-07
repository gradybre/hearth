import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/data/mappers/plan_mapper.dart';
import 'package:hearth/domain/planning/meal_plan.dart';

/// A meal slot through the wire, including one this build has never heard of
/// (spec §7.1, non-negotiable 9).
///
/// The two phones update at different moments, so a build that predates a slot
/// will read rows written in it. `MealSlot` cannot hold a name it does not
/// know, so such a row is *displayed* under Snacks — the meal's calories still
/// belong to the day, and dropping it would understate what was eaten.
///
/// What must not happen is the write back. An older build that re-files the
/// meal under the slot it merely guessed destroys the real one for both
/// people, on the server, permanently — the same class of loss that
/// `MacroSnapshot.unreadFields` already exists to prevent for frozen
/// nutrition. So the unread name is carried and written out untouched, and
/// only an explicit move is allowed to replace it.
void main() {
  /// A row as the database holds it, with `slot` verbatim.
  MealPlanEntryRow rowIn(String slot) => MealPlanEntryRow(
    id: 'entry-1',
    dayId: 'day-1',
    mealSlot: slot,
    refType: 'food',
    refId: 'oats',
    servings: 1,
    isPlanned: true,
    isLogged: false,
    updatedAt: DateTime.utc(2026, 12, 7),
  );

  /// What [entry] would be written back to SQLite as.
  String localSlot(MealPlanEntry entry) => PlanMapper.entryToCompanion(
    entry,
    DateTime.utc(2026, 12, 7),
  ).mealSlot.value;

  /// What [entry] would be pushed to Supabase as.
  Object? remoteSlot(MealPlanEntry entry) => PlanMapper.entryToJson(
    entry,
    updatedAt: DateTime.utc(2026, 12, 7),
  )['meal_slot'];

  // Deliberately not 'preworkout': that one is a real slot now, so it would
  // stop exercising this path the moment it was added. This stands in for
  // whatever the *next* slot is called.
  const String unknown = 'midnight_feast';

  group('a slot this build has never heard of', () {
    test('is written back to SQLite untouched', () {
      final MealPlanEntry entry = PlanMapper.entryToDomain(rowIn(unknown));

      expect(
        localSlot(entry),
        unknown,
        reason:
            'a local edit re-filed the meal under the slot this build '
            'guessed, which is how the real one is lost',
      );
    });

    test('is pushed to Supabase untouched', () {
      final MealPlanEntry entry = PlanMapper.entryToDomain(rowIn(unknown));

      expect(
        remoteSlot(entry),
        unknown,
        reason:
            'the guess reached the server, so the slot is now gone for the '
            'phone that actually understood it',
      );
    });

    test('still counts toward the day, under Snacks', () {
      // Deliberate: an unreadable slot loses the heading it belongs under,
      // never the meal. A day that silently omits what was eaten is worse.
      expect(PlanMapper.entryToDomain(rowIn(unknown)).slot, MealSlot.snack);
    });

    test('is replaced when the meal is deliberately moved', () {
      // The carried name is a record of something unread, not a lock. Someone
      // dragging the meal into lunch means it.
      final MealPlanEntry moved = PlanMapper.entryToDomain(rowIn(unknown))
          .copyWith(slot: MealSlot.lunch);

      expect(localSlot(moved), 'lunch');
      expect(remoteSlot(moved), 'lunch');
    });

    test('is replaced when the meal is filed under another slot', () {
      final MealPlanEntry filed = PlanMapper.entryToDomain(rowIn(unknown))
          .filedUnder(dayId: 'day-2', slot: MealSlot.dinner, loggedAt: null);

      expect(localSlot(filed), 'dinner');
      expect(remoteSlot(filed), 'dinner');
    });

    test('survives a move that only changes the day', () {
      // The move sheet opens on `entry.slot`, which for an unread row is the
      // Snacks *fallback* rather than anything the person chose. Changing
      // only the date therefore files the meal under a guess — and before
      // this was fixed, that guess reached the server and the real slot was
      // gone for both phones.
      final MealPlanEntry entry = PlanMapper.entryToDomain(rowIn(unknown));
      final MealPlanEntry sameSlotNewDay = entry.filedUnder(
        dayId: 'day-2',
        slot: entry.slot,
        loggedAt: null,
      );

      expect(sameSlotNewDay.dayId, 'day-2');
      expect(localSlot(sameSlotNewDay), unknown);
      expect(remoteSlot(sameSlotNewDay), unknown);
    });

    test('survives a copyWith that restates the slot it already shows', () {
      final MealPlanEntry entry = PlanMapper.entryToDomain(rowIn(unknown));
      final MealPlanEntry restated = entry.copyWith(slot: entry.slot);

      expect(localSlot(restated), unknown);
      expect(remoteSlot(restated), unknown);
    });

    test('survives an edit that leaves the slot alone', () {
      // Correcting the portion is the commonest edit there is, and the one
      // most likely to happen on the phone that cannot read the slot.
      final MealPlanEntry corrected = PlanMapper.entryToDomain(rowIn(unknown))
          .copyWith(servings: 2);

      expect(localSlot(corrected), unknown);
      expect(remoteSlot(corrected), unknown);
    });
  });

  group('a slot this build does know', () {
    for (final MealSlot slot in MealSlot.values) {
      test('${slot.name} round-trips as itself', () {
        final MealPlanEntry entry = PlanMapper.entryToDomain(rowIn(slot.name));

        expect(entry.slot, slot);
        expect(localSlot(entry), slot.name);
        expect(remoteSlot(entry), slot.name);
      });
    }

    test('an explicit move still writes the slot it was moved to', () {
      final MealPlanEntry moved = PlanMapper.entryToDomain(rowIn('breakfast'))
          .copyWith(slot: MealSlot.dinner);

      expect(localSlot(moved), 'dinner');
    });
  });
}
