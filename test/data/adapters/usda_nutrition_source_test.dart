import 'package:hearth/data/adapters/nutrition_source.dart';
import 'package:hearth/data/adapters/usda_nutrition_source.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:test/test.dart';

class _MockClient extends Mock implements SupabaseClient {}

class _MockFunctions extends Mock implements FunctionsClient {}

/// USDA reached through its Edge Function (spec §5.5).
///
/// The function's response shape is the contract; this is where a change to it
/// should be felt, rather than in whatever screen happens to show the food.
UsdaNutritionSource sourceReturning(Map<String, Object?> payload) {
  final _MockClient client = _MockClient();
  final _MockFunctions functions = _MockFunctions();

  when(() => client.functions).thenReturn(functions);
  when(() => functions.invoke(any(), body: any(named: 'body')))
      .thenAnswer((_) async => FunctionResponse(data: payload, status: 200));

  return UsdaNutritionSource(client);
}

/// A function whose 2xx body is not the contract.
///
/// `invoke` only throws on a non-2xx status, so a 200 carrying something the
/// function never sent — a captive portal's sign-in page, a proxy answering
/// with nothing — arrives as a perfectly ordinary [FunctionResponse] whose
/// `data` is a String.
UsdaNutritionSource sourceReturningData(Object? data) {
  final _MockClient client = _MockClient();
  final _MockFunctions functions = _MockFunctions();

  when(() => client.functions).thenReturn(functions);
  when(() => functions.invoke(any(), body: any(named: 'body')))
      .thenAnswer((_) async => FunctionResponse(data: data, status: 200));

  return UsdaNutritionSource(client);
}

/// A function that fails the way the real one does.
///
/// `functions.invoke` throws rather than handing back a body for anything
/// non-2xx, so the missing-key 500 and the 502 the function returns when both
/// of its FDC passes fail both arrive as an exception.
UsdaNutritionSource sourceThrowing(Object error) {
  final _MockClient client = _MockClient();
  final _MockFunctions functions = _MockFunctions();

  when(() => client.functions).thenReturn(functions);
  when(() => functions.invoke(any(), body: any(named: 'body')))
      .thenThrow(error);

  return UsdaNutritionSource(client);
}

Map<String, Object?> aHit({
  String? servingLabel,
  double servingGrams = 28,
  String? dataType,
  Object? fiber,
  Object? sodium,
  Object? cholesterol,
  Object? packSize,
}) => <String, Object?>{
  'matches': <Object?>[
    <String, Object?>{
      'fdc_id': '123',
      'name': 'Cheddar cheese',
      'data_type': ?dataType,
      'per_100g': <String, Object?>{
        'kcal': 400,
        'protein_g': 25,
        'carb_g': 1.3,
        'fat_g': 33,
        'fiber_g': ?fiber,
        'sodium_mg': ?sodium,
        'cholesterol_mg': ?cholesterol,
      },
      'serving_grams': servingGrams,
      'serving_label': ?servingLabel,
      'pack_size': ?packSize,
    },
  ],
};

void main() {
  group('which side of USDA an answer came from', () {
    // Two datasets in one API: a couple of thousand curated whole foods and
    // about two million branded labels. Which one answered decides whether
    // this is an ingredient or a packet, and only the function can say.
    test('a curated food is a plain ingredient', () async {
      final List<NutritionMatch> matches = await sourceReturning(
        aHit(dataType: 'SR Legacy'),
      ).search('cheddar');

      expect(matches.single.isGeneric, isTrue);
    });

    test('a branded label is not', () async {
      final List<NutritionMatch> matches = await sourceReturning(
        aHit(dataType: 'Branded'),
      ).search('cheddar');

      expect(matches.single.isGeneric, isFalse);
    });

    test('a function that has not said yet is treated as a packet', () async {
      // Fail towards the status quo: an older deployment says nothing, and
      // nothing must not read as "this is the ingredient you wanted".
      final List<NutritionMatch> matches = await sourceReturning(aHit())
          .search('cheddar');

      expect(matches.single.isGeneric, isFalse);
    });
  });

  test('the measure the box states leads, not the metric weight', () async {
    // The function reports the weight and states the household measure
    // separately. Keeping only the weight meant a food saved from here could
    // never be used against a recipe line written in cups, and every screen
    // showed a number nobody measures out.
    final List<NutritionMatch> matches = await sourceReturning(
      aHit(servingLabel: '1/4 cup'),
    ).search('cheddar');

    final ServingOption serving = matches.single.food.defaultServing!;
    expect(serving.amount.kind, UnitKind.volume);
    expect(serving.amount.amountIn(Units.cup), closeTo(0.25, 1e-12));
    expect(serving.label, '¼ cup');
    // Scaled from the per-100 g figures by the weight, not by the volume.
    expect(serving.macros.kcal, closeTo(112, 1e-9));
  });

  test('the metric weight is still offered underneath it', () async {
    final List<NutritionMatch> matches = await sourceReturning(
      aHit(servingLabel: '1/4 cup'),
    ).search('cheddar');

    final List<ServingOption> options = matches.single.food.servingOptions;
    expect(options.map((ServingOption o) => o.label), <String>[
      '¼ cup',
      '1/4 cup (28 g)',
      '100 g',
    ]);
  });

  test('a label naming nothing measurable leaves the grams alone', () async {
    final List<NutritionMatch> matches = await sourceReturning(
      aHit(servingLabel: '1 slice'),
    ).search('cheddar');

    final ServingOption serving = matches.single.food.defaultServing!;
    expect(serving.label, '1 slice (28 g)');
    expect(serving.amount.amountIn(Units.gram), closeTo(28, 1e-9));
  });

  test('no stated label at all is still a usable serving', () async {
    final List<NutritionMatch> matches = await sourceReturning(aHit())
        .search('cheddar');

    expect(matches.single.food.defaultServing!.label, '28 g');
  });

  group('the three minor nutrients (spec §5.6)', () {
    test('arrive in Hearth\'s own units, unconverted', () async {
      // USDA reports fiber in grams and the other two in milligrams, which is
      // exactly how Hearth stores them — unlike Open Food Facts, which sends
      // grams for all three. Nothing is scaled here, and this says so.
      final UsdaNutritionSource usda = sourceReturning(
        aHit(fiber: 0, sodium: 653, cholesterol: 105),
      );
      final List<NutritionMatch> matches = await usda.search('cheddar');
      final Macros per100g = matches.single.food.servingOptions.last.macros;

      expect(per100g.sodiumMg, 653);
      expect(per100g.cholesterolMg, 105);
      // Cheddar genuinely has no fiber, and USDA says so with a zero.
      expect(per100g.fiberG, 0);
    });

    test('a hit that reports none of them leaves all three unknown', () async {
      final UsdaNutritionSource usda = sourceReturning(aHit());
      final List<NutritionMatch> matches = await usda.search('cheddar');
      final Macros per100g = matches.single.food.servingOptions.last.macros;

      expect(per100g.fiberG, isNull);
      expect(per100g.sodiumMg, isNull);
      expect(per100g.cholesterolMg, isNull);
      expect(per100g.kcal, 400);
    });
  });

  group('what the whole package holds (spec §5.7)', () {
    // A weight tells you nothing at a shelf stacked with jars, so the shopping
    // list counts packs — "3 × 24 oz" — and it can only do that for a food
    // that knows its own pack size. Open Food Facts has supplied one for a
    // while; USDA's branded labels carry `packageWeight` and the function now
    // passes it on.
    test('a stated pack size becomes a real quantity', () async {
      final List<NutritionMatch> matches = await sourceReturning(
        aHit(packSize: '24 oz'),
      ).search('marinara');

      expect(matches.single.food.packSize, Quantity.of(24, Units.ounce));
    });

    test('a function that has not said leaves it unknown', () async {
      // An older deployment sends no `pack_size` at all, and the shopping list
      // falls back to the weight it already had rather than inventing a pack.
      final List<NutritionMatch> matches = await sourceReturning(aHit())
          .search('cheddar');

      expect(matches.single.food.packSize, isNull);
    });

    test('an unreadable pack size is null, not a guess', () async {
      // A wrong pack size does not fail loudly — it silently buys the wrong
      // amount — so anything the shared parser cannot read stays absent.
      for (final Object raw in <Object>['', '   ', 'family size', 'oz']) {
        final List<NutritionMatch> matches = await sourceReturning(
          aHit(packSize: raw),
        ).search('cheddar');

        expect(matches.single.food.packSize, isNull, reason: '"$raw"');
      }
    });
  });

  group('a function that cannot answer says so', () {
    // The regression. This returned an empty list, which the library shows as
    // "Nothing else found. Add it by hand and Hearth will keep it" — for
    // every food in USDA's catalogue, for as long as the key is missing, with
    // nothing anywhere saying the source was broken.
    test('a 500 is not an empty shelf', () {
      final UsdaNutritionSource source = sourceThrowing(
        const FunctionsHttpException(
          status: 500,
          reasonPhrase: 'Internal Server Error',
        ),
      );

      expect(
        source.search('cheddar'),
        throwsA(isA<NutritionSourceUnavailable>()),
      );
    });

    test('the 502 from both FDC passes failing is not an empty shelf', () {
      final UsdaNutritionSource source = sourceThrowing(
        const FunctionsHttpException(status: 502, reasonPhrase: 'Bad Gateway'),
      );

      expect(
        source.search('cheddar'),
        throwsA(isA<NutritionSourceUnavailable>()),
      );
    });

    test('an unreachable network is not an empty shelf', () {
      // What the client throws when the request never left the machine.
      final UsdaNutritionSource source = sourceThrowing(
        const FunctionsFetchException(reasonPhrase: 'no route to host'),
      );

      expect(
        source.byBarcode('5000157024671'),
        throwsA(isA<NutritionSourceUnavailable>()),
      );
    });

    test('the reason is carried, and is never the user-facing text', () async {
      final UsdaNutritionSource source = sourceThrowing(
        const FunctionsHttpException(
          status: 500,
          reasonPhrase: 'Internal Server Error',
        ),
      );

      // What a screen shows is the source's own name; `reason` is third-party
      // text of unknown shape, kept for the console.
      expect(source.displayName, 'USDA');
      await expectLater(
        source.search('cheddar'),
        throwsA(
          isA<NutritionSourceUnavailable>().having(
            (NutritionSourceUnavailable e) => e.reason,
            'reason',
            isNotEmpty,
          ),
        ),
      );
    });

    test(
      'a function that answers with nothing is still an empty shelf',
      () async {
        // The distinction has to hold in both directions: a real "no results"
        // must not start throwing.
        final UsdaNutritionSource source = sourceReturning(<String, Object?>{
          'matches': <Object?>[],
        });

        expect(await source.search('nothing like this exists'), isEmpty);
      },
    );

    test('a body without a match list is not an empty shelf', () async {
      // Rewritten deliberately. This used to assert the opposite — that a
      // body which is not the contract reads as "asked and has nothing" —
      // on the reasoning that the function had answered. But a 200 whose
      // body is not the contract is not this function's answer at all, and
      // calling it an empty shelf is the defect this file exists to remove.
      final UsdaNutritionSource source = sourceReturning(<String, Object?>{
        'matches': 'not a list',
      });

      await expectLater(
        source.search('cheddar'),
        throwsA(isA<NutritionSourceUnavailable>()),
      );
    });

    test('a sign-in page answering 200 is not an empty shelf', () async {
      // Shop wifi. The portal answers every request with HTML and a 200, so
      // `data` is a String. Read as a miss, this told the user that every
      // food in USDA's catalogue does not exist.
      final UsdaNutritionSource source = sourceReturningData(
        '<html><body>Sign in to continue</body></html>',
      );

      await expectLater(
        source.search('cheddar'),
        throwsA(isA<NutritionSourceUnavailable>()),
      );
    });

    test('an empty body answering 200 is not an empty shelf', () async {
      // `functions_client` hands back "" for a JSON response with no bytes.
      final UsdaNutritionSource source = sourceReturningData('');

      await expectLater(
        source.byBarcode('048707820026'),
        throwsA(isA<NutritionSourceUnavailable>()),
      );
    });

    test('the same network fault is not answered two different ways', () async {
      // A body labelled JSON that does not parse already arrives as a throw
      // from the client. A body that is not the contract has to be the same
      // kind of answer, or one captive portal is a miss and another is an
      // outage depending only on a content-type header.
      final UsdaNutritionSource portal = sourceReturningData('<html></html>');
      final UsdaNutritionSource mangled = sourceThrowing(
        const FormatException('Unexpected character'),
      );

      await expectLater(
        portal.search('cheddar'),
        throwsA(isA<NutritionSourceUnavailable>()),
      );
      await expectLater(
        mangled.search('cheddar'),
        throwsA(isA<NutritionSourceUnavailable>()),
      );
    });
  });
}
