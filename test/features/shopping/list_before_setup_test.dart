import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/providers.dart';
import 'package:hearth/domain/shopping/shopping_line.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart';

/// The shopping task, before the setup for it (review §6.2.5, §7.7).
///
/// "Shopping's large date/setup card and Build button precede the actual
/// shopping task." Measured rather than judged: on a 390x844 phone the card
/// is 244 points of a 605-point viewport and the first line starts at y=419.
/// At twice the text on a small phone it is 398 points of a 401-point
/// viewport — no list line is on screen at all, and the first one is not even
/// built into the tree.
///
/// The range is a fact you check once to be sure you are looking at the right
/// list. The list is the reason the screen exists.
void main() {
  const String rangeLabel = '9/30 – 10/6';
  int order = 0;
  ShoppingLine line(
    String name, {
    String? store,
    bool ticked = false,
    bool manual = false,
  }) => ShoppingLine(
    key: name.toLowerCase().replaceAll(' ', '-'),
    name: name,
    planned: <Quantity>[Quantity.of(2, Units.pound)],
    checked: ticked,
    storeTag: store,
    isManual: manual,
    sortOrder: order++,
  );

  List<ShoppingLine> aList() => <ShoppingLine>[
    line('Ground beef', store: 'Costco'),
    line('Chicken breast', store: 'Costco', ticked: true),
    line('Rolled oats', store: 'Costco'),
    line('Greek yogurt', store: "Trader Joe's"),
    line('Whole milk'),
    line('Coffee beans'),
  ];

  Future<void> openShopping(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double scale = 1,
    List<ShoppingLine>? lines,
  }) async {
    await pumpHearthApp(
      tester,
      size: size,
      textScale: scale,
      shoppingLines: lines ?? aList(),
    );
    await tester.tap(tabFor('/shopping'));
    await pumpFrames(tester, frames: 12);
    // The placement of the reviewed range must not depend on the current
    // month or on whether the CI runner has crossed midnight before us.
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
        .read(shoppingRangeProvider.notifier)
        .set(from: DateTime(2026, 9, 30), to: DateTime(2026, 10, 6));
    await pumpFrames(tester);
  }

  /// Where the tab bar starts, which is where the screen stops.
  ///
  /// `findsOneWidget` is not "on screen": a `ListView` builds a little past
  /// its viewport, so both of these passed while the first line sat 160
  /// points below the fold. Position is the only honest question here.
  double foldAt(WidgetTester tester) {
    // The action bar, when there is one: it sits *above* the tab bar, so
    // measuring against the tabs called a row visible that the bar was
    // covering. The list ends where the bar begins.
    //
    // The tab itself, not the word in it. The word is gone once the bar
    // has no room for four of them, and it was never the fold anyway —
    // it sits below the icon, so the old measure handed the list thirty
    // points of tab bar to be "visible" in.
    final double tabs = tester.getTopLeft(tabFor('/recipes')).dy;
    final Finder add = find.text('Add item').hitTestable();
    if (add.evaluate().isNotEmpty) {
      final double actions = tester.getTopLeft(add).dy;
      return actions < tabs ? actions : tabs;
    }
    return tabs;
  }

  testWidgets('the first thing to buy is above the fold', (
    WidgetTester tester,
  ) async {
    await openShopping(tester);

    final double first = tester.getTopLeft(find.text('Ground beef')).dy;
    final double fold = foldAt(tester);

    expect(
      first,
      lessThan(fold),
      reason: 'the first line starts $first points down, the fold is $fold',
    );
    // And not merely on screen by a hair: the setup above it was 244 points
    // of a 605-point viewport, which is the complaint.
    expect(first, lessThan(fold * 0.45));
  });

  testWidgets('and still is at twice the text on a small phone', (
    WidgetTester tester,
  ) async {
    // The strongest case, and the one that was hopeless: 398 points of setup
    // in a 401-point viewport. Dynamic type is honoured, not capped
    // (spec §6.3), so what has to give is the setup's claim to the screen.
    await openShopping(tester, size: const Size(320, 640), scale: 2);

    final double first = tester.getTopLeft(find.text('Ground beef')).dy;

    expect(
      first,
      lessThan(foldAt(tester)),
      reason: 'not one line of the list is on screen',
    );
  });

  testWidgets('the header is what is left, and no longer a date range', (
    WidgetTester tester,
  ) async {
    // The dates shrank from a title-faced picker to a line beside the count,
    // and then went entirely: a list filled by adding recipes to it does not
    // cover a stretch of days, so a range printed over it was describing the
    // last build rather than the list (spec §5.7, as amended).
    await openShopping(tester);

    expect(
      find.text('5 left to buy'),
      findsOneWidget,
      reason: 'the count of what is left is the fact a shop wants',
    );
    expect(find.text(rangeLabel), findsNothing);
  });

  group('setup moves behind Manage list', () {
    testWidgets('the seasonings switch and the build leave the list screen', (
      WidgetTester tester,
    ) async {
      await openShopping(tester);

      expect(find.text('Include seasonings'), findsNothing);
      expect(find.text('Build from the plan'), findsNothing);
      expect(find.text('More'), findsOneWidget);
      expect(find.text('Manage list'), findsNothing);
    });

    testWidgets('and are all still there behind it, dates included', (
      WidgetTester tester,
    ) async {
      await openShopping(tester);
      await tester.tap(find.text('More'));
      await pumpFrames(tester, frames: 12);
      await tester.tap(find.text('Manage list'));
      await pumpFrames(tester, frames: 12);

      expect(find.text('Include seasonings'), findsOneWidget);
      expect(find.text('Build from the plan'), findsOneWidget);
      expect(
        find.text(rangeLabel),
        findsOneWidget,
        reason: 'the range is a parameter of the build, shown beside it',
      );
    });

    testWidgets('and clearing it is not in here', (WidgetTester tester) async {
      // Clearing belongs to More, away from adding groceries and separate
      // from the plan-build settings.
      await openShopping(tester);
      await tester.tap(find.text('More'));
      await pumpFrames(tester, frames: 12);
      expect(find.text('Clear the list'), findsOneWidget);
      await tester.tap(find.text('Manage list'));
      await pumpFrames(tester, frames: 12);

      expect(find.text('Clear the list'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Clear the list'),
        ),
        findsNothing,
      );
    });

    testWidgets('an empty list leads with the two ways to fill it', (
      WidgetTester tester,
    ) async {
      // An empty list is a setup task; a full one is not. What it asks is
      // which way in you want, not which dates — those belong to one of the
      // two answers and are asked on the next screen.
      await openShopping(tester, lines: const <ShoppingLine>[]);

      expect(find.text('Add item'), findsOneWidget);
      expect(find.text('Build from the plan'), findsOneWidget);
      expect(find.text('Manage list'), findsNothing);
      expect(find.text(rangeLabel), findsNothing);
    });
  });

  group('the things the render turned up', () {
    testWidgets('export is reachable without scrolling past the list', (
      WidgetTester tester,
    ) async {
      // The compact bar opens More at ordinary text sizes without asking
      // the shopper to walk past every grocery to reach sharing.
      await openShopping(tester);
      expect(find.text('More').hitTestable(), findsOneWidget);
      await tester.tap(find.text('More'));
      await pumpFrames(tester, frames: 12);

      expect(find.text('Share or export'), findsOneWidget);
      final double y = tester.getTopLeft(find.text('Share or export')).dy;
      expect(y, lessThan(844), reason: 'the export is $y points down');
    });

    testWidgets('a line added by hand says that it was', (
      WidgetTester tester,
    ) async {
      // Indistinguishable from a plan-derived line, so a rebuild that would
      // keep it and a rebuild that would not look identical beforehand.
      await openShopping(
        tester,
        lines: <ShoppingLine>[
          line('Ground beef', store: 'Costco'),
          line('Paper towels', manual: true),
        ],
      );

      expect(find.textContaining('added by hand'), findsOneWidget);
    });
  });
}
