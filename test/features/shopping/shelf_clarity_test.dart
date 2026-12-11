import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/shopping/shopping_line.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

/// Review N16: a row read "8.01 oz" of a 227-gram need and chained its
/// context with centred dots. The list's arithmetic is unchanged; what the
/// row says about it is not.
void main() {
  Future<void> openList(
    WidgetTester tester, {
    required List<ShoppingLine> lines,
    List<Food> foods = const <Food>[],
  }) async {
    await pumpHearthApp(tester, shoppingLines: lines, foods: foods);
    await tester.tap(tabFor('/shopping'));
    await pumpFrames(tester, frames: 8);
  }

  ShoppingLine weighed(
    String name, {
    required double grams,
    double? haveGrams,
    bool byHand = false,
    String? foodId,
  }) => ShoppingLine(
    key: name,
    name: name,
    foodId: foodId,
    planned: <Quantity>[Quantity.of(grams, Units.gram)],
    onHand: haveGrams == null ? null : Quantity.of(haveGrams, Units.gram),
    isManual: byHand,
  );

  testWidgets('the shelf figure loses the conversion noise', (
    WidgetTester tester,
  ) async {
    await openList(
      tester,
      lines: <ShoppingLine>[
        weighed('Mince', grams: 1600),
        weighed('Butter', grams: 227),
      ],
    );

    expect(find.text('3.5 lb'), findsOneWidget);
    expect(find.text('8 oz'), findsOneWidget);
    expect(
      find.text('3.53 lb'),
      findsNothing,
      reason: 'Two decimals of a converted figure is what N16 objected to.',
    );
    expect(find.text('8.01 oz'), findsNothing);
  });

  testWidgets('each fact gets its own line, not a dot chain', (
    WidgetTester tester,
  ) async {
    await openList(
      tester,
      lines: <ShoppingLine>[
        weighed('Butter', grams: 454, haveGrams: 113, byHand: true),
      ],
    );

    expect(find.text('added by hand'), findsOneWidget);
    expect(find.text('have 4 oz'), findsOneWidget);
    for (final Text text in tester.widgetList<Text>(find.byType(Text))) {
      expect(
        text.data ?? '',
        isNot(contains(' · ')),
        reason: 'The brief rules out centred-dot separators.',
      );
    }
  });

  testWidgets('a screen reader still hears the row as one sentence', (
    WidgetTester tester,
  ) async {
    await openList(
      tester,
      lines: <ShoppingLine>[
        weighed('Butter', grams: 454, haveGrams: 113, byHand: true),
      ],
    );

    final Finder row = find.ancestor(
      of: find.text('Butter'),
      matching: find.byType(Semantics),
    );
    expect(
      tester
          .widgetList<Semantics>(row)
          .any(
            (Semantics s) =>
                (s.properties.label ?? '').contains('added by hand. have 4 oz'),
          ),
      isTrue,
      reason: 'Lines on the page, one sequence in the ear.',
    );
  });

  testWidgets('a rebuild says what it will replace and what it will keep', (
    WidgetTester tester,
  ) async {
    await openList(
      tester,
      lines: <ShoppingLine>[
        weighed('Mince', grams: 1600),
        weighed('Rice', grams: 500),
        weighed('Napkins', grams: 100, byHand: true),
      ],
    );

    await tester.tap(find.text('More'));
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.text('Manage list'));
    await pumpFrames(tester, frames: 16);

    expect(
      find.text(
        'This will rebuild 2 lines from the plan and keep 1 you added by hand.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a list with nothing added by hand says only what it replaces', (
    WidgetTester tester,
  ) async {
    await openList(
      tester,
      lines: <ShoppingLine>[weighed('Mince', grams: 1600)],
    );

    await tester.tap(find.text('More'));
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.text('Manage list'));
    await pumpFrames(tester, frames: 16);

    expect(
      find.text('This will rebuild 1 line from the plan.'),
      findsOneWidget,
    );
  });

  testWidgets('a weight with no known package offers to record one', (
    WidgetTester tester,
  ) async {
    await openList(
      tester,
      lines: <ShoppingLine>[weighed('Butter', grams: 454, foodId: 'butter')],
      foods: <Food>[aFood('Butter', id: 'butter')],
    );

    // The shelf is where you find out the pack size was missing, so the
    // door to recording it is on the sheet that answers "how much do I buy".
    await tester.tap(find.text('1 lb'));
    await pumpFrames(tester, frames: 12);

    expect(
      find.byKey(const ValueKey<String>('set-package-size')),
      findsOneWidget,
    );
  });

  testWidgets('and a count does not, because a count is already the answer', (
    WidgetTester tester,
  ) async {
    await openList(
      tester,
      lines: <ShoppingLine>[
        ShoppingLine(
          key: 'Eggs',
          name: 'Eggs',
          foodId: 'eggs',
          planned: <Quantity>[Quantity.of(12, Units.item)],
        ),
      ],
      foods: <Food>[aFood('Eggs', id: 'eggs')],
    );

    await tester.tap(find.text('12'));
    await pumpFrames(tester, frames: 12);

    expect(
      find.byKey(const ValueKey<String>('set-package-size')),
      findsNothing,
      reason: 'Twelve eggs is the number you carry to the till.',
    );
  });
}
