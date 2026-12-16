/// Looking a weight up instead of supplying one.
///
/// The gap this closes is the one Brendan hit on the phone: a carton of
/// half-and-half whose label states only "100 g", a recipe line written in
/// cups, and six ways out of the sheet that all ended in him typing or
/// scanning something. A published figure with a locator is the only answer
/// on that sheet that is neither invented nor bought.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/providers.dart';
import 'package:hearth/data/adapters/published_measure_lookup.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/units/portion_measure.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';
import 'ingredient_capture_test.dart' show openIngredientPicker;

/// Answers from a script, and records what it was asked.
class _FakeSource implements PublishedMeasureSource {
  _FakeSource(this.candidates);

  final List<PublishedMeasureCandidate> candidates;
  final List<String> asked = <String>[];
  Unit? askedUnit;

  @override
  Future<List<PublishedMeasureCandidate>> forIngredient(
    String ingredient, {
    required Unit unit,
    int limit = 5,
  }) async {
    asked.add(ingredient);
    askedUnit = unit;
    return candidates;
  }
}

PortionMeasure _cup(double grams, {String? preparation}) => PortionMeasure(
  portion: const Quantity.canonical(
    canonicalAmount: 236.5882365,
    kind: UnitKind.volume,
    preferredUnit: Units.cup,
  ),
  grams: grams,
  preparation: preparation,
  source: const MeasureSource(
    kind: MeasureSourceKind.usda,
    locator: 'fdc:171255',
    version: 'SR Legacy',
    displayName: 'USDA FoodData Central',
  ),
);

Food _halfAndHalf() => aFood(
  'Half and half',
  id: 'food-hh',
  // Exactly the shape on prod: one mass serving and nothing else, so no
  // volume can be derived from the food itself.
  servingOptions: <ServingOption>[
    aServing(amount: 100, unit: Units.gram, macros: const Macros(kcal: 130)),
  ],
);

Future<HearthDatabase> _openFixSheet(
  WidgetTester tester,
  _FakeSource source, {
  String line = '1 cup half and half',
}) async {
  final HearthDatabase db = await openIngredientPicker(
    tester,
    foods: <Food>[_halfAndHalf()],
    ingredientLine: line,
    ingredientName: line.split(' ').skip(2).join(' '),
    extraOverrides: <Object>[
      publishedMeasureLookupProvider.overrideWithValue(source),
    ],
  );
  await tester.tap(find.textContaining('Half and half').last);
  await pumpFrames(tester, frames: 12);
  await tester.tap(find.textContaining('Half and half — no serving in'));
  await pumpFrames(tester, frames: 12);
  return db;
}

/// The same journey the tests take, for the render gallery to photograph.
///
/// Exported rather than duplicated: a picture of a sheet reached a different
/// way is a picture of something no cook will ever see.
Future<void> openFixSheetForRender(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
}) async {
  await openIngredientPicker(
    tester,
    foods: <Food>[_halfAndHalf()],
    ingredientLine: '1 cup half and half',
    ingredientName: 'half and half',
    size: size,
    brightness: brightness,
    textScale: textScale,
    extraOverrides: <Object>[
      publishedMeasureLookupProvider.overrideWithValue(
        _FakeSource(<PublishedMeasureCandidate>[]),
      ),
    ],
  );
  await tester.tap(find.textContaining('Half and half').last);
  await pumpFrames(tester, frames: 12);
  await tester.tap(find.textContaining('Half and half — no serving in'));
  await pumpFrames(tester, frames: 12);
}

void main() {
  testWidgets('the sheet offers to look the weight up', (
    WidgetTester tester,
  ) async {
    final _FakeSource source = _FakeSource(<PublishedMeasureCandidate>[]);
    await _openFixSheet(tester, source);

    // Above "Add a serving", because it is the only way out of this sheet
    // that does not end in the cook supplying the number.
    expect(find.text('Look up what a cup weighs'), findsOneWidget);
    expect(find.text('Add a serving in cup'), findsOneWidget);
  });

  testWidgets('it asks about the recipe line, not the matched food', (
    WidgetTester tester,
  ) async {
    final _FakeSource source = _FakeSource(<PublishedMeasureCandidate>[
      PublishedMeasureCandidate(
        recordName: 'Cream, fluid, half and half',
        fdcId: 171255,
        measures: <PortionMeasure>[_cup(242)],
      ),
    ]);
    await _openFixSheet(tester, source);
    await tester.tap(find.text('Look up what a cup weighs'));
    await pumpFrames(tester, frames: 12);

    // The carton is whatever was scanned; the line is what is being cooked.
    expect(source.asked.single, 'half and half');
    expect(source.askedUnit, Units.cup);
  });

  testWidgets('every figure arrives with the record it came from', (
    WidgetTester tester,
  ) async {
    final _FakeSource source = _FakeSource(<PublishedMeasureCandidate>[
      PublishedMeasureCandidate(
        recordName: 'Cream, fluid, half and half',
        fdcId: 171255,
        measures: <PortionMeasure>[_cup(242)],
      ),
      PublishedMeasureCandidate(
        recordName: 'Cream, half and half, fat free',
        fdcId: 172212,
        measures: <PortionMeasure>[_cup(248)],
      ),
    ]);
    await _openFixSheet(tester, source);
    await tester.tap(find.text('Look up what a cup weighs'));
    await pumpFrames(tester, frames: 12);

    // Two records, two different weights for the same cup. The number alone
    // cannot tell them apart, so the record's name is on screen with it.
    expect(find.text('Cream, fluid, half and half'), findsOneWidget);
    expect(find.text('Cream, half and half, fat free'), findsOneWidget);
    expect(find.text('1 cup · 242 g'), findsOneWidget);
    expect(find.text('1 cup · 248 g'), findsOneWidget);
    expect(find.textContaining('USDA FoodData Central'), findsWidgets);
  });

  testWidgets('nothing published says so, rather than failing silently', (
    WidgetTester tester,
  ) async {
    final _FakeSource source = _FakeSource(<PublishedMeasureCandidate>[]);
    await _openFixSheet(tester, source);
    await tester.tap(find.text('Look up what a cup weighs'));
    await pumpFrames(tester, frames: 12);

    expect(
      find.textContaining('Nothing published states what a cup of'),
      findsOneWidget,
    );
  });

  testWidgets('a line in a unit nothing documents is not offered the lookup', (
    WidgetTester tester,
  ) async {
    // USDA documents cups and spoons. It does not document "2 cloves", and
    // offering to look one up would promise an answer that cannot arrive.
    final _FakeSource source = _FakeSource(<PublishedMeasureCandidate>[]);
    await _openFixSheet(tester, source, line: '2 cloves half and half');

    expect(find.textContaining('Look up what'), findsNothing);
    // The rest of the sheet is unchanged: this removes an option that could
    // not have answered, it does not take away the ones that can.
    expect(find.text('Match a different food'), findsOneWidget);
  });

  testWidgets('choosing one writes a density and the record it came from', (
    WidgetTester tester,
  ) async {
    final _FakeSource source = _FakeSource(<PublishedMeasureCandidate>[
      PublishedMeasureCandidate(
        recordName: 'Cream, fluid, half and half',
        fdcId: 171255,
        measures: <PortionMeasure>[_cup(242)],
      ),
    ]);
    final HearthDatabase db = await _openFixSheet(tester, source);
    await tester.tap(find.text('Look up what a cup weighs'));
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.text('1 cup · 242 g'));
    await pumpFrames(tester, frames: 20);

    final FoodRow saved = (await db.select(db.foods).get()).singleWhere(
      (FoodRow f) => f.id == 'food-hh',
    );

    // A density, not a cup serving. 242 g in a 236.59 ml cup is 1.023 g/ml,
    // and a density answers tablespoons and teaspoons too — where a cup
    // serving would have left the very next line asking the same question.
    expect(saved.gramsPerMillilitre, isNotNull);
    expect(saved.gramsPerMillilitre!, closeTo(242 / 236.5882365, 0.001));

    // And the locator, which is what makes the figure recheckable by someone
    // who was not here when it was chosen, and what lets this food be asked
    // again without a second search.
    expect(saved.externalRef, 'fdc:171255');
  });

  testWidgets('the cook is told what was saved, in words', (
    WidgetTester tester,
  ) async {
    final _FakeSource source = _FakeSource(<PublishedMeasureCandidate>[
      PublishedMeasureCandidate(
        recordName: 'Cream, fluid, half and half',
        fdcId: 171255,
        measures: <PortionMeasure>[_cup(242)],
      ),
    ]);
    await _openFixSheet(tester, source);
    await tester.tap(find.text('Look up what a cup weighs'));
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.text('1 cup · 242 g'));
    await pumpFrames(tester, frames: 12);

    // Named source and figure: a write the cook cannot see is a silent one.
    expect(find.textContaining('1 cup is 242 g'), findsOneWidget);
  });

  testWidgets(
    'the sheet still reads on a small phone at three times the text',
    (WidgetTester tester) async {
      // `recipe_editor_screen.dart` sits in `notSweptYet`, so the flow sweep
      // does not walk this sheet — the fixture has no recipe carrying the
      // mismatch it needs. That exemption is only honest if the surface is
      // walked somewhere, and this is the somewhere (§6.3, non-negotiable 6).
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);

      final _FakeSource source = _FakeSource(<PublishedMeasureCandidate>[
        PublishedMeasureCandidate(
          recordName: 'Cream, fluid, half and half',
          fdcId: 171255,
          measures: <PortionMeasure>[
            _cup(242),
            _cup(240, preparation: 'fat free'),
          ],
        ),
      ]);
      await _openFixSheet(tester, source);
      await tester.tap(find.text('Look up what a cup weighs'));
      await pumpFrames(tester, frames: 12);

      // Nothing clipped, and the figure and its record both still legible.
      expect(tester.takeException(), isNull);
      expect(find.textContaining('242 g'), findsWidgets);
    },
  );

  group('the sheet explains itself', () {
    testWidgets('it asks the question a cook would ask', (
      WidgetTester tester,
    ) async {
      final _FakeSource source = _FakeSource(<PublishedMeasureCandidate>[]);
      await _openFixSheet(tester, source);

      // It read "Half and half has no serving in cup", which is the app's
      // problem rather than the kitchen's, and gave six options that all
      // looked equally plausible underneath it.
      expect(
        find.text('What does a cup of Half and half weigh?'),
        findsOneWidget,
      );
      expect(find.textContaining('the line is not counted'), findsOneWidget);
    });

    testWidgets('the ways out are grouped by the question they answer', (
      WidgetTester tester,
    ) async {
      final _FakeSource source = _FakeSource(<PublishedMeasureCandidate>[]);
      await _openFixSheet(tester, source);

      // Three questions hide in that list — what does it weigh, is this the
      // right food at all, does this line need to count — and grouping them
      // is what lets somebody skip two thirds of the sheet.
      expect(find.text('Find the weight'), findsOneWidget);
      expect(find.text('Or fix the match'), findsOneWidget);
      expect(find.text('Or leave it uncounted'), findsOneWidget);
    });

    testWidgets('the cheapest fix is the first one offered', (
      WidgetTester tester,
    ) async {
      final _FakeSource source = _FakeSource(<PublishedMeasureCandidate>[]);
      await _openFixSheet(tester, source);

      // Ordered by what it costs the cook: the lookup asks nothing of them,
      // the label wants a photo, and adding a serving wants a number they
      // have to go and get.
      final double lookUp = tester
          .getTopLeft(find.text('Look up what a cup weighs'))
          .dy;
      final double addServing = tester
          .getTopLeft(find.text('Add a serving in cup'))
          .dy;
      final double matchAnother = tester
          .getTopLeft(find.text('Match a different food'))
          .dy;

      expect(lookUp, lessThan(addServing));
      expect(addServing, lessThan(matchAnother));
    });

    testWidgets('every option says what it actually does', (
      WidgetTester tester,
    ) async {
      final _FakeSource source = _FakeSource(<PublishedMeasureCandidate>[]);
      await _openFixSheet(tester, source);

      expect(find.textContaining('Nothing to type'), findsOneWidget);
      expect(find.textContaining('Weigh a cup on a scale'), findsOneWidget);
      expect(
        find.textContaining('If the wrong food ended up on this line'),
        findsOneWidget,
      );
      expect(find.textContaining('by its barcode'), findsOneWidget);
      expect(find.textContaining('too little to count'), findsOneWidget);
      expect(find.textContaining('counts toward nothing'), findsOneWidget);
    });
  });
}
