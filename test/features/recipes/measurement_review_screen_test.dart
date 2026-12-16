/// The consolidated review, on the recipe it was reported from.
library;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/domain/measurement/measurement_review.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:hearth/features/recipes/measurement_review_screen.dart';

import '../../support/fixtures.dart';
import '../../support/salad.dart';

Future<List<String>> pumpReview(
  WidgetTester tester, {
  double textScale = 1,
  Brightness brightness = Brightness.light,
  Size size = const Size(390, 844),
}) async {
  final List<String> chosen = <String>[];
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      theme: brightness == Brightness.dark
          ? HearthTheme.dark()
          : HearthTheme.light(),
      builder: (BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: MeasurementReviewScreen(
        review: MeasurementReview.forRecipe(
          recipe: salad(),
          foods: saladFoods(),
        ),
        recipeTitle: 'salad',
        onChoose: (MeasurementReviewRow row) => chosen.add(row.ingredient.id),
        onSkip: () {},
      ),
    ),
  );
  await tester.pumpAndSettle();
  return chosen;
}

/// Scrolls [text] into view, since the list is longer than a phone.
Future<void> reveal(WidgetTester tester, String text) async {
  await tester.scrollUntilVisible(
    find.text(text),
    220,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('it says how many decisions are left, up front', (
    WidgetTester tester,
  ) async {
    await pumpReview(tester);

    // Lettuce ("chopped or torn" against chopped and shredded) and raisins
    // (packed against not packed). The other five are settled.
    expect(find.text('2 choices left for this salad'), findsOneWidget);
  });

  testWidgets('outstanding lines come first, with the authored amount', (
    WidgetTester tester,
  ) async {
    await pumpReview(tester);

    expect(find.text('Needs your input'), findsOneWidget);
    expect(find.text('2 cups lettuce'), findsOneWidget);
    expect(find.text('2 tbsp raisins'), findsOneWidget);
    // The amount the cook wrote, never rewritten into grams.
    expect(find.textContaining('236'), findsNothing);
  });

  testWidgets('an ambiguous line asks for a preparation, not a weight', (
    WidgetTester tester,
  ) async {
    await pumpReview(tester);

    expect(find.text('Choose preparation'), findsNWidgets(2));
    expect(find.text('Weight needed'), findsNothing);
  });

  testWidgets('settled lines stay visible with what answered them', (
    WidgetTester tester,
  ) async {
    await pumpReview(tester);

    expect(find.text('Ready to use'), findsOneWidget);
    // Three ounces of chicken reads as a weight, not as 0.85 of a serving.
    expect(find.text('85 g'), findsOneWidget);
    // A direct serving needed no weight and does not invent one.
    expect(find.text('1 serving'), findsNWidgets(2));
    // Chicken, cheddar and bacon: three lines the food itself answered.
    expect(find.text('From your food'), findsNWidgets(3));
  });

  testWidgets('the two repaired tablespoon lines show their new weights', (
    WidgetTester tester,
  ) async {
    await pumpReview(tester);

    // The screenshot's "no serving in tbsp. Tap to fix." rows.
    await reveal(tester, 'About 8.8 g');
    expect(find.text('About 8.8 g'), findsOneWidget);
    await reveal(tester, 'About 32 g');
    expect(find.text('About 32 g'), findsOneWidget);
  });

  testWidgets('a borrowed figure says so, every time it is shown', (
    WidgetTester tester,
  ) async {
    await pumpReview(tester);

    // "About" is the hedge; the source line names the reference.
    await reveal(tester, 'About 32 g');
    expect(find.textContaining('About '), findsNWidgets(2));
    expect(find.textContaining('USDA SR'), findsWidgets);
  });

  testWidgets('tapping a row opens that line, not its neighbour', (
    WidgetTester tester,
  ) async {
    final List<String> chosen = await pumpReview(tester);

    await tester.tap(find.byKey(const Key('measurement-row-line-raisins')));
    await tester.pumpAndSettle();

    expect(chosen, <String>['line-raisins']);
  });

  testWidgets('skipping is on the screen, not hidden behind a gesture', (
    WidgetTester tester,
  ) async {
    await pumpReview(tester);

    await reveal(tester, 'Skip and keep nutrition incomplete');
    expect(find.text('Skip and keep nutrition incomplete'), findsOneWidget);
  });

  testWidgets('an unmatched line is left to the matching flow', (
    WidgetTester tester,
  ) async {
    // Found in the simulator, not in a test: a line with no food came back
    // `noFood`, which `needsReview` deliberately excludes — so it landed
    // under "Ready to use" with a blank weight beside it. A silent omission
    // dressed as a settled row is the exact thing this screen exists to end.
    final Recipe withStray = aRecipe(
      title: 'Chicken salad',
      ingredients: <RecipeIngredient>[
        anIngredient(
          'lettuce',
          amount: 2,
          unit: Units.cup,
          prepNote: 'chopped or torn',
          foodId: 'food-lettuce',
          id: 'line-lettuce',
        ),
        anIngredient('croutons', amount: 1, unit: Units.cup, id: 'line-stray'),
      ],
    );

    final MeasurementReview review = MeasurementReview.forRecipe(
      recipe: withStray,
      foods: saladFoods(),
    );

    expect(
      review.rows.map((MeasurementReviewRow r) => r.ingredient.id),
      <String>['line-lettuce'],
    );
    expect(review.ready, isEmpty);
    expect(review.outstanding, 1);
  });

  testWidgets('it still reads at the largest text setting', (
    WidgetTester tester,
  ) async {
    await pumpReview(tester, textScale: 2, size: const Size(320, 900));

    expect(tester.takeException(), isNull);
    expect(find.text('Needs your input'), findsOneWidget);
  });

  testWidgets('and in dark mode', (WidgetTester tester) async {
    await pumpReview(tester, brightness: Brightness.dark);

    expect(tester.takeException(), isNull);
    expect(find.text('2 choices left for this salad'), findsOneWidget);
  });

  testWidgets('every actionable row is reachable by a screen reader', (
    WidgetTester tester,
  ) async {
    await pumpReview(tester);

    final SemanticsNode node = tester.getSemantics(
      find.byKey(const Key('measurement-row-line-lettuce')),
    );

    expect(node.label, contains('2 cups lettuce'));
    expect(node.label, contains('Choose preparation'));
  });
}
