import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/widgets/error_summary.dart';
import 'package:hearth/data/local/hearth_database.dart';

import '../../support/app_harness.dart';

/// A save that refuses says what is wrong and takes you to it (review F01).
///
/// `_save` used to set `_showErrors` and return. Every message was rendered
/// inline beside its own field, which reads well if you can see the field —
/// and if the field is below the fold, pressing Save appears to do nothing
/// whatsoever. The button does not change, nothing scrolls, nothing is
/// announced. Somebody with a long form and a bad serving amount on row three
/// has no way to learn why their food will not save.
void main() {
  Future<void> openNewFood(WidgetTester tester) async {
    await tester.tap(find.text('Foods').last);
    await pumpFrames(tester);
    await tester.tap(find.text('Add food'));
    await pumpFrames(tester);
    await tester.tap(find.text('Enter it by hand'));
    await pumpFrames(tester);
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await pumpFrames(tester, frames: 20);
  }

  testWidgets('a nameless food is told so, in a summary', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await pumpHearthApp(tester);
    await openNewFood(tester);
    await save(tester);

    expect(find.byType(FormErrorSummary), findsOneWidget);
    expect(find.text('Check 1 item to save'), findsOneWidget);
    expect(find.text('A food needs a name.'), findsWidgets);
    expect(await db.select(db.foods).get(), isEmpty);
  });

  testWidgets('the summary offers to go to the first field', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(tester);
    await openNewFood(tester);
    await save(tester);

    expect(find.text('Go to name'), findsOneWidget);
  });

  testWidgets('and the cursor is put in that field without being asked', (
    WidgetTester tester,
  ) async {
    // The focus, not only the scroll. Somebody navigating by keyboard or
    // listening to a screen reader would otherwise be told a field exists
    // and left where they were.
    await pumpHearthApp(tester);
    await openNewFood(tester);
    await save(tester);

    final FocusNode? focused = FocusManager.instance.primaryFocus;
    expect(focused, isNotNull);
    expect(focused!.debugLabel, 'food-name');
  });

  testWidgets('a bad serving amount is counted alongside the name', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(tester);
    await openNewFood(tester);

    // Touch the opening row's amount so it is nobody's starter any more, and
    // make it unreadable.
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
      '0',
    );
    await pumpFrames(tester);
    await save(tester);

    expect(find.text('Check 3 items to save'), findsOneWidget);
    expect(
      find.text('A serving amount has to be more than zero.'),
      findsWidgets,
    );
  });

  testWidgets('a valid food still saves, with no summary', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await pumpHearthApp(tester);
    await openNewFood(tester);
    await tester.enterText(find.byType(TextField).first, 'Greek yogurt');
    await pumpFrames(tester);
    await save(tester);

    expect(find.byType(FormErrorSummary), findsNothing);
    expect(await db.select(db.foods).get(), hasLength(1));
  });

  testWidgets('the summary is not shown before Save is pressed', (
    WidgetTester tester,
  ) async {
    // Flagging on arrival would put a panel of complaints in front of
    // somebody who has not typed anything yet.
    await pumpHearthApp(tester);
    await openNewFood(tester);

    expect(find.byType(FormErrorSummary), findsNothing);
  });
}
