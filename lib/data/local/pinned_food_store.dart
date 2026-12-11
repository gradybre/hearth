import 'package:drift/drift.dart';

import 'hearth_database.dart';

/// One person's pinned foods, with the portion they log them as (review N13).
///
/// A pin is **personal**, which is the whole reason this is a separate store
/// from anything that touches `foods.isDefault` or the remembered ingredient
/// matches. Those are household rules: changing one changes what your
/// partner's recipes resolve a wording to. Every query here is keyed by user,
/// so a query written against the wrong scope does not compile — the same
/// shaping `CollectionStore` describes for favourites.
class PinnedFoodStore {
  PinnedFoodStore(this._db);

  final HearthDatabase _db;

  /// The pins, in the order the user put them in.
  Future<List<PinnedFood>> pins({required String userId}) async {
    final List<PinnedFoodRow> rows =
        await (_db.select(_db.pinnedFoods)
              ..where(($PinnedFoodsTable p) => p.userId.equals(userId))
              ..orderBy(<OrderClauseGenerator<$PinnedFoodsTable>>[
                ($PinnedFoodsTable p) => OrderingTerm.asc(p.sortOrder),
                // Second, so two pins sharing a sort order still come back in a
                // stable order rather than whichever SQLite happens to pick.
                ($PinnedFoodsTable p) => OrderingTerm.asc(p.foodId),
              ]))
            .get();
    return <PinnedFood>[for (final PinnedFoodRow row in rows) row.toPin()];
  }

  Stream<List<PinnedFood>> watchPins({required String userId}) =>
      (_db.select(_db.pinnedFoods)
            ..where(($PinnedFoodsTable p) => p.userId.equals(userId))
            ..orderBy(<OrderClauseGenerator<$PinnedFoodsTable>>[
              ($PinnedFoodsTable p) => OrderingTerm.asc(p.sortOrder),
              ($PinnedFoodsTable p) => OrderingTerm.asc(p.foodId),
            ]))
          .watch()
          .map(
            (List<PinnedFoodRow> rows) => <PinnedFood>[
              for (final PinnedFoodRow row in rows) row.toPin(),
            ],
          );

  Future<bool> isPinned({
    required String userId,
    required String foodId,
  }) async =>
      await (_db.select(_db.pinnedFoods)..where(
            ($PinnedFoodsTable p) =>
                p.userId.equals(userId) & p.foodId.equals(foodId),
          ))
          .getSingleOrNull() !=
      null;

  /// Pins the food, or updates the portion of a pin already there.
  ///
  /// Idempotent: the pair is the primary key, so a double tap replaces rather
  /// than duplicating — the same reason `addFavorite` can be called twice.
  Future<void> put({
    required String userId,
    required PinnedFood pin,
    required DateTime at,
  }) => _db
      .into(_db.pinnedFoods)
      .insertOnConflictUpdate(
        PinnedFoodRow(
          userId: userId,
          foodId: pin.foodId,
          servingOptionId: pin.servingOptionId,
          amount: pin.amount,
          sortOrder: pin.sortOrder,
          updatedAt: at,
        ),
      );

  Future<void> remove({required String userId, required String foodId}) =>
      (_db.delete(_db.pinnedFoods)..where(
            ($PinnedFoodsTable p) =>
                p.userId.equals(userId) & p.foodId.equals(foodId),
          ))
          .go();
}

/// A pinned food as the app reads it, rather than as the row stores it.
class PinnedFood {
  const PinnedFood({
    required this.foodId,
    required this.updatedAt,
    this.servingOptionId,
    this.amount,
    this.sortOrder = 0,
  });

  final String foodId;

  /// Which serving to log this as, or null for the food's own preference.
  ///
  /// Not checked against the food here. A serving can be deleted from under a
  /// pin — `upsert_food` rewrites every serving row on each save — and the
  /// right answer then is to offer the food's own preference, not to drop the
  /// pin or refuse the write.
  final String? servingOptionId;

  /// How many of that serving. Null means one.
  final double? amount;

  final int sortOrder;
  final DateTime updatedAt;

  /// The count to log, with null read as one.
  double get effectiveAmount => amount ?? 1;

  PinnedFood copyWith({
    String? servingOptionId,
    double? amount,
    int? sortOrder,
    DateTime? updatedAt,
    bool clearServingOption = false,
    bool clearAmount = false,
  }) => PinnedFood(
    foodId: foodId,
    servingOptionId: clearServingOption
        ? null
        : servingOptionId ?? this.servingOptionId,
    amount: clearAmount ? null : amount ?? this.amount,
    sortOrder: sortOrder ?? this.sortOrder,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  @override
  bool operator ==(Object other) =>
      other is PinnedFood &&
      other.foodId == foodId &&
      other.servingOptionId == servingOptionId &&
      other.amount == amount &&
      other.sortOrder == sortOrder &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode =>
      Object.hash(foodId, servingOptionId, amount, sortOrder, updatedAt);

  @override
  String toString() =>
      'PinnedFood($foodId, serving: $servingOptionId, amount: $amount)';
}

extension on PinnedFoodRow {
  PinnedFood toPin() => PinnedFood(
    foodId: foodId,
    servingOptionId: servingOptionId,
    amount: amount,
    sortOrder: sortOrder,
    updatedAt: updatedAt,
  );
}
