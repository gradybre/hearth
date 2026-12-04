import 'package:hearth/data/mappers/food_payload.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/models/package_nutrition.dart';
import 'package:hearth/domain/units/mass_display_mode.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:supabase/supabase.dart';

/// Everything the seeder needs from the server, behind an interface.
///
/// The planner and the verifier are pure and testable without this; the
/// interface is here so the CLI's own paths can be exercised against a fake
/// rather than against the household's database.
abstract interface class SeedGateway {
  /// The household the signed-in user belongs to.
  Future<String> householdId();

  /// The library as it stands. Read-only.
  Future<List<Food>> library();

  /// Writes one food through the same RPC the phones use.
  Future<void> upsertFood(Food food);
}

/// The real thing: signed in as a household member, writing through
/// `upsert_food` so RLS, household scoping and the package-nutrition
/// validation all apply exactly as they do for a phone.
///
/// There is deliberately no path here that takes a secret key, and no raw
/// SQL. Non-negotiables 1 and 2: the publishable key plus a real session is
/// the only way in, which means the database's own policies are what decide
/// whether a write is allowed, not this code's good intentions.
class SupabaseSeedGateway implements SeedGateway {
  SupabaseSeedGateway(this._client);

  final SupabaseClient _client;

  /// Signs in and returns a gateway, or throws with the reason.
  ///
  /// The password is passed straight through and never stored, logged or
  /// echoed. The CLI reads it from the environment or prompts for it with
  /// terminal echo off.
  static Future<SupabaseSeedGateway> signIn({
    required String url,
    required String publishableKey,
    required String email,
    required String password,
  }) async {
    final SupabaseClient client = SupabaseClient(url, publishableKey);
    final AuthResponse response = await client.auth.signInWithPassword(
      email: email,
      password: password,
    );
    if (response.user == null) {
      throw StateError('sign-in did not return a user');
    }
    return SupabaseSeedGateway(client);
  }

  @override
  Future<String> householdId() async {
    final String? userId = _client.auth.currentUser?.id;
    if (userId == null) throw StateError('not signed in');
    final Map<String, dynamic> row = await _client
        .from('profiles')
        .select('household_id')
        .eq('id', userId)
        .single();
    final String? household = row['household_id'] as String?;
    if (household == null) {
      throw StateError('this account is not in a household yet');
    }
    return household;
  }

  @override
  Future<List<Food>> library() async {
    // The same function the phones pull with, from the beginning of time.
    final List<dynamic> rows = await _client.rpc<List<dynamic>>(
      'changed_foods',
      params: <String, Object?>{
        'p_since': DateTime.utc(1970).toIso8601String(),
      },
    );
    return <Food>[
      for (final dynamic row in rows)
        _foodFrom(Map<String, dynamic>.from(row as Map<dynamic, dynamic>)),
    ];
  }

  @override
  Future<void> upsertFood(Food food) async {
    await _client.rpc<void>(
      'upsert_food',
      params: <String, Object?>{
        'p_food': FoodPayload.build(food, updatedAt: DateTime.now().toUtc()),
      },
    );
  }

  /// A row from `changed_foods` as a domain food.
  ///
  /// Only the fields the seeder reasons about: this is for deciding whether
  /// a row already exists and whether it changed, not for rendering.
  static Food _foodFrom(Map<String, dynamic> row) {
    final List<dynamic> servings =
        (row['serving_options'] as List<dynamic>?) ?? const <dynamic>[];
    return Food(
      id: '${row['id']}',
      householdId: row['household_id'] as String?,
      name: '${row['name'] ?? ''}',
      brand: row['brand'] as String?,
      storeTag: row['store_tag'] as String?,
      barcode: row['barcode'] as String?,
      packSize: _quantity(
        row['pack_canonical'],
        row['pack_kind'],
        row['pack_unit'],
      ),
      gramsPerMillilitre: (row['grams_per_millilitre'] as num?)?.toDouble(),
      source: FoodPayload.sourceFromSql('${row['source'] ?? 'manual'}'),
      macrosOverridden: row['macros_overridden'] == true,
      isDefault: row['is_default'] == true,
      isZeroCalorie: row['is_zero_calorie'] == true,
      isModifier: row['is_modifier'] == true,
      isDeleted: row['is_deleted'] == true,
      massDisplayMode: MassDisplayMode.fromStorage(
        row['mass_display_mode'] as String?,
      ),
      packageNutrition: row['package_nutrition'] == null
          ? null
          : PackageNutrition.fromJson(
              Map<String, dynamic>.from(
                row['package_nutrition'] as Map<dynamic, dynamic>,
              ),
            ),
      servingOptions: <ServingOption>[
        for (final dynamic s in servings)
          _serving(Map<String, dynamic>.from(s as Map<dynamic, dynamic>)),
      ],
    );
  }

  static ServingOption _serving(Map<String, dynamic> row) {
    final UnitKind kind = switch ('${row['amount_kind']}') {
      'volume' => UnitKind.volume,
      'count' => UnitKind.count,
      _ => UnitKind.mass,
    };
    return ServingOption(
      id: '${row['id']}',
      label: '${row['label'] ?? ''}',
      amount: Quantity.canonical(
        canonicalAmount: (row['amount_canonical'] as num?)?.toDouble() ?? 0,
        kind: kind,
        preferredUnit: row['amount_unit'] == null
            ? null
            : Units.byId('${row['amount_unit']}'),
      ),
      macros: Macros(
        kcal: (row['kcal'] as num?)?.toDouble() ?? 0,
        proteinG: (row['protein_g'] as num?)?.toDouble() ?? 0,
        carbG: (row['carb_g'] as num?)?.toDouble() ?? 0,
        fatG: (row['fat_g'] as num?)?.toDouble() ?? 0,
        fiberG: (row['fiber_g'] as num?)?.toDouble(),
        sodiumMg: (row['sodium_mg'] as num?)?.toDouble(),
        cholesterolMg: (row['cholesterol_mg'] as num?)?.toDouble(),
      ),
    );
  }

  static Quantity? _quantity(Object? canonical, Object? kind, Object? unit) {
    if (canonical == null || kind == null) return null;
    return Quantity.canonical(
      canonicalAmount: (canonical as num).toDouble(),
      kind: switch ('$kind') {
        'volume' => UnitKind.volume,
        'count' => UnitKind.count,
        _ => UnitKind.mass,
      },
      preferredUnit: unit == null ? null : Units.byId('$unit'),
    );
  }
}
