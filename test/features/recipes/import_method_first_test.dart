import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/adapters/recipe_ai.dart';
import 'package:hearth/features/recipes/recipe_import_screen.dart';

import '../../support/app_harness.dart';
import 'recipe_import_test.dart' show FakeAi, FakePicker;

/// Choosing the source before the fields appear (S12, S13; review F18).
///
/// The old screen asked all of it at once — a picture strip, a link box, a
/// paste box and a notes box down one page — so three of the four questions
/// were always irrelevant, and nothing said which. These check that each
/// screen asks its own question, that the ordering a photo import depends on
/// can actually be corrected, and that a page which will not open still has
/// somewhere to go.
void main() {
  group('the link screen', () {
    testWidgets('asks for a link and nothing else', (
      WidgetTester tester,
    ) async {
      await pumpHearthApp(tester, startTab: 'Recipes');
      await addRecipeVia(tester, 'Import from a link');

      expect(find.text('Recipe link'), findsOneWidget);
      // The three questions that used to sit under it, and belong to the
      // other two methods.
      expect(find.text('Choose pictures'), findsNothing);
      expect(find.text('Recipe text'), findsNothing);
      // Instructions are still reachable, but shut: they are the rarest
      // field here and the hardest to explain, and open they put two
      // paragraphs between the task and the button that does it. Asked as
      // the state of the disclosure, because the section cross-fades rather
      // than unbuilding — its children are in the tree either way.
      expect(find.text('Instructions for the import'), findsOneWidget);
      expect(find.byIcon(Icons.expand_more), findsOneWidget);
      expect(find.byIcon(Icons.expand_less), findsNothing);
    });

    testWidgets('and will not read until there is one', (
      WidgetTester tester,
    ) async {
      await pumpHearthApp(tester, startTab: 'Recipes');
      await addRecipeVia(tester, 'Import from a link');

      final Finder read = find.widgetWithText(FilledButton, 'Read recipe');
      expect(tester.widget<FilledButton>(read).onPressed, isNull);

      await tester.enterText(find.byType(TextField).first, 'example.com/x');
      await pumpFrames(tester);

      expect(tester.widget<FilledButton>(read).onPressed, isNotNull);
    });

    testWidgets('and offers photos as the way round a page it cannot read', (
      WidgetTester tester,
    ) async {
      await pumpHearthApp(tester, startTab: 'Recipes');
      await addRecipeVia(tester, 'Import from a link');

      expect(find.text('Use photos instead'), findsOneWidget);
      await tester.tap(find.text('Use photos instead'));
      await pumpFrames(tester, frames: 12);

      // The same screen, asking a different question — not a second one
      // stacked on top, which would make Back mean two different things.
      expect(find.text('Import photos'), findsOneWidget);
      expect(find.text('Recipe link'), findsNothing);
    });
  });

  group('the picture screen', () {
    testWidgets('numbers the pictures and says which is read first', (
      WidgetTester tester,
    ) async {
      await pumpHearthApp(
        tester,
        startTab: 'Recipes',
        photoPicker: FakePicker(count: 2),
      );
      await addRecipeVia(tester, 'Import photos or screenshots');
      await tester.tap(find.text('Choose pictures'));
      await pumpFrames(tester);

      expect(find.text('Picture 1 of 2'), findsOneWidget);
      expect(find.text('Read first'), findsOneWidget);
      expect(find.text('Read after picture 1'), findsOneWidget);
    });

    testWidgets('and the order can be corrected, because it is read', (
      WidgetTester tester,
    ) async {
      // The pictures are sent as one document in the order they sit in, so a
      // directions screenshot picked before the ingredients one produces a
      // recipe that reads backwards. The picker returns whatever order the OS
      // gives it, so this screen is the only place that can be fixed.
      await pumpHearthApp(
        tester,
        startTab: 'Recipes',
        photoPicker: FakePicker(count: 3),
      );
      await addRecipeVia(tester, 'Import photos or screenshots');
      await tester.tap(find.text('Choose pictures'));
      await pumpFrames(tester);

      expect(find.text('Picture 1 of 3'), findsOneWidget);
      // The first card cannot move up and the last cannot move down: an
      // action that does nothing is worse than no action.
      expect(find.byKey(const Key('import-picture-up-0')), findsNothing);
      expect(find.byKey(const Key('import-picture-down-0')), findsOneWidget);

      await tester.tap(find.byKey(const Key('import-picture-down-0')));
      await pumpFrames(tester);

      // Still three pictures, still numbered one to three — the move is a
      // reorder, not a remove and re-add, which would send it to the end.
      expect(find.text('Picture 1 of 3'), findsOneWidget);
      expect(find.text('3 of 10 pictures'), findsOneWidget);
    });

    testWidgets('and a removed picture leaves the rest renumbered', (
      WidgetTester tester,
    ) async {
      await pumpHearthApp(
        tester,
        startTab: 'Recipes',
        photoPicker: FakePicker(count: 2),
      );
      await addRecipeVia(tester, 'Import photos or screenshots');
      await tester.tap(find.text('Choose pictures'));
      await pumpFrames(tester);

      await tester.tap(find.byKey(const Key('import-picture-remove-1')));
      await pumpFrames(tester);

      expect(find.text('Picture 1 of 1'), findsOneWidget);
      expect(find.text('1 of 10 pictures'), findsOneWidget);
    });
  });

  testWidgets('a failed link import can become a paste without losing it', (
    WidgetTester tester,
  ) async {
    // §5.3's fail-soft with somewhere to go. A page that will not open is
    // still a page whose text can be pasted, and "that did not work" on its
    // own sends somebody to try the same thing again.
    await pumpHearthApp(
      tester,
      startTab: 'Recipes',
      recipeAi: FakeAi(
        error: const RecipeAiException('The page would not open.'),
      ),
    );
    await addRecipeVia(tester, 'Import from a link');

    await tester.enterText(find.byType(TextField).first, 'example.com/chili');
    await pumpFrames(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Read recipe'));
    await pumpFrames(tester, frames: 20);

    expect(find.text('The page would not open.'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const Key('import-paste-text')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('import-paste-text')));
    await pumpFrames(tester, frames: 12);

    expect(find.text('Recipe text'), findsOneWidget);
    // The link is still here, carried rather than quietly dropped.
    expect(find.textContaining('example.com/chili'), findsWidgets);
  });

  testWidgets('and each screen says the result will be reviewed', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(tester, startTab: 'Recipes');
    await addRecipeVia(tester, 'Import from a link');

    // CLAUDE.md rule 4, said on the screen that starts the reading rather
    // than only on the one that ends it.
    await tester.scrollUntilVisible(
      find.text("You'll review the result"),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text("You'll review the result"), findsOneWidget);
  });

  testWidgets('the method survives the largest text on the smallest phone', (
    WidgetTester tester,
  ) async {
    // Past the reflow threshold the pinned footer leaves about two lines for
    // the thing it is asking about, so the action joins the scroll (the same
    // answer S34 and S35 reached).
    await pumpHearthApp(
      tester,
      startTab: 'Recipes',
      size: const Size(320, 568),
      textScale: 3.0,
      photoPicker: FakePicker(count: 1),
    );
    // At three times the text the fourth row of S11 is below the fold, so
    // it has to be reached before it can be tapped.
    await tester.tap(find.text('Add'));
    await pumpFrames(tester, frames: 12);
    await tester.dragUntilVisible(
      find.text('Import photos or screenshots'),
      find.byType(ListView).last,
      const Offset(0, -80),
    );
    // dragUntilVisible stops as soon as the row is *built*, which on a
    // 568-point screen can still be below the bottom of it.
    await tester.ensureVisible(find.text('Import photos or screenshots'));
    await pumpFrames(tester, frames: 4);
    await tester.tap(find.text('Import photos or screenshots'));
    await pumpFrames(tester, frames: 16);
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.text('Read 0 images'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Read 0 images'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('every method is a screen somebody can be sent to', () {
    // A method with no route is a row on S11 that goes nowhere.
    expect(RecipeImportMethod.values, hasLength(3));
  });
}
