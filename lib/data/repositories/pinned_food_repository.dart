import '../local/hearth_database.dart';
import '../local/pending_write_store.dart';
import '../local/pinned_food_store.dart';

/// Foods one person keeps to hand, with the portion they log them as
/// (review N13).
///
/// Here rather than on [FoodRepository] because a pin does not belong to a
/// food: it belongs to a *user*, the way a favourite does. Keeping them apart
/// is what stops a food sync from carrying one person's pins to the other's
/// device — and, more importantly, what keeps a pin from behaving like a
/// household ingredient default. N13 asks for those to stay separate: a
/// default changes what every recipe in the house matches a wording to, for
/// both people, while this changes only what *you* are offered when you log.
class PinnedFoodRepository {
  PinnedFoodRepository({
    required HearthDatabase database,
    required PinnedFoodStore store,
    required PendingWriteStore queue,
    required String userId,
    DateTime Function()? clock,
  }) : _db = database,
       _store = store,
       _queue = queue,
       _userId = userId,
       _now = clock ?? DateTime.now;

  static const String pinnedFoodsTable = 'pinned_foods';

  final HearthDatabase _db;
  final PinnedFoodStore _store;
  final PendingWriteStore _queue;
  final String _userId;
  final DateTime Function() _now;

  Future<List<PinnedFood>> pins() => _store.pins(userId: _userId);

  Stream<List<PinnedFood>> watchPins() => _store.watchPins(userId: _userId);

  Future<bool> isPinned(String foodId) =>
      _store.isPinned(userId: _userId, foodId: foodId);

  /// Pins the food or unpins it, and returns the state it landed in.
  ///
  /// Returning the result rather than nothing lets the caller show the
  /// outcome without re-reading — the same reason `toggleFavorite` does.
  ///
  /// A new pin goes to the end of the list. Pinning something should not
  /// rearrange what is already there.
  Future<bool> togglePin(
    String foodId, {
    String? servingOptionId,
    double? amount,
  }) async {
    final DateTime now = _now();
    final List<PinnedFood> current = await pins();
    final bool wanted = !current.any((PinnedFood pin) => pin.foodId == foodId);
    final int nextOrder = current.fold<int>(
      0,
      (int highest, PinnedFood pin) =>
          pin.sortOrder >= highest ? pin.sortOrder + 1 : highest,
    );

    await _db.transaction(() async {
      if (wanted) {
        await _store.put(
          userId: _userId,
          pin: PinnedFood(
            foodId: foodId,
            servingOptionId: servingOptionId,
            amount: amount,
            sortOrder: nextOrder,
            updatedAt: now,
          ),
          at: now,
        );
      } else {
        await _store.remove(userId: _userId, foodId: foodId);
      }
      await _enqueue(
        foodId: foodId,
        now: now,
        upsert: wanted,
        servingOptionId: servingOptionId,
        amount: amount,
        sortOrder: nextOrder,
      );
    });
    return wanted;
  }

  /// Changes the portion a pin logs as, leaving the pin itself alone.
  ///
  /// Does nothing to a food that is not pinned: setting a portion is not a
  /// way to pin something by accident.
  Future<void> setPreferredPortion(
    String foodId, {
    String? servingOptionId,
    double? amount,
    bool clearServingOption = false,
    bool clearAmount = false,
  }) async {
    final DateTime now = _now();
    final List<PinnedFood> current = await pins();
    final PinnedFood? existing = current
        .where((PinnedFood pin) => pin.foodId == foodId)
        .firstOrNull;
    if (existing == null) return;

    final PinnedFood updated = existing.copyWith(
      servingOptionId: servingOptionId,
      amount: amount,
      clearServingOption: clearServingOption,
      clearAmount: clearAmount,
      updatedAt: now,
    );

    await _db.transaction(() async {
      await _store.put(userId: _userId, pin: updated, at: now);
      await _enqueue(
        foodId: foodId,
        now: now,
        upsert: true,
        servingOptionId: updated.servingOptionId,
        amount: updated.amount,
        sortOrder: updated.sortOrder,
      );
    });
  }

  /// Rewrites the order, so the list is the user's.
  ///
  /// Ids this user has not pinned are ignored rather than created: a reorder
  /// is not a way to pin something.
  Future<void> reorder(List<String> foodIdsInOrder) async {
    final DateTime now = _now();
    final List<PinnedFood> current = await pins();
    final Map<String, PinnedFood> byId = <String, PinnedFood>{
      for (final PinnedFood pin in current) pin.foodId: pin,
    };

    await _db.transaction(() async {
      int order = 0;
      for (final String foodId in foodIdsInOrder) {
        final PinnedFood? pin = byId[foodId];
        if (pin == null) continue;
        final PinnedFood moved = pin.copyWith(
          sortOrder: order++,
          updatedAt: now,
        );
        await _store.put(userId: _userId, pin: moved, at: now);
        await _enqueue(
          foodId: foodId,
          now: now,
          upsert: true,
          servingOptionId: moved.servingOptionId,
          amount: moved.amount,
          sortOrder: moved.sortOrder,
        );
      }
    });
  }

  Future<void> _enqueue({
    required String foodId,
    required DateTime now,
    required bool upsert,
    required String? servingOptionId,
    required double? amount,
    required int sortOrder,
  }) => _queue.enqueue(
    entityTable: pinnedFoodsTable,
    // Keyed by the pair, not by an id column, like the two membership
    // tables. The queue needs one string, so the pair is joined — the
    // payload still carries the real columns for the remote write, and
    // `replacePins` asks after this same joined form.
    entityId: '$_userId/$foodId',
    operation: upsert ? WriteOperation.upsert : WriteOperation.delete,
    payload: <String, Object?>{
      'user_id': _userId,
      'food_id': foodId,
      if (upsert) ...<String, Object?>{
        // Written even when null: null is a real answer here — the food's own
        // preference, and a count of one — and omitting the key would leave
        // a previous value standing on the server.
        'serving_option_id': servingOptionId,
        'amount': amount,
        'sort_order': sortOrder,
        'updated_at': now.toUtc().toIso8601String(),
      },
    },
    queuedAt: now,
  );
}
