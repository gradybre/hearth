import 'package:supabase/supabase.dart';

import '../../domain/format/quantity_format.dart';
import '../../domain/models/food.dart';
import '../../domain/models/macros.dart';
import '../../domain/parsing/pack_size.dart';
import '../../domain/parsing/serving_label.dart';
import '../../domain/units/quantity.dart';
import '../../domain/units/unit.dart';
import 'nutrition_source.dart';

/// USDA FoodData Central, reached through an Edge Function (spec §5.5).
///
/// The third link in the chain, and the only one that cannot be called
/// directly: FDC requires an API key, and a key in the client is a key anyone
/// can pull out of the app bundle (CLAUDE.md §8.1). The function holds the key
/// and this asks the function.
///
/// It also means USDA's response shape is parsed server-side, so a change
/// there is a redeploy rather than an App Store release. What arrives here is
/// already the small stable shape the function promises.
class UsdaNutritionSource implements NutritionSource {
  UsdaNutritionSource(this._client);

  static const String functionName = 'usda-lookup';

  final SupabaseClient _client;

  @override
  String get displayName => 'USDA';

  @override
  Future<NutritionMatch?> byBarcode(String barcode) async {
    final String code = barcode.trim();
    if (code.isEmpty) return null;

    final List<NutritionMatch> matches = await _invoke(<String, Object?>{
      'barcode': code,
    });
    return matches.isEmpty ? null : matches.first;
  }

  @override
  Future<List<NutritionMatch>> search(String query, {int limit = 20}) async {
    final String needle = query.trim();
    if (needle.isEmpty) return const <NutritionMatch>[];

    return _invoke(<String, Object?>{'query': needle, 'limit': limit});
  }

  Future<List<NutritionMatch>> _invoke(Map<String, Object?> body) async {
    // Only the call itself. A function that answers and is then misread is a
    // bug in this file, and wrapping the parsing in the same catch is how
    // such a bug comes out looking like an empty shelf for ever.
    final FunctionResponse response;
    try {
      response = await _client.functions.invoke(functionName, body: body);
    } on Object catch (error) {
      // Being unreachable must not stop the chain — standing in a supermarket
      // aisle is the worst possible place to be shown a network error — but it
      // is not the same thing as this food not existing, and the caller is the
      // one that gets to decide what to do about the difference.
      //
      // Anything non-2xx arrives here too: `invoke` throws
      // `FunctionsHttpException` rather than handing back a body. That covers
      // the missing-API-key 500 and the 502 the function returns when both of
      // its FDC passes fail.
      throw NutritionSourceUnavailable('$error');
    }

    // The envelope, not the contents. `invoke` only throws on a non-2xx
    // status, so a 200 whose body never came from this function at all — a
    // captive portal's sign-in page, a proxy answering with nothing — arrives
    // here as a String rather than a Map, which is routine for a phone on
    // shop wifi. That is not the function answering with nothing; it is
    // something else answering instead, and reading it as an empty shelf is
    // the exact bug this file was changed to remove.
    //
    // It also keeps one network fault from getting two different answers: a
    // body labelled JSON that does not parse already arrives as a throw
    // (`functions_client` rethrows the `FormatException` on a success
    // status), so a body that is not the contract has to be unreachable too.
    // A row that is individually unreadable is a different matter and still
    // just a dropped row — see [_toMatch].
    final Object? data = response.data;
    if (data is! Map) {
      throw NutritionSourceUnavailable(
        'answered 200 with a ${data.runtimeType}, not an object',
      );
    }

    final Object? matches = data['matches'];
    if (matches is! List) {
      throw const NutritionSourceUnavailable('answered without a match list');
    }

    return <NutritionMatch>[
      for (final Object? raw in matches)
        if (raw is Map)
          if (_toMatch(raw) case final NutritionMatch m) m,
    ];
  }

  NutritionMatch? _toMatch(Map<Object?, Object?> json) {
    final String name = '${json['name'] ?? ''}'.trim();
    if (name.isEmpty) return null;

    final Object? per100 = json['per_100g'];
    if (per100 is! Map) return null;

    final double? kcal = _number(per100['kcal']);
    if (kcal == null) return null;

    final Macros per100g = Macros(
      kcal: kcal,
      proteinG: _number(per100['protein_g']) ?? 0,
      carbG: _number(per100['carb_g']) ?? 0,
      fatG: _number(per100['fat_g']) ?? 0,
      // No fallback. USDA reports fiber in grams and sodium and cholesterol
      // in milligrams — Hearth's own units — so a value passes through and an
      // absence stays an absence (spec §5.6).
      fiberG: _number(per100['fiber_g']),
      sodiumMg: _number(per100['sodium_mg']),
      cholesterolMg: _number(per100['cholesterol_mg']),
    );

    final String id = '${json['fdc_id'] ?? ''}'.trim();
    final String? barcode = _text(json['barcode']);

    return NutritionMatch(
      food: Food(
        // Keyed by FDC id: the same food found twice is one food, and USDA's
        // id is the only thing here guaranteed stable.
        id: 'usda:$id',
        // The provenance, kept where the local id cannot carry it: this
        // food is about to be saved under a fresh UUID, and without
        // this the FDC record it came from is gone for good.
        externalRef: id.isEmpty ? null : 'fdc:$id',
        name: name,
        brand: _text(json['brand']),
        barcode: barcode,
        source: FoodSource.usda,
        // What the package holds, which is a different question from what a
        // serving is — and the one a shopping list needs, because a jar is
        // bought whole. The same parser Open Food Facts feeds, reading the
        // same prose: without it the list said "4 lb" of a sauce sold in
        // 24-ounce jars, which is arithmetically perfect and useless at a
        // shelf (spec §5.7). Anything it cannot read is null rather than a
        // guess — a wrong pack size does not fail loudly, it quietly buys the
        // wrong amount.
        packSize: parsePackSize('${json['pack_size'] ?? ''}'),
        // The pack's own serving leads, for the same reason it does in Open
        // Food Facts: `Food.defaultServing` is whatever comes first, and what
        // a log defaults to should be the number written on the box.
        servingOptions: <ServingOption>[
          ...?_packServing(json, per100g, id),
          ServingOption(
            id: 'usda:$id:100g',
            label: '100 g',
            amount: Quantity.of(100, Units.gram),
            macros: per100g,
            isReference: true,
          ),
        ],
      ),
      source: FoodSource.usda,
      confidence: _number(json['confidence']) ?? 0.5,
      isGeneric: _genericDataTypes.contains(_text(json['data_type'])),
    );
  }

  /// USDA's curated whole foods, as against its branded catalogue.
  ///
  /// Foundation and SR Legacy are the laboratory and legacy reference data;
  /// the survey set is what FNDDS uses to describe what people actually eat.
  /// None of them is a product on a shelf, which is what makes them the right
  /// answer to a recipe's "red bell pepper".
  static const Set<String> _genericDataTypes = <String>{
    'Foundation',
    'SR Legacy',
    'Survey (FNDDS)',
  };

  /// The pack's own serving, when the function found one in grams.
  ///
  /// The label's own measure is recovered as a real quantity rather than left
  /// as prose. USDA reports the weight — `serving_grams` — and states the
  /// household measure separately as "2 Tbsp"; keeping only the grams meant a
  /// food saved from here could never be used against a recipe line written in
  /// tablespoons, and every screen showed a weight nobody measures out. Both
  /// options are offered, the measurable one first, so `defaultServing` is the
  /// number written on the box (see [servingAmountFor]).
  List<ServingOption>? _packServing(
    Map<Object?, Object?> json,
    Macros per100g,
    String id,
  ) {
    final double? grams = _number(json['serving_grams']);
    if (grams == null || grams <= 0) return null;

    final String? stated = _text(json['serving_label']);
    final Macros macros = per100g.scaledBy(grams / 100);
    final Quantity? measure = stated == null
        ? null
        : statedHouseholdMeasure(stated);

    return <ServingOption>[
      if (measure != null)
        ServingOption(
          id: 'usda:$id:stated',
          label: QuantityFormat.format(servingAmountFor(stated!, grams: grams)),
          amount: servingAmountFor(stated, grams: grams),
          macros: macros,
        ),
      ServingOption(
        id: 'usda:$id:serving',
        label: stated == null
            ? '${_trim(grams)} g'
            : '$stated (${_trim(grams)} g)',
        amount: Quantity.of(grams, Units.gram),
        macros: macros,
      ),
    ];
  }

  static String _trim(double value) =>
      value == value.roundToDouble() ? '${value.round()}' : '$value';

  static String? _text(Object? value) {
    final String text = '${value ?? ''}'.trim();
    return text.isEmpty ? null : text;
  }

  static double? _number(Object? value) => switch (value) {
    final num n => n.toDouble(),
    final String s => double.tryParse(s),
    _ => null,
  };
}
