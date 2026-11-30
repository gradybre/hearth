import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:hearth/data/mappers/food_payload.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/text/text_normaliser.dart';

import 'batch.dart';
import 'build_food.dart';

/// What a row will do, decided before anything is written.
enum WriteAction {
  /// A food that does not exist yet.
  create,

  /// A row the seeder wrote before, now carrying different values.
  update,

  /// An existing food you explicitly approved this row to replace.
  replace,

  /// Identical to what is already there. Nothing is sent.
  unchanged,

  /// Held. The reason says which guard stopped it.
  held,

  /// Marked rejected in the review file.
  rejected,
}

/// One row's fate.
class PlannedRow {
  const PlannedRow({
    required this.row,
    required this.action,
    required this.reason,
    this.food,
    this.collidesWith,
  });

  final SeedFood row;
  final WriteAction action;
  final String reason;
  final Food? food;

  /// The existing food this row would touch, when it would touch one.
  final Food? collidesWith;

  bool get writes =>
      action == WriteAction.create ||
      action == WriteAction.update ||
      action == WriteAction.replace;
}

/// Everything a run would do, before it does any of it.
class WritePlan {
  const WritePlan(this.rows);

  final List<PlannedRow> rows;

  List<PlannedRow> get writes =>
      rows.where((PlannedRow r) => r.writes).toList();
  List<PlannedRow> get held =>
      rows.where((PlannedRow r) => r.action == WriteAction.held).toList();
  List<PlannedRow> get unchanged =>
      rows.where((PlannedRow r) => r.action == WriteAction.unchanged).toList();

  bool get touchesExisting =>
      rows.any((PlannedRow r) => r.action == WriteAction.replace);
}

/// Decides what a batch would do to a library, and refuses to wipe anything.
///
/// `upsert_food` overwrites every column from `excluded.*` and deletes a
/// food's serving rows before re-inserting them, so writing to an existing id
/// replaces that food wholesale. There is no partial write and no undo. Every
/// guard here exists because of that one fact.
///
/// The seeder has no delete path at all — not as policy, but because no code
/// here sets `is_deleted` or calls a delete. A row can only ever be created,
/// updated in place, or held.
abstract final class SeedPlanner {
  static WritePlan plan(
    SeedBatch batch, {
    required List<Food> existing,
    required String householdId,

    /// Content hashes recorded the last time this seeder wrote each row.
    ///
    /// A live row that no longer matches its recorded hash was edited
    /// somewhere else — on a phone, by hand. §4 says user overrides win, so
    /// it is held rather than reverted.
    Map<String, String> lastWritten = const <String, String>{},
  }) {
    final Map<String, Food> byId = <String, Food>{
      for (final Food f in existing) f.id: f,
    };

    return WritePlan(<PlannedRow>[
      for (final SeedFood row in batch.foods)
        _planRow(
          row,
          byId: byId,
          existing: existing,
          householdId: householdId,
          lastWritten: lastWritten,
        ),
    ]);
  }

  static PlannedRow _planRow(
    SeedFood row, {
    required Map<String, Food> byId,
    required List<Food> existing,
    required String householdId,
    required Map<String, String> lastWritten,
  }) {
    if (row.decision == RowDecision.rejected) {
      return PlannedRow(
        row: row,
        action: WriteAction.rejected,
        reason: 'rejected in the review file',
      );
    }

    final List<String> blockers = row.blockers();
    if (blockers.isNotEmpty) {
      return PlannedRow(
        row: row,
        action: WriteAction.held,
        reason: blockers.join('; '),
      );
    }

    final ({Food? food, List<String> problems}) built = SeedFoodBuilder.build(
      row,
      householdId: householdId,
    );
    if (built.food == null) {
      return PlannedRow(
        row: row,
        action: WriteAction.held,
        reason: built.problems.join('; '),
      );
    }
    if (built.problems.isNotEmpty) {
      return PlannedRow(
        row: row,
        action: WriteAction.held,
        reason: built.problems.join('; '),
        food: built.food,
      );
    }

    // An approved one-for-one replacement is the only way a row may write to
    // an id the seeder did not mint. It wipes that food's columns and its
    // serving rows, so it needs the id named in the file, the food actually
    // present, and the row approved — all three.
    if (row.replaces != null) {
      final Food? target = byId[row.replaces];
      if (target == null) {
        return PlannedRow(
          row: row,
          action: WriteAction.held,
          reason:
              'approved to replace ${row.replaces}, which is not in the '
              'library on this target',
          food: built.food,
        );
      }
      final ({Food? food, List<String> problems}) onTarget =
          SeedFoodBuilder.build(
            row,
            householdId: householdId,
            overrideId: target.id,
          );
      if (onTarget.food == null || onTarget.problems.isNotEmpty) {
        return PlannedRow(
          row: row,
          action: WriteAction.held,
          reason: onTarget.problems.join('; '),
          food: onTarget.food,
          collidesWith: target,
        );
      }
      return PlannedRow(
        row: row,
        action: WriteAction.replace,
        reason:
            'replaces "${target.name}" wholesale, including its '
            '${target.servingOptions.length} serving row(s)',
        food: onTarget.food,
        collidesWith: target,
      );
    }

    final Food food = built.food!;
    final Food? live = byId[food.id];

    if (live == null) {
      // Nothing at this id. Before creating, check nothing else in the
      // library already is this product — §4's soft warning, kept, because
      // at batch scale nobody is sitting at it.
      final Food? twin = _likelyDuplicate(food, existing);
      if (twin != null) {
        return PlannedRow(
          row: row,
          action: WriteAction.held,
          reason:
              'the library already has "${twin.name}"'
              '${twin.barcode == food.barcode && food.barcode != null ? ' with the same barcode' : ' under a near-identical name'}. '
              'Approve it as a replacement, rename it, or reject the row.',
          food: food,
          collidesWith: twin,
        );
      }
      return PlannedRow(
        row: row,
        action: WriteAction.create,
        reason: 'new food',
        food: food,
      );
    }

    // This id exists, and only this seeder could have minted it.
    final String liveHash = fingerprint(live);
    final String? recorded = lastWritten[food.id];
    if (recorded != null && recorded != liveHash) {
      return PlannedRow(
        row: row,
        action: WriteAction.held,
        reason:
            '"${live.name}" has changed since the seeder last wrote it, so '
            'it was corrected somewhere else. Re-running would revert that.',
        food: food,
        collidesWith: live,
      );
    }
    if (liveHash == fingerprint(food)) {
      return PlannedRow(
        row: row,
        action: WriteAction.unchanged,
        reason: 'identical to what is already there',
        food: food,
        collidesWith: live,
      );
    }
    return PlannedRow(
      row: row,
      action: WriteAction.update,
      reason: 'updates the row this seeder wrote before',
      food: food,
      collidesWith: live,
    );
  }

  /// A food's content, ignoring when it was written.
  ///
  /// `updated_at` moves on every sync, so including it would make every row
  /// look changed and the whole guard useless.
  static String fingerprint(Food food) {
    final Map<String, Object?> payload = FoodPayload.build(
      food,
      updatedAt: DateTime.utc(2000),
    )..remove('updated_at');
    return sha256.convert(utf8.encode(jsonEncode(payload))).toString();
  }

  /// §4's duplicate rule: the same barcode, or a near-identical name.
  static Food? _likelyDuplicate(Food food, List<Food> existing) {
    final String barcode = food.barcode?.trim() ?? '';
    final String name = normaliseKey(food.name);
    for (final Food other in existing) {
      if (other.id == food.id || other.isDeleted) continue;
      if (barcode.isNotEmpty && other.barcode?.trim() == barcode) return other;
      if (normaliseKey(other.name) == name) return other;
    }
    return null;
  }
}
