import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/local/food_store.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/data/local/ingredient_match_store.dart';
import 'package:hearth/data/local/pending_write_store.dart';
import 'package:hearth/data/repositories/ingredient_match_repository.dart';
import 'package:hearth/domain/foods/no_match_rule.dart';

import '../../support/fixtures.dart';

/// Removing a food from one line is not a decision about the household
/// (review N20).
///
/// The editor's unmatch read as one act and did two: it took the food off
/// the line and deleted the household's stored rule with it. The comment
/// justifying that said there was otherwise no way to be rid of a bad rule
/// from there — true when it was written, and no longer: `/food/preferences`
/// lists every remembered wording with its own Forget.
///
/// These are the repository-level halves. The editor's own behaviour — the
/// narrow action taken, the wide one offered — is in the widget test beside
/// this one.
void main() {
  late HearthDatabase db;
  late IngredientMatchRepository matches;
  final DateTime clock = DateTime.utc(2026, 12, 11, 9);

  setUp(() async {
    db = HearthDatabase.forTesting(NativeDatabase.memory());
    matches = IngredientMatchRepository(
      database: db,
      store: IngredientMatchStore(db),
      queue: PendingWriteStore(db),
      householdId: 'house-1',
      now: () => clock,
    );
    // The matches reference real foods.
    for (final (String id, String name) in <(String, String)>[
      ('food-ched', 'Cheddar'),
      ('food-butter', 'Butter'),
    ]) {
      await FoodStore(db).upsert(aFood(name, id: id), updatedAt: clock);
    }
  });

  tearDown(() => db.close());

  test(
    'a remembered match is household-wide, and says so by surviving',
    () async {
      await matches.remember(ingredientString: 'cheddar', foodId: 'food-ched');

      expect(await matches.allFor(), containsPair('cheddar', 'food-ched'));
    },
  );

  test('forgetting one wording leaves the others alone', () async {
    await matches.remember(ingredientString: 'cheddar', foodId: 'food-ched');
    await matches.remember(ingredientString: 'butter', foodId: 'food-butter');

    await matches.forget('cheddar');

    final Map<String, String> left = await matches.allFor();
    expect(left.containsKey('cheddar'), isFalse);
    expect(left, containsPair('butter', 'food-butter'));
  });

  test('and a forget is a soft delete that can travel', () async {
    // Non-negotiable 3: a deletion has to be able to reach the other phone,
    // and an absence cannot.
    await matches.remember(ingredientString: 'cheddar', foodId: 'food-ched');
    await matches.forget('cheddar');

    final List<PendingWriteRow> queued = await db
        .select(db.pendingWrites)
        .get();
    expect(
      queued.where((PendingWriteRow w) => w.operation.contains('delete')),
      isNotEmpty,
      reason: 'the other phone has to be told, not left to infer',
    );
  });

  test('a no-match rule is a different statement from a forget', () async {
    // "This line needs no food" and "this household has no rule for this
    // wording" are not the same thing, and the editor must not reach for
    // one meaning the other.
    await matches.rememberNoMatch('salt');
    final NoMatchRules rules = await matches.noMatchRules();

    expect(rules.covers('salt'), isTrue);
    expect(await matches.allFor(), isNot(contains('salt')));
  });
}
