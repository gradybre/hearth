import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/app_harness.dart';

/// Which way a recipe comes in, asked before any of them shows its fields
/// (S11; U05; review F18).
///
/// One labelled way in rather than four icons stacked up — three of those
/// four were icon-only, which means their meaning lived in a tooltip, which
/// is a hover, on a device with no pointer.
void main() {
  Future<void> openLibrary(WidgetTester tester, {double scale = 1.0}) async {
    await pumpHearthApp(tester, startTab: 'Recipes', textScale: scale);
    await tester.tap(find.text('Recipes').last);
    await pumpFrames(tester, frames: 12);
  }

  testWidgets('the library offers one control, and it is labelled', (
    WidgetTester tester,
  ) async {
    await openLibrary(tester);

    expect(find.text('Add'), findsOneWidget);
    // One, not a stack — and not floating over the list either. The pill
    // this replaced covered the delete a swipe uncovers at accessibility
    // text sizes, so it needed a second docked shape to be usable; a button
    // beside the heading needs neither (see add_recipe_covers_no_row_test).
    expect(
      find.byType(FloatingActionButton),
      findsNothing,
      reason: 'nothing floats over the rows',
    );
  });

  testWidgets('and it opens the ways in, in words', (
    WidgetTester tester,
  ) async {
    await openLibrary(tester);
    await tester.tap(find.text('Add'));
    await pumpFrames(tester, frames: 12);

    // The two imports are separate rows now. They used to be one — "Import a
    // recipe" — which opened a screen asking for pictures, a link, pasted
    // text and reading instructions all at once, before anybody had said
    // which of them they had.
    expect(find.text('Write or paste a recipe'), findsOneWidget);
    expect(find.text('Import from a link'), findsOneWidget);
    expect(find.text('Import photos or screenshots'), findsOneWidget);
    expect(find.text('Create with AI'), findsOneWidget);
  });

  testWidgets('and it says that an import is reviewed before it is saved', (
    WidgetTester tester,
  ) async {
    await openLibrary(tester);
    await tester.tap(find.text('Add'));
    await pumpFrames(tester, frames: 12);

    // Rule 4 said once, where the method is chosen, rather than three times
    // over on the screens that collect it.
    expect(find.textContaining('open for review'), findsOneWidget);
  });

  // One pumped app each: pumping twice in a single case opens the database a
  // second time, which drift warns about and which is nothing to do with the
  // thing being tested.
  for (final (String label, String lands) in <(String, String)>[
    ('Write or paste a recipe', 'Title'),
    ('Build what you ordered', 'Restaurant'),
    ('Import from a link', 'Recipe link'),
    ('Import photos or screenshots', 'Import photos'),
  ]) {
    testWidgets('$label goes where it says', (WidgetTester tester) async {
      await openLibrary(tester);
      await tester.tap(find.text('Add'));
      await pumpFrames(tester, frames: 12);
      await tester.tap(find.text(label));
      await pumpFrames(tester, frames: 16);

      expect(
        find.textContaining(lands),
        findsWidgets,
        reason: '$label did not lead anywhere useful',
      );
    });
  }

  testWidgets('and every way in is reachable on the smallest phone', (
    WidgetTester tester,
  ) async {
    // Five rows of prose at three times the text do not fit on a 568-point
    // screen: the last one is not even built. "No exception" is therefore
    // true whether the list scrolls or not — an unbuilt row cannot overflow
    // — so this asks for the row instead.
    await pumpHearthApp(
      tester,
      startTab: 'Recipes',
      size: const Size(320, 568),
      textScale: 3.0,
    );
    await tester.tap(find.text('Recipes').last);
    await pumpFrames(tester, frames: 12);

    await tester.tap(find.text('Add'));
    await pumpFrames(tester, frames: 12);
    expect(tester.takeException(), isNull);

    await tester.dragUntilVisible(
      find.text('Build what you ordered'),
      find.byType(ListView).last,
      const Offset(0, -80),
    );
    await pumpFrames(tester, frames: 4);

    expect(
      find.text('Build what you ordered'),
      findsOneWidget,
      reason: 'the last way in cannot be reached at the largest text',
    );
    expect(tester.takeException(), isNull);
  });
}
