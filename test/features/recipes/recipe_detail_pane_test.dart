import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/features/recipes/recipe_detail_screen.dart';
import 'package:hearth/features/recipes/recipe_library_screen.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

/// The library's detail pane (spec §5.2, §6.2, and the November 2026 desktop
/// template).
///
/// The screenshot that prompted the redesign was the recipe library on a
/// 1280pt window: a correct layout by the letter of §6.2, a sidebar and one
/// bounded column, and the right half of the window empty paper. Above
/// `HearthLayout.detailPaneBreakpoint` the recipe opens beside the list
/// instead of over it.
///
/// `/recipe/:id` is still a real route. The pane is a layout, not a second
/// way of navigating.
void main() {
  // Wide enough that the section has room for two columns once the sidebar
  // has taken its 208 points: 1280 - 209 = 1071.
  const Size desktop = Size(1280, 900);

  // The sidebar is showing here and the pane is not: 1100 - 209 = 891, which
  // is one reading column and not two. The case that proves the breakpoint
  // is measured on the section rather than on the window.
  const Size halfScreen = Size(1100, 900);

  List<Recipe> library() => <Recipe>[
    aRecipe(id: 'chilli', title: 'Weeknight chilli', servings: 4),
    aRecipe(id: 'oats', title: 'Blueberry overnight oats'),
  ];

  Future<void> openLibrary(WidgetTester tester, {Size size = desktop}) async {
    await pumpHearthApp(tester, size: size, recipes: library());
    await tester.tap(find.text('Recipes').last);
    await pumpFrames(tester, frames: 12);
  }

  testWidgets('a wide window opens the recipe beside the list', (
    WidgetTester tester,
  ) async {
    await openLibrary(tester);

    await tester.tap(find.text('Weeknight chilli'));
    await pumpFrames(tester, frames: 16);

    // Both at once is the whole point: the list did not go anywhere.
    expect(find.byType(RecipeLibraryScreen), findsOneWidget);
    expect(find.text('Blueberry overnight oats'), findsOneWidget);
    expect(find.byType(RecipeDetailScreen), findsOneWidget);
    expect(
      tester
          .widget<RecipeDetailScreen>(find.byType(RecipeDetailScreen))
          .embedded,
      isTrue,
    );
    // Nothing to go back to: the list it was opened from is on the screen.
    expect(find.byType(BackButton), findsNothing);
  });

  testWidgets('it opens on the first recipe, not on an invitation', (
    WidgetTester tester,
  ) async {
    // **Reversed by the November 2026 targets.** This used to assert the
    // opposite — that a window wide enough for two columns is not a
    // reason to open a recipe nobody asked for. Board B draws a reader
    // with a recipe in it and Brendan authorised that treatment: half a
    // wide screen spent asking a question whose answer is in the other
    // half is worse than reading the first recipe.
    await openLibrary(tester);

    expect(find.text('Choose a recipe'), findsNothing);
    expect(find.byType(RecipeDetailScreen), findsOneWidget);
  });

  testWidgets('and an empty list still says so rather than reading nothing', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(tester, size: const Size(1200, 900));
    await pumpFrames(tester);
    await tester.tap(find.text('Recipes').last);
    await pumpFrames(tester, frames: 12);

    expect(find.byType(RecipeDetailScreen), findsNothing);
  });

  testWidgets('a filter that hides the open recipe hands the pane the first '
      'of what is left', (WidgetTester tester) async {
    // The rule the handoff sets: choose only from visible results. The
    // reader must never be left on a recipe the list beside it no longer
    // contains.
    await openLibrary(tester);
    await tester.tap(find.text('Weeknight chilli'));
    await pumpFrames(tester, frames: 12);
    expect(find.text('Weeknight chilli'), findsNWidgets(2));

    await tester.enterText(find.byType(TextField).first, 'Blueberry');
    await pumpFrames(tester, frames: 16);

    expect(find.textContaining('Blueberry'), findsWidgets);
    expect(find.text('Weeknight chilli'), findsNothing);
  });

  testWidgets('the open row says so, and not only in a colour', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await openLibrary(tester);
    await tester.tap(find.text('Weeknight chilli'));
    await pumpFrames(tester, frames: 16);

    // §6.3: the bar down its leading edge is a shape. The tint behind it
    // says the same thing in colour, and a greyscale print keeps only the
    // bar — so that is what is asserted, by reading the border the row
    // draws rather than the colour it is filled with.
    BorderSide edgeOf(String title) {
      final Finder row = find.ancestor(
        of: find.text(title),
        matching: find.byType(Container),
      );
      for (final Container box in tester.widgetList<Container>(row)) {
        final Decoration? decoration = box.decoration;
        if (decoration is BoxDecoration && decoration.border is Border) {
          return (decoration.border! as Border).left;
        }
      }
      fail('$title has no row to read an edge from');
    }

    expect(
      edgeOf('Weeknight chilli').color,
      isNot(Colors.transparent),
      reason: 'the open row carries no bar',
    );
    expect(
      edgeOf('Blueberry overnight oats').color,
      Colors.transparent,
      reason: 'a row that is not open is wearing the open row\'s bar',
    );

    // The first of the two: the pane beside the list is showing the same
    // recipe and its title answers to the same words, and the list comes
    // first in the Row. If that ever stopped being true this would be
    // reading the pane's title, which carries no selected state — so the
    // assertion catches the mix-up rather than quietly passing on it.
    final Finder named = find.bySemanticsLabel(RegExp('^Weeknight chilli'));
    expect(named, findsNWidgets(2));
    expect(tester.getSemantics(named.first), isSemantics(isSelected: true));

    handle.dispose();
  });

  testWidgets('choosing another recipe replaces the one in the pane', (
    WidgetTester tester,
  ) async {
    await openLibrary(tester);
    await tester.tap(find.text('Weeknight chilli'));
    await pumpFrames(tester, frames: 16);
    expect(find.text('Serves 4'), findsWidgets);

    await tester.tap(find.text('Blueberry overnight oats'));
    await pumpFrames(tester, frames: 16);

    // The pane is keyed by recipe, so it is rebuilt rather than handed the
    // previous recipe's state — the servings it has been scaled to above
    // all, which would open a 12-serving stew as a doubled bowl of oats.
    expect(
      tester
          .widget<RecipeDetailScreen>(find.byType(RecipeDetailScreen))
          .recipeId,
      'oats',
    );
  });

  testWidgets('undoing a delete puts the recipe back in the pane', (
    WidgetTester tester,
  ) async {
    // Everything Hearth deletes is soft-deleted so that the undo is a real
    // undo (§4). One that returned the row without the half-read page you
    // were on would not be quite one.
    await openLibrary(tester);
    await tester.tap(find.text('Weeknight chilli'));
    await pumpFrames(tester, frames: 16);
    expect(find.byType(RecipeDetailScreen), findsOneWidget);

    // The row, not the pane's title: the pane is showing the same recipe
    // and its heading answers to the same words.
    await tester.drag(
      find.descendant(
        of: find.byType(RecipeCard),
        matching: find.text('Weeknight chilli'),
      ),
      const Offset(-200, 0),
    );
    await pumpFrames(tester, frames: 12);
    // The uncovered one: every other row keeps a disabled Delete behind
    // it, and only the swiped row's can be pressed.
    await tester.tap(find.widgetWithText(TextButton, 'Delete').hitTestable());
    await pumpFrames(tester, frames: 24);

    // Gone from the pane — the reader falls to the first of what is left
    // rather than staying on a recipe that has been deleted. Asserted on
    // the pane's own recipe rather than on the words, because the row
    // itself is still on screen under its Undo until that settles.
    expect(
      tester
          .widget<RecipeDetailScreen>(find.byType(RecipeDetailScreen))
          .recipeId,
      isNot('chilli'),
    );

    await tester.tap(find.text('Undo'));
    await pumpFrames(tester, frames: 24);

    expect(find.byType(RecipeDetailScreen), findsOneWidget);
    expect(
      tester
          .widget<RecipeDetailScreen>(find.byType(RecipeDetailScreen))
          .recipeId,
      'chilli',
    );
  });

  testWidgets('and at accessibility text sizes there is no pane at all', (
    WidgetTester tester,
  ) async {
    // Everywhere else a Hearth layout gives way, it gives way at the
    // reflow threshold — about the words rather than the window. A 400pt
    // column of three-times-sized titles beside a pane is not the shape to
    // hold on to on a desktop somebody has turned the text up on.
    await openLibrary(tester);
    expect(find.byType(RecipeDetailScreen), findsOneWidget);

    await pumpHearthApp(
      tester,
      size: desktop,
      textScale: 3.0,
      recipes: library(),
    );
    await tester.tap(find.text('Recipes').last);
    await pumpFrames(tester, frames: 12);

    // No pane, so nothing is open beside the list: at three times the
    // text the library is one column again and a recipe pushes.
    expect(find.byType(RecipeDetailScreen), findsNothing);
    await tester.tap(find.text('Weeknight chilli'));
    await pumpFrames(tester, frames: 16);
    expect(find.byType(BackButton), findsOneWidget);
  });

  testWidgets('a window with no room for two columns still pushes', (
    WidgetTester tester,
  ) async {
    // The sidebar is showing at this width and the pane is not. Measured on
    // what the section has, not on the window.
    await openLibrary(tester, size: halfScreen);

    expect(find.text('Choose a recipe'), findsNothing);
    await tester.tap(find.text('Weeknight chilli'));
    await pumpFrames(tester, frames: 16);

    expect(find.byType(RecipeDetailScreen), findsOneWidget);
    expect(
      tester
          .widget<RecipeDetailScreen>(find.byType(RecipeDetailScreen))
          .embedded,
      isFalse,
    );
    // Pushed over the list, so there is a way back to it.
    expect(find.byType(BackButton), findsOneWidget);
  });

  testWidgets('a phone pushes too, as it always has', (
    WidgetTester tester,
  ) async {
    await openLibrary(tester, size: const Size(390, 844));

    await tester.tap(find.text('Weeknight chilli'));
    await pumpFrames(tester, frames: 16);

    expect(find.byType(BackButton), findsOneWidget);
    expect(find.text('Blueberry overnight oats'), findsNothing);
  });
}
