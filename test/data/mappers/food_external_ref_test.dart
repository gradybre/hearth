/// Where a food came from, kept apart from what the household calls it.
///
/// Four crossings, because the provenance has to survive all of them or it
/// survives none: the adapter that reads it, the editor that must not touch
/// it, the local database, and the server. CLAUDE.md rule 8's expensive
/// lesson was a column the phone wrote and the server had never heard of, so
/// the payload is tested in both directions rather than only outbound.
library;

import 'package:hearth/data/mappers/food_payload.dart';
import 'package:hearth/data/mappers/sync_payload.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/features/foods/food_draft.dart';
import 'package:test/test.dart';

import '../../support/fixtures.dart';

void main() {
  test('the editor carries provenance through to a brand new id', () {
    // The exact swap that used to lose it: a USDA match arrives keyed
    // `usda:169248`, and what gets saved is a household food under a fresh
    // UUID. The id has to change. The provenance must not.
    final Food found = aFood(
      'Lettuce, iceberg, raw',
      id: 'usda:169248',
    ).copyWithExternalRef('fdc:169248');

    final Food saved = FoodDraft.fromLookup(found)
        .toFood(idFactory: () => 'local-uuid-1');

    expect(saved.id, 'local-uuid-1');
    expect(saved.externalRef, 'fdc:169248');
  });

  test('a food entered by hand has none, and that stays null', () {
    final Food typed = aFood('Grandma\'s dressing', id: 'x');
    final Food saved = FoodDraft.fromFood(typed)
        .toFood(idFactory: () => 'local-uuid-2');

    // Not an empty string. "Nowhere" and "I do not know where" are the same
    // answer here, and both are null — a food with `''` as its locator would
    // be a food that claims to have a source.
    expect(saved.externalRef, isNull);
  });

  test('it survives the round trip to the server and back', () {
    final Food food = aFood(
      'Lettuce',
      id: 'local-3',
    ).copyWithExternalRef('fdc:169248');

    final Map<String, Object?> payload = FoodPayload.build(
      food,
      updatedAt: DateTime.utc(2026, 12, 15),
    );
    // Outbound: the column the phone writes.
    expect(payload['external_ref'], 'fdc:169248');

    // Inbound: the same name, read back. A payload that writes `external_ref`
    // and reads `externalRef` would pass an outbound-only test and lose the
    // value on every pull — which is exactly how `is_default` was reverted on
    // every sync for three releases.
    final Food returned = SyncPayload.food(<String, Object?>{
      ...payload,
      'id': 'local-3',
      'name': 'Lettuce',
    });
    expect(returned.externalRef, 'fdc:169248');
  });

  test('an older row without the column reads as null, not a crash', () {
    // Rule 9: two phones can be on different builds. A row written by a build
    // that has never heard of this column still has to load.
    final Food returned = SyncPayload.food(<String, Object?>{
      'id': 'local-4',
      'name': 'Lettuce',
    });

    expect(returned.externalRef, isNull);
  });
}

extension on Food {
  /// `Food` has no `copyWith`, and adding one for a test would be a bigger
  /// change than the test.
  Food copyWithExternalRef(String ref) => Food(
    id: id,
    name: name,
    servingOptions: servingOptions,
    source: source,
    householdId: householdId,
    brand: brand,
    barcode: barcode,
    externalRef: ref,
  );
}
