import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/data/adapters/nutrition_source.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/features/foods/external_food_results.dart';
import 'package:hearth/features/foods/food_search_controller.dart';

import '../../support/fixtures.dart';

/// What the library says when a food source could not be asked (spec §5.5).
///
/// This is the screen the empty-shelf bug was visible on, and the only place
/// it was ever visible: with `USDA_FDC_API_KEY` unset the adapter swallowed
/// the function's 500 into an empty list and this widget said "Nothing else
/// found. Add it by hand and Hearth will keep it" — for every food in USDA's
/// catalogue, with nothing anywhere saying a source was broken.
Future<void> pumpResults(
  WidgetTester tester, {
  required List<NutritionMatch> matches,
  required List<String> unreachable,
}) async {
  _pending = FoodSearchResults(
    'cheddar',
    matches,
    hasMore: false,
    unreachable: unreachable,
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [foodSearchProvider.overrideWith(_StubSearch.new)],
      child: MaterialApp(
        theme: HearthTheme.light(),
        home: const Scaffold(
          body: ExternalFoodResults(query: 'cheddar', onSaved: null),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The state the widget should render, set by [pumpResults].
FoodSearchState _pending = const FoodSearchIdle();

/// Holds that state, so the rendering is tested on its own rather than
/// through a controller, a debounce and a fake network.
class _StubSearch extends FoodSearchController {
  @override
  FoodSearchState build() => _pending;
}

NutritionMatch aMatch(String name) => NutritionMatch(
  food: aFood(name),
  source: FoodSource.openFoodFacts,
  confidence: 1,
);

void main() {
  group('nothing found', () {
    testWidgets('with every source answering, it says so and offers manual '
        'entry', (WidgetTester tester) async {
      await pumpResults(
        tester,
        matches: const <NutritionMatch>[],
        unreachable: const <String>[],
      );

      expect(find.textContaining('Nothing else found'), findsOneWidget);
      expect(find.textContaining('Could not reach'), findsNothing);
    });

    testWidgets('with a source down, it does not claim nothing was found', (
      WidgetTester tester,
    ) async {
      await pumpResults(
        tester,
        matches: const <NutritionMatch>[],
        unreachable: const <String>['USDA'],
      );

      // The whole point: no "nothing found", because nobody looked.
      expect(find.textContaining('Nothing else found'), findsNothing);
      expect(find.textContaining('Could not reach USDA'), findsOneWidget);
      expect(find.textContaining('not the whole story'), findsOneWidget);
    });

    testWidgets('it names each source that failed', (
      WidgetTester tester,
    ) async {
      await pumpResults(
        tester,
        matches: const <NutritionMatch>[],
        unreachable: const <String>['Open Food Facts', 'USDA'],
      );

      expect(
        find.textContaining('Could not reach Open Food Facts and USDA'),
        findsOneWidget,
      );
    });
  });

  group('results with a source down', () {
    testWidgets('are shown, and flagged as incomplete', (
      WidgetTester tester,
    ) async {
      // The case that looks fine and is not: a page of branded products with
      // USDA unreachable is missing exactly the plain ingredients a recipe
      // asks for, and reads as a complete answer.
      await pumpResults(
        tester,
        matches: <NutritionMatch>[aMatch('Cheddar cheese slices')],
        unreachable: const <String>['USDA'],
      );

      expect(find.text('Cheddar cheese slices'), findsOneWidget);
      expect(find.textContaining('Could not reach USDA'), findsOneWidget);
      expect(find.textContaining('some foods may be missing'), findsOneWidget);
    });

    testWidgets('say nothing extra when every source answered', (
      WidgetTester tester,
    ) async {
      await pumpResults(
        tester,
        matches: <NutritionMatch>[aMatch('Cheddar cheese slices')],
        unreachable: const <String>[],
      );

      expect(find.text('Cheddar cheese slices'), findsOneWidget);
      expect(find.textContaining('Could not reach'), findsNothing);
    });
  });

  group('the accessibility baseline (§6.3)', () {
    testWidgets('the state is an icon and words, never colour alone', (
      WidgetTester tester,
    ) async {
      await pumpResults(
        tester,
        matches: const <NutritionMatch>[],
        unreachable: const <String>['USDA'],
      );

      // Someone who cannot tell this text from the muted text above it still
      // has the icon and the sentence.
      expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
    });

    testWidgets('the icon keeps pace with dynamic type', (
      WidgetTester tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await pumpResults(
        tester,
        matches: const <NutritionMatch>[],
        unreachable: const <String>['USDA'],
      );

      final Icon icon = tester.widget<Icon>(
        find.byIcon(Icons.cloud_off_outlined),
      );
      expect(icon.size, greaterThan(14));
    });
  });

  group('the warning is announced, not just present', () {
    testWidgets('the live region carries the sentence as its own label', (
      WidgetTester tester,
    ) async {
      // `liveRegion: true` on a node with no label of its own is inert: the
      // platform builds the announcement from the live node's label, and the
      // sentence used to sit on the Text's separate child node. It was always
      // reachable by swiping; it was never announced when it appeared, which
      // is the entire reason for marking it live.
      await pumpResults(
        tester,
        matches: <NutritionMatch>[],
        unreachable: <String>['USDA'],
      );

      final Iterable<Semantics> live = tester
          .widgetList<Semantics>(find.byType(Semantics))
          .where((Semantics s) => s.properties.liveRegion ?? false);

      expect(live, isNotEmpty, reason: 'the warning should be a live region');
      expect(
        live.any((Semantics s) => (s.properties.label ?? '').contains('USDA')),
        isTrue,
        reason: 'a live region with no label of its own announces nothing',
      );
    });
  });
}
