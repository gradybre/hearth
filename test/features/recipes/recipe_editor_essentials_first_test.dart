import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/widgets/form_section.dart';

import '../../support/app_harness.dart';

/// Essentials lead, settings disclose (S14; review F14, F18).
///
/// The form opened on a photo field, a sketch field and two time boxes, and
/// the ingredients — the thing anybody opened the editor to write — began
/// below the fold. F14's finding is that a form presenting setup before the
/// task reads as maintenance; the fix is that the first screen holds the
/// recipe and everything optional is one tap away.
void main() {
  Future<void> openEditor(WidgetTester tester, {double scale = 1.0}) async {
    await pumpHearthApp(tester, textScale: scale);
    await tester.tap(find.text('Recipes').last);
    await pumpFrames(tester);
    await addRecipeVia(tester, 'Write or paste a recipe');
  }

  testWidgets('the editor opens on the recipe, not on its decoration', (
    WidgetTester tester,
  ) async {
    await openEditor(tester);

    // What a recipe cannot do without.
    expect(find.text('Title'), findsOneWidget);
    expect(find.text('Makes (servings)'), findsOneWidget);
    expect(find.text('Ingredients'), findsOneWidget);

    // And what it can. These are still here, behind one disclosure.
    expect(find.text('Timing, notes & recipe details'), findsOneWidget);
    expect(find.byType(FormSection), findsOneWidget);
  });

  testWidgets('the optional half is shut until it is asked for', (
    WidgetTester tester,
  ) async {
    await openEditor(tester);

    // Asked as the state of the disclosure rather than the absence of the
    // fields: the section cross-fades, so its children are in the tree either
    // way — they are simply not on screen and not reachable.
    expect(
      find.descendant(
        of: find.byKey(const Key('recipe-details')),
        matching: find.byIcon(Icons.expand_more),
      ),
      findsOneWidget,
    );

    await openRecipeDetails(tester);

    expect(
      find.descendant(
        of: find.byKey(const Key('recipe-details')),
        matching: find.byIcon(Icons.expand_less),
      ),
      findsOneWidget,
    );
    expect(find.text('Prep (min)'), findsOneWidget);
    expect(find.text('Cuisine'), findsOneWidget);
    expect(find.text('Notes'), findsOneWidget);
  });

  testWidgets('and it says what is already in there while it is shut', (
    WidgetTester tester,
  ) async {
    // A folded section with nothing to say that it holds anything reads as an
    // empty one, and somebody re-enters what they already entered.
    await openEditor(tester);
    await openRecipeDetails(tester);

    // The field under the "Cuisine" label: `_Field` is a label above an
    // input, so the input is the first TextField after it in the column.
    final Finder cuisine = find.descendant(
      of: find
          .ancestor(of: find.text('Cuisine'), matching: find.byType(Column))
          .first,
      matching: find.byType(TextField),
    );
    await tester.ensureVisible(cuisine.first);
    await tester.enterText(cuisine.first, 'Mexican');
    await pumpFrames(tester);

    await tester.tap(find.text('Timing, notes & recipe details'));
    await pumpFrames(tester, frames: 12);

    expect(find.text('cuisine'), findsOneWidget);
  });

  testWidgets('nothing that can block a save is behind the fold', (
    WidgetTester tester,
  ) async {
    // The rule that makes folding safe. A refused save scrolls to the first
    // blocking field and focuses it (F01); a blocking field inside a shut
    // section would be focused where nobody can see it. Title and the yield
    // are the only two, and both lead.
    await openEditor(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await pumpFrames(tester, frames: 12);

    expect(find.textContaining('to save'), findsWidgets);
    // Still shut: the save had no reason to open it, because nothing in
    // there can stop a save.
    expect(
      find.descendant(
        of: find.byKey(const Key('recipe-details')),
        matching: find.byIcon(Icons.expand_more),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the ingredients are on the first screen of a real phone', (
    WidgetTester tester,
  ) async {
    // The point of the reorder, asked as a fact about the screen rather than
    // about the widget tree: the photo, the sketch and the two times used to
    // sit between the title and this.
    await pumpHearthApp(tester, size: const Size(390, 844));
    await tester.tap(find.text('Recipes').last);
    await pumpFrames(tester);
    await addRecipeVia(tester, 'Write or paste a recipe');

    final Finder ingredients = find.text('Ingredients');
    expect(ingredients, findsOneWidget);
    expect(
      tester.getTopLeft(ingredients).dy,
      lessThan(844),
      reason: 'the ingredients begin below the fold',
    );
  });
}
