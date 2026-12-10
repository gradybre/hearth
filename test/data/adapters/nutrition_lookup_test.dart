import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/adapters/nutrition_lookup.dart';
import 'package:hearth/data/adapters/nutrition_source.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

Food aFood({
  required String id,
  required String name,
  String? barcode,
  FoodSource source = FoodSource.manual,
}) => Food(
  id: id,
  name: name,
  barcode: barcode,
  source: source,
  servingOptions: <ServingOption>[
    ServingOption(
      id: '$id:100g',
      label: '100 g',
      amount: Quantity.of(100, Units.gram),
      macros: const Macros(kcal: 100),
    ),
  ],
);

class StubSource implements NutritionSource {
  StubSource(
    this.displayName, {
    this.barcodeHit,
    this.results = const [],
    this.unavailable = false,
  });

  @override
  final String displayName;

  final NutritionMatch? barcodeHit;
  final List<NutritionMatch> results;

  /// Stands in for a source that cannot answer: a 500 from the Edge Function,
  /// a timeout, a rate limit. Distinct from a stub with no results, which is
  /// a source that answered and has nothing.
  final bool unavailable;

  int barcodeCalls = 0;
  int searchCalls = 0;

  @override
  Future<NutritionMatch?> byBarcode(String barcode) async {
    barcodeCalls++;
    if (unavailable) throw const NutritionSourceUnavailable('stub is down');
    return barcodeHit;
  }

  @override
  Future<List<NutritionMatch>> search(String query, {int limit = 20}) async {
    searchCalls++;
    if (unavailable) throw const NutritionSourceUnavailable('stub is down');
    return results;
  }
}

/// A source that answers differently depending on the form of the number.
///
/// Both forms of a UPC-A are asked about separately, and a host can fail on
/// one and answer on the other — a rate limit lands on a single request, not
/// on a product.
class VariantSource implements NutritionSource {
  VariantSource(this.displayName, {required this.downFor, this.hitFor});

  @override
  final String displayName;

  /// The exact codes this source cannot answer about.
  final Set<String> downFor;

  /// The code it holds, if any.
  final String? hitFor;

  final List<String> asked = <String>[];

  @override
  Future<NutritionMatch?> byBarcode(String barcode) async {
    asked.add(barcode);
    if (downFor.contains(barcode)) {
      throw const NutritionSourceUnavailable('rate limited on this one');
    }
    if (barcode == hitFor) {
      final Food food = aFood(
        id: 'off:$barcode',
        name: 'Baked beans',
        barcode: barcode,
        source: FoodSource.openFoodFacts,
      );
      return NutritionMatch(food: food, source: food.source, confidence: 1);
    }
    return null;
  }

  @override
  Future<List<NutritionMatch>> search(String query, {int limit = 20}) async =>
      const <NutritionMatch>[];
}

/// A source that throws something that is *not* an availability problem.
class BrokenSource implements NutritionSource {
  @override
  String get displayName => 'Broken';

  @override
  Future<NutritionMatch?> byBarcode(String barcode) async =>
      throw StateError('a bug, not a network');

  @override
  Future<List<NutritionMatch>> search(String query, {int limit = 20}) async =>
      throw StateError('a bug, not a network');
}

NutritionMatch match(Food food, {double confidence = 1}) =>
    NutritionMatch(food: food, source: food.source, confidence: confidence);

void main() {
  searchTests();
  redBellPepperTests();
  unavailableTests();

  group('the chain stops at the first answer', () {
    test('the library wins, and nothing else is even asked', () async {
      // A food this household has already corrected must outrank a
      // stranger's version of it, and asking further could only produce a
      // worse answer.
      final StubSource library = StubSource(
        'Your library',
        barcodeHit: match(aFood(id: 'mine', name: 'My oats', barcode: '1')),
      );
      final StubSource off = StubSource(
        'Open Food Facts',
        barcodeHit: match(
          aFood(id: 'off:1', name: 'Their oats', barcode: '1'),
          confidence: 0.9,
        ),
      );

      final NutritionMatch? found = (await NutritionLookup(<NutritionSource>[
        library,
        off,
      ]).byBarcode('1')).match;

      expect(found!.food.name, 'My oats');
      expect(off.barcodeCalls, 0);
    });

    test('a library miss hands off to the next source', () async {
      final StubSource library = StubSource('Your library');
      final StubSource off = StubSource(
        'Open Food Facts',
        barcodeHit: match(aFood(id: 'off:1', name: 'Their oats', barcode: '1')),
      );

      final NutritionMatch? found = (await NutritionLookup(<NutritionSource>[
        library,
        off,
      ]).byBarcode('1')).match;

      expect(found!.food.name, 'Their oats');
      expect(library.barcodeCalls, 1);
    });

    test('nobody knowing it is null, not an error', () async {
      // The manual-entry path is a first-class outcome, not a failure.
      final NutritionLookup lookup = NutritionLookup(<NutritionSource>[
        StubSource('Your library'),
        StubSource('Open Food Facts'),
      ]);

      expect((await lookup.byBarcode('nope')).match, isNull);
    });
  });

  group('search gathers from everywhere', () {
    test('the household\'s own results come first', () async {
      final NutritionLookup lookup = NutritionLookup(<NutritionSource>[
        StubSource(
          'Your library',
          results: <NutritionMatch>[match(aFood(id: 'mine', name: 'Oats'))],
        ),
        StubSource(
          'Open Food Facts',
          results: <NutritionMatch>[match(aFood(id: 'off:9', name: 'Oats'))],
        ),
      ]);

      final List<NutritionMatch> results = (await lookup.search('oats'))
          .matches;
      expect(results.first.food.id, 'mine');
      expect(results, hasLength(2));
    });

    test('the same product from two sources is shown once', () async {
      // One thing to the person looking at it. The earlier — more trusted —
      // source is the one kept.
      final NutritionLookup lookup = NutritionLookup(<NutritionSource>[
        StubSource(
          'Your library',
          results: <NutritionMatch>[
            match(aFood(id: 'mine', name: 'My beans', barcode: '5')),
          ],
        ),
        StubSource(
          'Open Food Facts',
          results: <NutritionMatch>[
            match(aFood(id: 'off:5', name: 'Their beans', barcode: '5')),
          ],
        ),
      ]);

      final List<NutritionMatch> results = (await lookup.search('beans'))
          .matches;
      expect(results, hasLength(1));
      expect(results.single.food.name, 'My beans');
    });

    test('foods with no barcode are not collapsed together', () async {
      // Two hand-entered foods with no barcode are two different foods.
      final NutritionLookup lookup = NutritionLookup(<NutritionSource>[
        StubSource(
          'Your library',
          results: <NutritionMatch>[
            match(aFood(id: 'a', name: 'Porridge')),
            match(aFood(id: 'b', name: 'Porridge, made up')),
          ],
        ),
      ]);

      expect((await lookup.search('porridge')).matches, hasLength(2));
    });

    test('the limit is honoured across sources, not per source', () async {
      final NutritionLookup lookup = NutritionLookup(<NutritionSource>[
        StubSource(
          'Your library',
          results: <NutritionMatch>[
            match(aFood(id: 'a', name: 'One')),
            match(aFood(id: 'b', name: 'Two')),
          ],
        ),
        StubSource(
          'Open Food Facts',
          results: <NutritionMatch>[match(aFood(id: 'c', name: 'Three'))],
        ),
      ]);

      expect((await lookup.search('x', limit: 2)).matches, hasLength(2));
    });
  });

  group('what a scan result says about itself', () {
    test('a miss carries the barcode, so it can be added by hand', () async {
      const BarcodeResult result = BarcodeResult.miss('5000157024671');

      expect(result.isMiss, isTrue);
      expect(result.barcode, '5000157024671');
      expect(result.needsReview, isFalse);
    });

    test('a doubtful hit asks to be looked at', () {
      final BarcodeResult result = BarcodeResult.found(
        '5',
        match(aFood(id: 'off:5', name: 'Mystery'), confidence: 0.4),
      );

      expect(result.isMiss, isFalse);
      expect(result.needsReview, isTrue);
    });

    test('a confident hit does not', () {
      final BarcodeResult result = BarcodeResult.found(
        '5',
        match(aFood(id: 'off:5', name: 'Baked beans')),
      );
      expect(result.needsReview, isFalse);
    });
  });
}

/// Search across the chain, and the two ways it went wrong in the wild.
///
/// Searching "cheddar cheese" against the real sources returned bottled water
/// from Open Food Facts and nothing at all from USDA — which has excellent
/// cheese data. Both failures were in the chain, not the sources.
void searchTests() {
  Food named(String name, {String? brand, String id = 'x'}) => Food(
    id: id,
    name: name,
    brand: brand,
    source: FoodSource.openFoodFacts,
    servingOptions: <ServingOption>[
      ServingOption(
        id: '$id:100g',
        label: '100 g',
        amount: Quantity.of(100, Units.gram),
        macros: const Macros(kcal: 100),
      ),
    ],
  );

  group('search across the chain', () {
    test('one source cannot starve the others', () async {
      // Open Food Facts returns a full page for almost anything, which filled
      // the whole result quota and meant USDA — the better source for
      // unbranded staples — was never reached.
      final StubSource off = StubSource(
        'Open Food Facts',
        results: <NutritionMatch>[
          for (int i = 0; i < 20; i++)
            match(named('cheddar cheese $i', id: 'off-$i')),
        ],
      );
      final StubSource usda = StubSource(
        'USDA',
        results: <NutritionMatch>[
          match(named('Cheddar cheese, sharp', id: 'usda-1')),
        ],
      );

      final List<NutritionMatch> found = (await NutritionLookup(
        <NutritionSource>[off, usda],
      ).search('cheddar cheese')).matches;

      expect(
        found.map((NutritionMatch m) => m.food.id),
        contains('usda-1'),
        reason: 'USDA must be reachable however much Open Food Facts returns',
      );
    });

    test('the earlier source still leads', () async {
      final StubSource off = StubSource(
        'Open Food Facts',
        results: <NutritionMatch>[match(named('cheddar', id: 'off-1'))],
      );
      final StubSource usda = StubSource(
        'USDA',
        results: <NutritionMatch>[match(named('cheddar', id: 'usda-1'))],
      );

      final List<NutritionMatch> found = (await NutritionLookup(
        <NutritionSource>[off, usda],
      ).search('cheddar')).matches;

      expect(found.first.food.id, 'off-1');
    });

    test('a result that has nothing to do with the query is dropped', () async {
      // These are real answers Open Food Facts gave for "cheddar cheese".
      // Showing them costs the user the work of ignoring them, and makes the
      // search look broken when it is merely loose.
      final StubSource off = StubSource(
        'Open Food Facts',
        results: <NutritionMatch>[
          match(named('Cheddar', brand: 'Cathedral City', id: 'keep-1')),
          match(named('Eau minérale naturelle', brand: 'sidi ali', id: 'x-1')),
          match(named('Fromage Blanc Nature', id: 'x-2')),
        ],
      );

      final List<NutritionMatch> found = (await NutritionLookup(
        <NutritionSource>[off],
      ).search('cheddar cheese')).matches;

      expect(found.map((NutritionMatch m) => m.food.id), <String>['keep-1']);
    });

    test('a brand match counts as relevant', () async {
      final StubSource off = StubSource(
        'Open Food Facts',
        results: <NutritionMatch>[
          match(named('Mature slices', brand: 'Cathedral City', id: 'b-1')),
        ],
      );

      final List<NutritionMatch> found = (await NutritionLookup(
        <NutritionSource>[off],
      ).search('cathedral city')).matches;

      expect(found, hasLength(1));
    });

    test('the closest name comes first, not whatever arrived first', () async {
      // Source order alone decided this before, so the list was whatever Open
      // Food Facts happened to return followed by whatever USDA happened to
      // return — relevant after filtering, but in no order anyone could see a
      // reason for.
      final StubSource off = StubSource(
        'Open Food Facts',
        results: <NutritionMatch>[
          match(named('Rice with chicken broth', id: 'loose')),
          match(named('Chicken broth concentrate', id: 'prefix')),
          match(named('Chicken broth', id: 'exact')),
        ],
      );

      final List<NutritionMatch> found = (await NutritionLookup(
        <NutritionSource>[off],
      ).search('chicken broth')).matches;

      expect(found.map((NutritionMatch m) => m.food.id), <String>[
        'exact',
        'prefix',
        'loose',
      ]);
    });

    test("the household's own food stays on top regardless", () async {
      // Few, already vouched for, and burying one under a stranger's product
      // would undo the point of keeping a library.
      final StubSource library = StubSource(
        'Your library',
        results: <NutritionMatch>[
          NutritionMatch(
            food: named('Broth, the one we buy', id: 'ours'),
            source: FoodSource.manual,
            confidence: 1,
            fromLibrary: true,
          ),
        ],
      );
      final StubSource off = StubSource(
        'Open Food Facts',
        results: <NutritionMatch>[match(named('Chicken broth', id: 'theirs'))],
      );

      final List<NutritionMatch> found = (await NutritionLookup(
        <NutritionSource>[library, off],
      ).search('chicken broth')).matches;

      expect(found.first.food.id, 'ours');
    });

    test('a short query is not used to filter', () async {
      // "oat" would throw away "Oatly" for want of a word boundary.
      final StubSource off = StubSource(
        'Open Food Facts',
        results: <NutritionMatch>[match(named('Oatly Barista', id: 'o-1'))],
      );

      final List<NutritionMatch> found = (await NutritionLookup(
        <NutritionSource>[off],
      ).search('oat')).matches;

      expect(found, hasLength(1));
    });
  });
}

/// Searching for a plain ingredient and being shown snack food.
///
/// These are the names Open Food Facts and USDA really returned for "red bell
/// pepper", in the order they were shown: eight processed products above the
/// vegetable. Every one of them genuinely contains the words that were typed,
/// which is exactly why a name-similarity ranking put them on top.
void redBellPepperTests() {
  Food usda(String name, {String? brand, required String id}) => Food(
    id: id,
    name: name,
    brand: brand,
    source: FoodSource.usda,
    servingOptions: <ServingOption>[
      ServingOption(
        id: '$id:100g',
        label: '100 g',
        amount: Quantity.of(100, Units.gram),
        macros: const Macros(kcal: 100),
      ),
    ],
  );

  test('the vegetable comes before things made out of it', () async {
    final StubSource source = StubSource(
      'USDA',
      results: <NutritionMatch>[
        match(
          usda(
            'RED BELL PEPPER VEGGIE CHIPS, RED BELL PEPPER',
            brand: "Brad's Raw Chips, LLC",
            id: 'chips',
          ),
        ),
        match(
          usda(
            'RED BELL PEPPER & BASIL COUSCOUS, RED BELL PEPPER & BASIL',
            brand: 'Target Stores',
            id: 'couscous',
          ),
        ),
        match(
          usda(
            'Roasted Red Bell Pepper Strips',
            brand: 'Mezzetta',
            id: 'strips',
          ),
        ),
        match(
          usda(
            'CREAMY RED BELL PEPPER SAUCE, CREAMY RED BELL PEPPER',
            brand: 'Valley Fine Foods Company',
            id: 'sauce',
          ),
        ),
        match(
          usda(
            'ROASTED RED BELL PEPPER HUMMUS, ROASTED RED BELL PEPPER',
            brand: 'Roots Organic Gourmet',
            id: 'hummus',
          ),
        ),
        match(
          usda('FIORI, RED BELL PEPPER', brand: 'Harmons Inc', id: 'fiori'),
        ),
        match(usda('Peppers, red, cooked', id: 'cooked')),
        match(usda('Peppers, bell, red, raw', id: 'raw')),
        match(usda('Spices, pepper, red or cayenne', id: 'cayenne')),
      ],
    );

    final List<NutritionMatch> found = (await NutritionLookup(<NutritionSource>[
      source,
    ]).search('red bell pepper')).matches;

    expect(found.map((NutritionMatch m) => m.food.id).take(2), <String>[
      // Says every word that was typed, and is a pepper.
      'raw',
      // Says two of the three, and is also a pepper — which beats saying all
      // three about a bag of crisps.
      'cooked',
    ]);
    // Cayenne is a pepper too, but USDA files it as a spice and names it as
    // one, so it stays where a spice belongs: down with the products, not
    // between the vegetables.
    expect(
      found.map((NutritionMatch m) => m.food.id).take(2),
      isNot(contains('cayenne')),
    );
  });

  test('a plain ingredient breaks a tie with the packet of it', () async {
    // Both are cheddar cheese, worded identically and equally well. A recipe
    // asks for the ingredient, so that is what leads.
    final StubSource source = StubSource(
      'USDA',
      results: <NutritionMatch>[
        NutritionMatch(
          food: usda(
            'CHEDDAR CHEESE',
            brand: 'Kirkland Signature',
            id: 'packet',
          ),
          source: FoodSource.usda,
          confidence: 0.9,
        ),
        NutritionMatch(
          food: usda('Cheddar cheese', id: 'plain'),
          source: FoodSource.usda,
          confidence: 0.9,
          isGeneric: true,
        ),
      ],
    );

    final List<NutritionMatch> found = (await NutritionLookup(<NutritionSource>[
      source,
    ]).search('cheddar cheese')).matches;

    expect(found.first.food.id, 'plain');
  });
}

/// A source that could not be asked is not a source that had nothing.
///
/// The bug these cover shipped and sat there: with `USDA_FDC_API_KEY` unset
/// the function returns 500, the adapter turned that into an empty list, and
/// the library told the user "Nothing else found. Add it by hand" for every
/// food in USDA's catalogue, with nothing anywhere saying a source was down.
void unavailableTests() {
  group('a source that cannot answer is not a source with nothing', () {
    test(
      'its failure does not discard the results of the ones that worked',
      () async {
        // `Future.wait` abandons every result as soon as one future throws, so
        // this is the test that catches a catch placed around the wait rather
        // than inside each future.
        final StubSource off = StubSource(
          'Open Food Facts',
          results: <NutritionMatch>[
            match(aFood(id: 'off:1', name: 'Cheddar cheese')),
          ],
        );
        final StubSource usda = StubSource('USDA', unavailable: true);

        final SearchOutcome outcome = await NutritionLookup(<NutritionSource>[
          off,
          usda,
        ]).search('cheddar cheese');

        expect(outcome.matches, hasLength(1));
        expect(outcome.matches.single.food.name, 'Cheddar cheese');
        expect(outcome.unreachable, <String>['USDA']);
        expect(outcome.isPartial, isTrue);
      },
    );

    test('a page of results is still flagged partial', () async {
      // The case that looks fine and is not: branded hits with USDA down is a
      // list missing exactly the plain ingredients a recipe asks for.
      final SearchOutcome outcome = await NutritionLookup(<NutritionSource>[
        StubSource(
          'Open Food Facts',
          results: <NutritionMatch>[
            match(aFood(id: 'off:1', name: 'Cheddar cheese slices')),
          ],
        ),
        StubSource('USDA', unavailable: true),
      ]).search('cheddar cheese');

      expect(outcome.matches, isNotEmpty);
      expect(outcome.isPartial, isTrue);
    });

    test('everybody failing is not an empty shelf', () async {
      final SearchOutcome outcome = await NutritionLookup(<NutritionSource>[
        StubSource('Open Food Facts', unavailable: true),
        StubSource('USDA', unavailable: true),
      ]).search('cheddar cheese');

      expect(outcome.matches, isEmpty);
      // Both named, in chain order, so the screen can say which.
      expect(outcome.unreachable, <String>['Open Food Facts', 'USDA']);
      expect(outcome.isPartial, isTrue);
    });

    test('everybody answering with nothing is an empty shelf', () async {
      // The other half of the distinction. Without this the fix could report
      // every empty search as a failure, which is the same lie reversed.
      final SearchOutcome outcome = await NutritionLookup(<NutritionSource>[
        StubSource('Open Food Facts'),
        StubSource('USDA'),
      ]).search('cheddar cheese');

      expect(outcome.matches, isEmpty);
      expect(outcome.unreachable, isEmpty);
      expect(outcome.isPartial, isFalse);
    });

    test('a bug in a source is not relabelled as a network problem', () async {
      // Catching broadly here is how the original defect would grow back: a
      // parsing crash reported as "could not reach" is a message the user can
      // do nothing with, hiding a fault only the suite can catch.
      await expectLater(
        NutritionLookup(<NutritionSource>[BrokenSource()]).search('oats'),
        throwsStateError,
      );
    });

    test('a failing library read leaves the produce path intact', () async {
      // `fromLibraryByBarcode` backs the PLU path, whose real answer is the
      // local produce table. An escape here would leave the scan screen
      // spinning on an error nobody catches.
      final NutritionLookup lookup = NutritionLookup(<NutritionSource>[
        StubSource('Your library', unavailable: true),
      ]);

      expect(await lookup.fromLibraryByBarcode('4011'), isNull);
    });

    group('by barcode', () {
      test(
        'one source being down does not stop the next being asked',
        () async {
          final StubSource off = StubSource(
            'Open Food Facts',
            unavailable: true,
          );
          final StubSource usda = StubSource(
            'USDA',
            barcodeHit: match(
              aFood(id: 'usda:1', name: 'Their oats', barcode: '1'),
            ),
          );

          final BarcodeOutcome outcome = await NutritionLookup(
            <NutritionSource>[off, usda],
          ).byBarcode('1');

          expect(outcome.match?.food.name, 'Their oats');
          expect(usda.barcodeCalls, greaterThan(0));
          // Found is found: the answer is in hand and the source that failed
          // could only have been overruled by it.
          expect(outcome.isMiss, isFalse);
          expect(outcome.isInconclusive, isFalse);
        },
      );

      test('nobody answering is inconclusive, not a miss', () async {
        // The costly one. A miss offers manual entry, and a food typed in
        // against a barcode becomes this household's answer for that product
        // for good — so a broken lookup must never present itself as a miss.
        final BarcodeOutcome outcome = await NutritionLookup(<NutritionSource>[
          StubSource('Your library'),
          StubSource('USDA', unavailable: true),
        ]).byBarcode('5000157024671');

        expect(outcome.match, isNull);
        expect(outcome.isInconclusive, isTrue);
        expect(outcome.isMiss, isFalse);
        expect(outcome.unreachable, <String>['USDA']);
      });

      test('everybody answering no is a miss', () async {
        final BarcodeOutcome outcome = await NutritionLookup(<NutritionSource>[
          StubSource('Your library'),
          StubSource('USDA'),
        ]).byBarcode('5000157024671');

        expect(outcome.isMiss, isTrue);
        expect(outcome.isInconclusive, isFalse);
        expect(outcome.unreachable, isEmpty);
      });
    });

    group('one form of the number failing', () {
      // UPC-A is EAN-13 with a leading zero, so a 12-digit code is asked
      // about twice. A failure on the first form used to abandon the second,
      // which threw away the entire reason for trying both.
      const String scanned = '048707820026';
      const String padded = '0048707820026';

      test('does not abandon the other form', () async {
        final VariantSource off = VariantSource(
          'Open Food Facts',
          downFor: <String>{scanned},
          hitFor: padded,
        );

        final BarcodeOutcome outcome = await NutritionLookup(<NutritionSource>[
          off,
        ]).byBarcode(scanned);

        expect(off.asked, <String>[scanned, padded]);
        expect(outcome.match, isNotNull);
        expect(
          outcome.match!.food.barcode,
          padded,
          reason: 'the form that failed was not the form the host stores',
        );
      });

      test('a hit means the source is not also reported unreachable', () async {
        final BarcodeOutcome outcome = await NutritionLookup(<NutritionSource>[
          VariantSource(
            'Open Food Facts',
            downFor: <String>{scanned},
            hitFor: padded,
          ),
        ]).byBarcode(scanned);

        expect(outcome.unreachable, isEmpty);
      });

      test('is still unsettled when no form produced an answer', () async {
        // One form answered plainly and the other never answered. The code it
        // never answered about could be the one it holds, so this is not a
        // settled miss.
        final BarcodeOutcome outcome = await NutritionLookup(<NutritionSource>[
          VariantSource('Open Food Facts', downFor: <String>{padded}),
        ]).byBarcode(scanned);

        expect(outcome.isInconclusive, isTrue);
        expect(outcome.isMiss, isFalse);
        expect(outcome.unreachable, <String>['Open Food Facts']);
      });

      test('names a source once however many forms failed', () async {
        final BarcodeOutcome outcome = await NutritionLookup(<NutritionSource>[
          VariantSource('Open Food Facts', downFor: <String>{scanned, padded}),
        ]).byBarcode(scanned);

        expect(outcome.unreachable, <String>['Open Food Facts']);
      });
    });
  });
}
