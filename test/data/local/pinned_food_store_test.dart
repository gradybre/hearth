import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/local/food_store.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/data/local/pinned_food_store.dart';

import '../../support/fixtures.dart';

void main() {
  late HearthDatabase db;
  late PinnedFoodStore store;
  final DateTime now = DateTime.utc(2026, 12, 11, 9);
  const String me = 'user-me';
  const String partner = 'user-partner';

  setUp(() async {
    db = HearthDatabase.forTesting(NativeDatabase.memory());
    store = PinnedFoodStore(db);
    final FoodStore foods = FoodStore(db);
    await foods.upsert(aFood('Yogurt', id: 'food-yogurt'), updatedAt: now);
    await foods.upsert(
      aFood('Protein powder', id: 'food-shake'),
      updatedAt: now,
    );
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

  group('a pin is personal', () {
    test('one person\'s pins are not another\'s', () async {
      await store.put(userId: me, pin: pin('food-yogurt'), at: now);
      await store.put(userId: partner, pin: pin('food-coffee'), at: now);

      expect(
        (await store.pins(userId: me)).map((PinnedFood p) => p.foodId),
        <String>['food-yogurt'],
      );
      expect(
        (await store.pins(userId: partner)).map((PinnedFood p) => p.foodId),
        <String>['food-coffee'],
      );
      expect(
        await store.isPinned(userId: partner, foodId: 'food-yogurt'),
        isFalse,
      );
    });

    test('unpinning mine leaves theirs alone', () async {
      await store.put(userId: me, pin: pin('food-yogurt'), at: now);
      await store.put(userId: partner, pin: pin('food-yogurt'), at: now);

      await store.remove(userId: me, foodId: 'food-yogurt');

      expect(await store.isPinned(userId: me, foodId: 'food-yogurt'), isFalse);
      expect(
        await store.isPinned(userId: partner, foodId: 'food-yogurt'),
        isTrue,
        reason: 'A pin is personal; unpinning mine is not a household act.',
      );
    });
  });

  group('the preferred portion', () {
    test('is carried, and a null amount reads as one', () async {
      await store.put(
        userId: me,
        pin: pin('food-yogurt', servingOptionId: 'serving-pot', amount: 1.5),
        at: now,
      );
      await store.put(userId: me, pin: pin('food-coffee'), at: now);

      final List<PinnedFood> pins = await store.pins(userId: me);
      final PinnedFood yogurt = pins.firstWhere(
        (PinnedFood p) => p.foodId == 'food-yogurt',
      );
      final PinnedFood coffee = pins.firstWhere(
        (PinnedFood p) => p.foodId == 'food-coffee',
      );

      expect(yogurt.servingOptionId, 'serving-pot');
      expect(yogurt.amount, 1.5);
      expect(yogurt.effectiveAmount, 1.5);
      expect(coffee.amount, isNull);
      expect(
        coffee.effectiveAmount,
        1,
        reason: 'Null is "one of it", not "none of it".',
      );
    });

    test('survives a serving that has since been deleted', () async {
      // `upsert_food` rewrites every serving row on each save, so a pin can
      // outlive the serving it names. The pin must still be readable.
      await store.put(
        userId: me,
        pin: pin('food-yogurt', servingOptionId: 'serving-gone', amount: 2),
        at: now,
      );

      final List<PinnedFood> pins = await store.pins(userId: me);
      expect(pins.single.servingOptionId, 'serving-gone');
      expect(
        pins.single.amount,
        2,
        reason: 'The fallback is the caller\'s to make, not a lost pin.',
      );
    });

    test(
      'a second pin of the same food replaces rather than duplicates',
      () async {
        await store.put(
          userId: me,
          pin: pin('food-yogurt', amount: 1),
          at: now,
        );
        await store.put(
          userId: me,
          pin: pin('food-yogurt', amount: 2),
          at: now,
        );

        final List<PinnedFood> pins = await store.pins(userId: me);
        expect(pins, hasLength(1));
        expect(pins.single.amount, 2);
      },
    );
  });

  test('pins come back in the order the user put them in', () async {
    await store.put(userId: me, pin: pin('food-coffee', sortOrder: 2), at: now);
    await store.put(userId: me, pin: pin('food-yogurt', sortOrder: 0), at: now);
    await store.put(userId: me, pin: pin('food-shake', sortOrder: 1), at: now);

    expect(
      (await store.pins(userId: me)).map((PinnedFood p) => p.foodId),
      <String>['food-yogurt', 'food-shake', 'food-coffee'],
    );
  });

  test('watchPins emits the change', () async {
    final Future<List<PinnedFood>> second = store
        .watchPins(userId: me)
        .skip(1)
        .first;

    await store.put(userId: me, pin: pin('food-yogurt'), at: now);

    expect((await second).map((PinnedFood p) => p.foodId), <String>[
      'food-yogurt',
    ]);
  });
}
