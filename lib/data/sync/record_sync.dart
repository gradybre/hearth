import '../local/pending_write_store.dart';
import '../local/pinned_food_store.dart';
import '../local/preference_store.dart';
import '../remote/remote_gateway.dart';
import 'remote_rows.dart';
import 'sync_checkpoints.dart';
import 'sync_engine.dart';
import 'sync_scope.dart';

/// Brings down the flat tables: plans, logs, targets, cookbooks, and the
/// household's remembered ingredient answers (spec §7.1).
///
/// Recipes and foods need whole-aggregate handling and have their own path.
/// Everything else is one row per record, which makes this the ordinary case
/// rather than the interesting one.
class RecordSync {
  RecordSync({
    required SyncEngine engine,
    required RemoteRows rows,
    required PendingWriteStore queue,
    required PreferenceStore preferences,
    required SyncScope Function() scope,
  }) : _engine = engine,
       _rows = rows,
       _queue = queue,
       _checkpoints = SyncCheckpoints(preferences: preferences, scope: scope);

  /// Same reasoning as the library's: overlap rather than risk a gap.
  static const Duration overlap = Duration(minutes: 1);

  final SyncEngine _engine;
  final RemoteRows _rows;
  final PendingWriteStore _queue;
  final SyncCheckpoints _checkpoints;

  Future<PullResult> pull() async {
    int applied = 0;
    int skipped = 0;
    bool offline = false;

    // Captured once, before the first request. These tables are one person's
    // plan and one person's logs; half of two people's is neither.
    final SyncPass pass = await _checkpoints.begin();

    // Days before entries: an entry references its day, and a foreign key
    // does not care that the day is two milliseconds behind.
    for (final ({
          String table,
          Future<void> Function(Map<String, Object?>) apply,
        })
        spec
        in <
          ({String table, Future<void> Function(Map<String, Object?>) apply})
        >[
          (table: 'meal_plan_days', apply: _rows.applyDay),
          (table: 'meal_plan_entries', apply: _rows.applyEntry),
          (
            table: 'macro_targets',
            // This table's guard needs the queue as well as the row: see
            // applyTargets.
            apply: (Map<String, Object?> json) =>
                _rows.applyTargets(json, hasPendingWrite: _queue.hasPendingFor),
          ),
          (table: 'collections', apply: _rows.applyCollection),
          (
            table: 'ongoing_macro_targets',
            apply: (Map<String, Object?> json) => _rows.applyOngoingTargets(
              json,
              hasPendingWrite: _queue.hasPendingFor,
            ),
          ),
          (table: 'food_profiles', apply: _rows.applyFoodProfile),
          (table: 'plan_templates', apply: _rows.applyPlanTemplate),
          // After foods: a match points at one, and a foreign key does not
          // care that the food arrived two milliseconds earlier.
          (
            table: 'ingredient_matches',
            // This table's guard needs the queue as well as the row, and for
            // the same reason macro_targets does: see applyIngredientMatch.
            apply: (Map<String, Object?> json) => _rows.applyIngredientMatch(
              json,
              hasPendingWrite: _queue.hasPendingFor,
            ),
          ),
          (table: 'menu_imports', apply: _rows.applyMenuImport),
          // The list before its lines, for the foreign key.
          (table: 'shopping_lists', apply: _rows.applyShoppingList),
          (table: 'shopping_list_items', apply: _rows.applyShoppingItem),
        ]) {
      final PullResult result = await _pullTable(pass, spec.table, spec.apply);
      applied += result.applied;
      skipped += result.skipped;
      offline = offline || result.stoppedBecauseOffline;
      if (result.abandonedScope) {
        // Carrying the offline flag out with it: a pass that lost its network
        // for three tables and then lost its account on the fourth is still a
        // pass that could not reach the server, and saying otherwise would
        // put "up to date" on a screen that is nothing of the sort.
        return PullResult(
          applied: applied,
          skipped: skipped,
          stoppedBecauseOffline: offline,
          abandonedScope: true,
        );
      }
    }

    // The memberships are the one stage that *deletes* local rows, so they
    // are the one stage that must not run for the wrong account. Two network
    // round trips sit inside it — the widest window in the pass.
    if (await _checkpoints.hasEnded(pass)) {
      return PullResult(
        applied: applied,
        skipped: skipped,
        stoppedBecauseOffline: offline,
        abandonedScope: true,
      );
    }

    final bool? memberships = await _pullMemberships(pass);
    if (memberships == null) {
      return PullResult(
        applied: applied,
        skipped: skipped,
        stoppedBecauseOffline: offline,
        abandonedScope: true,
      );
    }
    if (!offline) offline = !memberships;

    return PullResult(
      applied: applied,
      skipped: skipped,
      stoppedBecauseOffline: offline,
    );
  }

  Future<PullResult> _pullTable(
    SyncPass pass,
    String table,
    Future<void> Function(Map<String, Object?> json) apply,
  ) async {
    final DateTime startedAt = DateTime.now().toUtc();
    final DateTime? since = await _checkpoints.since(pass, table);

    final PullResult result;
    try {
      result = await _engine.pullRecords(
        entityTable: table,
        since: since,
        localUpdatedAt: (String id) => _rows.updatedAtFor(table, id),
        hasPendingWrite: _queue.hasPendingFor,
        apply: (RemoteRecord record) async {
          if (await _checkpoints.hasEnded(pass)) throw const _ScopeChanged();
          await apply(record.payload);
        },
      );
    } on _ScopeChanged {
      return const PullResult(applied: 0, skipped: 0, abandonedScope: true);
    }

    if (await _checkpoints.hasEnded(pass)) {
      return PullResult(
        applied: result.applied,
        skipped: result.skipped,
        abandonedScope: true,
      );
    }

    if (!result.stoppedBecauseOffline) {
      await _checkpoints.record(pass, table, startedAt.subtract(overlap));
    }
    return result;
  }

  /// Favourites and cookbook membership, which carry no timestamps.
  ///
  /// Fetched whole every time rather than by watermark: there is nothing to
  /// compare, and these are a handful of rows. Returns false when the server
  /// could not be reached, and null when the pass was abandoned partway.
  ///
  /// Unlike every other stage this one *replaces* rather than merges: rows
  /// the server did not send are deleted locally. Run for the wrong account
  /// it would not write the wrong favourites so much as delete the right
  /// ones — so the pass is re-checked after the fetches and before anything
  /// is written, not only before they start.
  Future<bool?> _pullMemberships(SyncPass pass) async {
    try {
      final List<RemoteRecord> favorites = await _engine.fetchAll(
        'recipe_favorites',
      );
      final List<RemoteRecord> memberships = await _engine.fetchAll(
        'recipe_collections',
      );
      // Pinned foods join these two because they are reconciled the same way
      // — fetched whole, absence read as removal — and because that is what
      // lets an unpin travel without an `is_deleted` column (review N13).
      final List<RemoteRecord> pins = await _engine.fetchAll('pinned_foods');
      if (await _checkpoints.hasEnded(pass)) return null;
      final DateTime now = DateTime.now().toUtc();

      await _rows.replaceFavorites(
        userId: pass.scope.userId,
        remoteRecipeIds: <String>{
          for (final RemoteRecord record in favorites)
            '${record.payload['recipe_id']}',
        },
        hasPendingWrite: _queue.hasPendingFor,
        now: now,
      );

      await _rows.replacePins(
        userId: pass.scope.userId,
        remote: <String, PinnedFood>{
          for (final RemoteRecord record in pins)
            '${record.payload['food_id']}': PinnedFood(
              foodId: '${record.payload['food_id']}',
              servingOptionId: record.payload['serving_option_id'] as String?,
              amount: (record.payload['amount'] as num?)?.toDouble(),
              sortOrder: (record.payload['sort_order'] as num?)?.toInt() ?? 0,
              // The server's own timestamp, not this device's clock: it is
              // what a later pull compares against.
              updatedAt:
                  DateTime.tryParse('${record.payload['updated_at']}')
                      ?.toUtc() ??
                  now,
            ),
        },
        hasPendingWrite: _queue.hasPendingFor,
      );

      await _rows.replaceMemberships(
        remote: <(String, String)>{
          for (final RemoteRecord record in memberships)
            (
              '${record.payload['collection_id']}',
              '${record.payload['recipe_id']}',
            ),
        },
        hasPendingWrite: _queue.hasPendingFor,
        now: now,
      );
      return true;
    } on RemoteUnavailable {
      return false;
    }
  }
}

/// Thrown to abandon a pass whose account changed underneath it.
class _ScopeChanged implements Exception {
  const _ScopeChanged();
}
