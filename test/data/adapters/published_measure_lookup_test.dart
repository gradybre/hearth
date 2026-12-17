/// A published weight for an ingredient the kitchen knows nothing about.
///
/// The case this exists for is a food whose label states only "100 g": no
/// volume anywhere in its own data, so nothing can be derived, and no curated
/// row unless somebody has written one. These tests are mostly about what it
/// refuses to do — invent an id, offer a record that answers nothing, or let
/// a failed lookup cost the caller anything.
library;

import 'package:hearth/data/adapters/nutrition_source.dart';
import 'package:hearth/data/adapters/published_measure_lookup.dart';
import 'package:hearth/data/adapters/usda_portion_lookup.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:test/test.dart';

class _MockClient extends Mock implements SupabaseClient {}

class _MockFunctions extends Mock implements FunctionsClient {}

/// A catalogue that answers from a script, and counts what it was asked.
class _Catalogue implements NutritionSource {
  _Catalogue(this.results, {this.throws = false});

  final List<NutritionMatch> results;
  final bool throws;
  final List<String> queries = <String>[];

  @override
  String get displayName => 'Test catalogue';

  @override
  Future<NutritionMatch?> byBarcode(String barcode) async => null;

  @override
  Future<List<NutritionMatch>> search(String query, {int limit = 20}) async {
    queries.add(query);
    if (throws) throw Exception('offline');
    return results.take(limit).toList();
  }
}

NutritionMatch _match(String name, {String? ref}) => NutritionMatch(
  food: Food(
    id: 'f-$name',
    householdId: null,
    name: name,
    source: FoodSource.usda,
    externalRef: ref,
    servingOptions: const <ServingOption>[],
  ),
  source: FoodSource.usda,
  confidence: 0.9,
);

/// The half-and-half record as FDC states it: a cup and a tbsp.
Map<String, Object?> _payload(Map<int, List<Map<String, Object?>>> byId) =>
    <String, Object?>{
      'portions': <String, Object?>{
        for (final MapEntry<int, List<Map<String, Object?>>> e in byId.entries)
          '${e.key}': e.value,
      },
    };

Map<String, Object?> _row(num grams, String modifier) => <String, Object?>{
  'amount': 1,
  'gram_weight': grams,
  'modifier': modifier,
  'measure_unit': 'undetermined',
};

void main() {
  late _MockClient client;
  late _MockFunctions functions;
  late List<List<int>> asked;
  late Map<String, Object?> payload;
  late bool failing;

  setUp(() {
    client = _MockClient();
    functions = _MockFunctions();
    asked = <List<int>>[];
    payload = const <String, Object?>{};
    failing = false;
    when(() => client.functions).thenReturn(functions);
    when(() => functions.invoke(any(), body: any(named: 'body')))
        .thenAnswer((Invocation call) async {
          final Map<String, Object?> body =
              call.namedArguments[#body]! as Map<String, Object?>;
          asked.add(<int>[...(body['fdcIds']! as List<Object?>).cast<int>()]);
          if (failing) throw Exception('unreachable');
          return FunctionResponse(data: payload, status: 200);
        });
  });

  PublishedMeasureLookup build(_Catalogue catalogue) => PublishedMeasureLookup(
    catalogue: catalogue,
    portions: UsdaPortionLookup(client),
  );

  group('it answers the line, not the packet', () {
    test('a cup line finds the record that states a cup', () async {
      payload = _payload(<int, List<Map<String, Object?>>>{
        171255: <Map<String, Object?>>[_row(242, 'cup'), _row(15, 'tbsp')],
      });
      final _Catalogue catalogue = _Catalogue(<NutritionMatch>[
        _match('Cream, fluid, half and half', ref: 'fdc:171255'),
      ]);

      final List<PublishedMeasureCandidate> found = await build(catalogue)
          .forIngredient('half-and-half', unit: Units.cup);

      expect(found, hasLength(1));
      expect(found.single.recordName, 'Cream, fluid, half and half');
      expect(found.single.locator, 'fdc:171255');
      // Only the cup row: the tbsp row answers a different question.
      expect(found.single.measures, hasLength(1));
      expect(found.single.measures.single.grams, 242);
      // Searched for the recipe's words, not a food's name.
      expect(catalogue.queries.single, 'half-and-half');
    });

    test('a record stating no measure in that unit is not offered', () async {
      payload = _payload(<int, List<Map<String, Object?>>>{
        1: <Map<String, Object?>>[_row(28, 'oz')],
      });
      final List<PublishedMeasureCandidate> found = await build(
        _Catalogue(<NutritionMatch>[_match('Something', ref: 'fdc:1')]),
      ).forIngredient('something', unit: Units.cup);

      // Offering it would be offering a row that cannot be tapped.
      expect(found, isEmpty);
    });

    test('a match with no locator is never guessed at', () async {
      final _Catalogue catalogue = _Catalogue(<NutritionMatch>[
        _match('Half and half', ref: null),
        _match('Half and half, store brand', ref: 'off:12345'),
      ]);

      final List<PublishedMeasureCandidate> found = await build(catalogue)
          .forIngredient('half and half', unit: Units.cup);

      expect(found, isEmpty);
      // And nothing was asked of the portions endpoint at all.
      expect(asked, isEmpty);
    });
  });

  group('failing costs the caller nothing', () {
    test('a catalogue that cannot be reached returns no candidates', () async {
      final List<PublishedMeasureCandidate> found = await build(
        _Catalogue(<NutritionMatch>[], throws: true),
      ).forIngredient('half and half', unit: Units.cup);

      expect(found, isEmpty);
    });

    test('a portions endpoint that fails returns no candidates', () async {
      failing = true;
      final List<PublishedMeasureCandidate> found = await build(
        _Catalogue(<NutritionMatch>[_match('X', ref: 'fdc:9')]),
      ).forIngredient('x', unit: Units.cup);

      expect(found, isEmpty);
    });

    test('an empty ingredient asks nothing', () async {
      final _Catalogue catalogue = _Catalogue(<NutritionMatch>[]);
      final List<PublishedMeasureCandidate> found = await build(catalogue)
          .forIngredient('   ', unit: Units.cup);

      expect(found, isEmpty);
      expect(catalogue.queries, isEmpty);
    });
  });

  group('it stays a question with an answer', () {
    test('the same record twice is asked about once', () async {
      payload = _payload(<int, List<Map<String, Object?>>>{
        5: <Map<String, Object?>>[_row(100, 'cup')],
      });
      final List<PublishedMeasureCandidate> found = await build(
        _Catalogue(<NutritionMatch>[
          _match('A', ref: 'fdc:5'),
          _match('B', ref: 'fdc:5'),
        ]),
      ).forIngredient('a', unit: Units.cup);

      expect(found, hasLength(1));
      expect(asked.single, <int>[5]);
    });

    test('no more records than a person can choose between', () async {
      final List<NutritionMatch> many = <NutritionMatch>[
        for (int i = 1; i <= 12; i++) _match('Record $i', ref: 'fdc:$i'),
      ];
      payload = _payload(<int, List<Map<String, Object?>>>{
        for (int i = 1; i <= 12; i++)
          i: <Map<String, Object?>>[_row(100 + i, 'cup')],
      });

      final List<PublishedMeasureCandidate> found = await build(
        _Catalogue(many),
      ).forIngredient('record', unit: Units.cup);

      expect(
        found.length,
        lessThanOrEqualTo(PublishedMeasureLookup.maxCandidates),
      );
      expect(
        asked.single.length,
        lessThanOrEqualTo(PublishedMeasureLookup.maxCandidates),
      );
    });
  });
}
