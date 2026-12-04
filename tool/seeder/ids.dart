import 'package:uuid/uuid.dart';

/// Deterministic ids for seeded rows.
///
/// Two properties are load-bearing, and they are different properties.
///
/// **Idempotence.** Re-running a batch must update its own rows rather than
/// add a second copy of every food. uuid5 over a fixed namespace gives the
/// same id for the same product every time, which is the precedent already
/// set by `supabase/migrations/20260905150000_chipotle_components.sql`
/// ("Ids are uuid5 under a fixed namespace, so this file is reproducible").
///
/// **Never landing on a row somebody else owns.** Everything the app creates
/// comes from `gen_random_uuid()`, which is uuid4. A uuid5 and a uuid4 differ
/// in the version nibble, so a seeded id can never collide with a food you
/// made on a phone — which matters because `upsert_food` overwrites a row
/// wholesale and deletes its serving options first.
abstract final class SeedIds {
  /// Fixed and never regenerated: changing it orphans every row ever seeded.
  static const String namespace = '6f1b0d4e-9c7a-5f3b-8a21-0d6e4c2b7f90';

  static const Uuid _uuid = Uuid();

  /// The id for a food.
  ///
  /// Keyed on the barcode when there is one, because that is what actually
  /// identifies the product — the same can relabelled "Del Monte Corn, Whole
  /// Kernel" should stay one food. Without a barcode the key is the brand,
  /// name and pack together, since a 15.25 oz can and a 29 oz can of the
  /// same thing are two foods, not one.
  static String food({
    String? barcode,
    String? brand,
    required String name,
    String? pack,
  }) {
    final String key = (barcode != null && barcode.trim().isNotEmpty)
        ? 'barcode:${_norm(barcode)}'
        : 'product:${_norm(brand ?? '')}|${_norm(name)}|${_norm(pack ?? '')}';
    return _uuid.v5(namespace, key);
  }

  /// The id for one of a food's serving options.
  ///
  /// Derived from the food id and the serving's label so a re-run reuses the
  /// same rows. It has to be stable for a second reason: a reviewed package
  /// relationship names its serving by id, and an id that moved would leave
  /// that relationship pointing at nothing and quietly stop answering "2
  /// cans".
  static String serving({required String foodId, required String label}) =>
      _uuid.v5(namespace, 'serving:$foodId:${_norm(label)}');

  /// True when [id] was produced here rather than by the app.
  ///
  /// uuid5 sets the version nibble to 5; `gen_random_uuid()` sets it to 4.
  /// The writer uses this to refuse to touch a row it did not create.
  static bool isSeeded(String id) {
    final String value = id.trim().toLowerCase();
    if (value.length != 36) return false;
    return value[14] == '5';
  }

  static String _norm(String raw) =>
      raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}
