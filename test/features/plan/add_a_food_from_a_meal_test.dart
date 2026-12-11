import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/local/hearth_database.dart';

import '../../support/app_harness.dart';

/// Making a food that is nowhere yet, from inside the meal (spec §5.2,
/// S01–S05).
///
/// The only way a new food could enter this sheet was an Open Food Facts or
/// USDA search result. A food in neither — the deli counter, the bulk bins,
/// your own cooking, which is exactly what §5.5 says manual entry is for —
/// could not be logged from a meal at all. You left the meal, went to Foods,
/// made it, came back, and searched for it again.
void main() {
  Future<void> openLogSheet(WidgetTester tester) async {
    await tester.tap(find.text('Diary').last);
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.byTooltip('Add to breakfast').first);
    await pumpFrames(tester, frames: 12);
  }

  Future<void> reveal(WidgetTester tester, Finder target) async {
    if (target.evaluate().isNotEmpty) return;
    await tester.scrollUntilVisible(
      target,
      240,
      scrollable: find.byType(Scrollable).last,
    );
    await pumpFrames(tester);
  }

  testWidgets('the sheet offers the ways in', (WidgetTester tester) async {
    await pumpHearthApp(tester);
    await openLogSheet(tester);

    final Finder button = find.byKey(const Key('log-add-new-food'));
    await reveal(tester, button);
    expect(button, findsOneWidget);

    await tester.tap(button);
    await pumpFrames(tester, frames: 14);

    // The same three ways the Foods screen offers, which is the point: one
    // way in, reachable from both places.
    expect(find.text('Scan a barcode'), findsOneWidget);
    expect(find.text('Enter it by hand'), findsOneWidget);
  });

  testWidgets('a food entered by hand comes back to this meal', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await pumpHearthApp(tester);
    await openLogSheet(tester);

    final Finder button = find.byKey(const Key('log-add-new-food'));
    await reveal(tester, button);
    await tester.tap(button);
    await pumpFrames(tester, frames: 14);
    await tester.tap(find.text('Enter it by hand'));
    await pumpFrames(tester, frames: 14);

    await tester.enterText(find.byType(TextField).first, 'Deli turkey');
    await pumpFrames(tester);
    await tester.enterText(
      find
          .descendant(
            of: find
                .ancestor(
                  of: find.text('Amount'),
                  matching: find.byType(Column),
                )
                .first,
            matching: find.byType(TextField),
          )
          .first,
      '100',
    );
    await pumpFrames(tester);
    await tester.enterText(
      find
          .descendant(
            of: find
                .ancestor(of: find.text('kcal'), matching: find.byType(Column))
                .first,
            matching: find.byType(TextField),
          )
          .first,
      '104',
    );
    await pumpFrames(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await pumpFrames(tester, frames: 30);

    // Back in the sheet that was already open, on the food just made —
    // one portion step, not two. The editor carries no intent from here
    // precisely so it does not stack a second sheet on this one.
    expect(find.widgetWithText(FilledButton, 'Log it'), findsOneWidget);
    expect(find.text('Deli turkey'), findsWidgets);
    expect(await db.select(db.foods).get(), hasLength(1));
    expect(await db.select(db.mealPlanEntries).get(), isEmpty);

    await tester.tap(find.widgetWithText(FilledButton, 'Log it'));
    await pumpFrames(tester, frames: 24);

    final List<MealPlanEntryRow> entries = await db
        .select(db.mealPlanEntries)
        .get();
    expect(entries, hasLength(1));
    expect(entries.single.refId, (await db.select(db.foods).get()).single.id);
  });
}
