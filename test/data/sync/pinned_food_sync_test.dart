import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/local/food_store.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/data/local/pinned_food_store.dart';
import 'package:hearth/data/sync/remote_rows.dart';

import '../../support/fixtures.dart';

/// Non-negotiable 3 requires a deletion to be able to travel, on the grounds
/// that an absence cannot. `pinned_foods` has no `is_deleted` column, so this
/// file is what owes that rule its proof: the whole-table reconciliation has
/// to carry a removal across, and must not undo a pin that has not synced yet.
void main() {
  late HearthDatabase db;
  late PinnedFoodStore store;
  late RemoteRows rows;
  final DateTime now = DateTime.utc(2026, 12, 11, 9);
  const String me = 'user-me';
  const String partner = 'user-partner';

  /// Nothing queued, which is the ordinary state after a successful push.
  Future<bool> nothingPending(String _) async => false;

  setUp(() async {
    db = HearthDatabase.forTesting(NativeDatabase.memory());
    store = PinnedFoodStore(db);
    rows = RemoteRows(db);
    final FoodStore foods = FoodStore(db);
    await foods.upsert(aFood('Yogurt', id: 'food-yogurt'), updatedAt: now);
    await foods.upsert(aFood('Coffee', id: 'food-coffee'), updatedAt: now);
  });

  tearDown(() => db.close());

  PinnedFood pin(
    String foodId, {
    String? servingOptionId,
    double? amount,
    int sortOrder = 0,
  }) => PinnedFood(
    foodId: foodId,
    servingOptionId: servingOptionId,
    amount: amount,
    sortOrder: sortOrder,
    updatedAt: now,
  );

  Future<void> pull(
    Map<String, PinnedFood> remote, {
    String userId = me,
    Future<bool> Function(String)? pending,
  }) => rows.replacePins(
    userId: userId,
    remote: remote,
    hasPendingWrite: pending ?? nothingPending,
  );

  test('a pull that omits a pin removes it here', () async {
    await store.put(userId: me, pin: pin('food-yogurt'), at: now);
    await store.put(userId: me, pin: pin('food-coffee'), at: now);

    // The other phone unpinned the yogurt; the server now sends one row.
    await pull(<String, PinnedFood>{'food-coffee': pin('food-coffee')});

    expect(
      (await store.pins(userId: me)).map((PinnedFood p) => p.foodId),
      <String>['food-coffee'],
      reason: 'Absence in a whole-table fetch is the removal signal.',
    );
  });

  test('an empty pull empties the list rather than being ignored', () async {
    await store.put(userId: me, pin: pin('food-yogurt'), at: now);

    await pull(<String, PinnedFood>{});

    expect(await store.pins(userId: me), isEmpty);
  });

  test('a pull for one account cannot delete another\'s pins', () async {
    // The hazard `_pullMemberships` records for favourites: run for the wrong
    // account, a replacement does not write the wrong rows so much as delete
    // the right ones.
    await store.put(userId: me, pin: pin('food-yogurt'), at: now);
    await store.put(userId: partner, pin: pin('food-coffee'), at: now);

    await pull(<String, PinnedFood>{});

    expect(await store.pins(userId: me), isEmpty);
    expect(
      (await store.pins(userId: partner)).map((PinnedFood p) => p.foodId),
      <String>['food-coffee'],
    );
  });

  test('a pull carries the portion across, not just the food', () async {
    await pull(<String, PinnedFood>{
      'food-yogurt': pin(
        'food-yogurt',
        servingOptionId: 'serving-pot',
        amount: 1.5,
        sortOrder: 3,
      ),
    });

    final PinnedFood arrived = (await store.pins(userId: me)).single;
    expect(arrived.servingOptionId, 'serving-pot');
    expect(arrived.amount, 1.5);
    expect(arrived.sortOrder, 3);
  });

  test('a pull overwrites a portion edited on the other phone', () async {
    await store.put(userId: me, pin: pin('food-yogurt', amount: 1), at: now);

    await pull(<String, PinnedFood>{
      'food-yogurt': pin('food-yogurt', amount: 2),
    });

    expect((await store.pins(userId: me)).single.amount, 2);
  });

  group('a pin made offline survives the next pull', () {
    // The exception replaceFavorites records: "dropping that exception would
    // undo a heart tapped on a train before it reached the server."

    test('an unsynced pin is not deleted by its absence', () async {
      await store.put(
        userId: me,
        pin: pin('food-yogurt', amount: 1.5),
        at: now,
      );

      await pull(
        <String, PinnedFood>{},
        pending: (String id) async => id == '$me/food-yogurt',
      );

      final PinnedFood kept = (await store.pins(userId: me)).single;
      expect(kept.foodId, 'food-yogurt');
      expect(
        kept.amount,
        1.5,
        reason: 'The pin is waiting to be pushed, not removed.',
      );
    });

    test('and is not overwritten by the server\'s older copy', () async {
      await store.put(
        userId: me,
        pin: pin('food-yogurt', amount: 1.5),
        at: now,
      );

      await pull(<String, PinnedFood>{
        'food-yogurt': pin('food-yogurt', amount: 1),
      }, pending: (String id) async => id == '$me/food-yogurt');

      expect(
        (await store.pins(userId: me)).single.amount,
        1.5,
        reason: 'This device has the newer opinion; it has not pushed it yet.',
      );
    });
  });

  test(
    'a pin naming a food this device has not got does not break the pull',
    () async {
      await pull(<String, PinnedFood>{
        'food-yogurt': pin('food-yogurt'),
        'food-unknown': pin('food-unknown'),
      });

      expect(
        (await store.pins(userId: me)).map((PinnedFood p) => p.foodId),
        <String>['food-yogurt'],
        reason: 'The foreign key would otherwise take the whole pass down.',
      );
    },
  );
}
