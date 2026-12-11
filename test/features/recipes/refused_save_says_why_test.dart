import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/widgets/error_summary.dart';
import 'package:hearth/data/local/hearth_database.dart';

import '../../support/app_harness.dart';

/// The recipe editor's half of review F01.
///
/// Smaller than the food editor's — a recipe has two blocking fields and both
/// sit at the top of the form, so nothing here was ever below the fold. But a
/// save that changes nothing visible is still a save that said nothing, and
/// somebody listening to the screen was given no reason whatsoever.
void main() {
  Future<void> openNewRecipe(WidgetTester tester) async {
    await addRecipeVia(tester, 'Write or paste a recipe');
    await pumpFrames(tester, frames: 12);
  }

  testWidgets('a nameless recipe is told so, in a summary', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await pumpHearthApp(tester);
    await openNewRecipe(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await pumpFrames(tester, frames: 20);

    expect(find.byType(FormErrorSummary), findsOneWidget);
    expect(find.text('Go to title'), findsOneWidget);
    expect(await db.select(db.recipes).get(), isEmpty);
  });

  testWidgets('and the cursor lands in the title', (WidgetTester tester) async {
    await pumpHearthApp(tester);
    await openNewRecipe(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await pumpFrames(tester, frames: 20);

    expect(FocusManager.instance.primaryFocus?.debugLabel, 'recipe-title');
  });

  testWidgets('nothing is said before Save is pressed', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(tester);
    await openNewRecipe(tester);

    expect(find.byType(FormErrorSummary), findsNothing);
  });
}
