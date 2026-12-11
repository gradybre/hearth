import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/shell/launch_target.dart';
import 'package:hearth/domain/models/food.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';
import '../../support/swept_surfaces.dart';

/// Review N19: a new library has little to search or repeat, and the app
/// said nothing about where to begin. A card, not a questionnaire — §12
/// keeps targets and the food profile optional and this must not quietly
/// turn either into a step.
void main() {
  Future<void> openDay(
    WidgetTester tester, {
    List<Food> foods = const <Food>[],
  }) async {
    await pumpHearthApp(tester, foods: foods, launchTarget: LaunchTarget.today);
    await pumpFrames(tester, frames: 10);
  }

  /// Scrolls the day to the card.
  ///
  /// It sits below the meals, so that N09's promise about what this screen
  /// shows without scrolling is not spent on a card about how to use it.
  Future<void> reachCard(WidgetTester tester) =>
      SweepTools(tester).bring(find.text('Getting started'));

  testWidgets('an empty library gets a short way in', (
    WidgetTester tester,
  ) async {
    await openDay(tester);
    await reachCard(tester);

    expect(find.text('Getting started'), findsOneWidget);
    expect(find.text('Log something you ate'), findsOneWidget);
    expect(find.text('Save a food you eat often'), findsOneWidget);
    expect(find.text('Set daily targets'), findsOneWidget);
    expect(find.text('Connect your household'), findsOneWidget);
  });

  testWidgets('and it says which half is shared', (WidgetTester tester) async {
    await openDay(tester);
    await reachCard(tester);

    // The distinction that decides what a partner sees. Finding it out by
    // accident is how somebody logs a week believing it is visible.
    expect(find.textContaining('shared with your household'), findsOneWidget);
    expect(find.textContaining('What you log is yours alone'), findsWidgets);
  });

  testWidgets('the two optional steps say so', (WidgetTester tester) async {
    await openDay(tester);
    await reachCard(tester);

    expect(
      find.textContaining('Optional. Without them, nothing is compared.'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Optional. Shares the library, not your diary.'),
      findsOneWidget,
    );
  });

  testWidgets('nothing is ticked, because nothing is owed', (
    WidgetTester tester,
  ) async {
    await openDay(tester);
    await reachCard(tester);

    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('Getting started'),
          matching: find.byType(Column),
        ),
        matching: find.byType(Checkbox),
      ),
      findsNothing,
      reason: 'Four unchecked boxes would read as four debts.',
    );
  });

  testWidgets('dismissing it hides it, and it stays hidden', (
    WidgetTester tester,
  ) async {
    await openDay(tester);
    await reachCard(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('getting-started-dismiss')),
    );
    await pumpFrames(tester, frames: 16);

    expect(find.text('Getting started'), findsNothing);
  });

  testWidgets('the heading keeps its words whole at 3x on a small phone', (
    WidgetTester tester,
  ) async {
    // It read "Gettin / g / starte / d" — the close button took enough of
    // the row that the heading had less width than its own longest word,
    // so the paragraph broke inside it. Nothing failed; it just could not
    // be read.
    await pumpHearthApp(
      tester,
      size: const Size(320, 568),
      textScale: 3,
      launchTarget: LaunchTarget.today,
    );
    await pumpFrames(tester, frames: 10);
    await reachCard(tester);

    final double heading = tester.getSize(find.text('Getting started')).width;
    final double card = tester
        .getSize(
          find
              .ancestor(
                of: find.text('Getting started'),
                matching: find.byType(Padding),
              )
              .first,
        )
        .width;
    expect(
      heading,
      greaterThan(card * 0.8),
      reason: 'the heading needs the row to itself once the words are big',
    );
  });

  testWidgets('a library already in use never sees it', (
    WidgetTester tester,
  ) async {
    await openDay(
      tester,
      foods: <Food>[
        aFood('Oats', id: 'a'),
        aFood('Skyr', id: 'b'),
        aFood('Rice', id: 'c'),
        aFood('Eggs', id: 'd'),
        aFood('Beans', id: 'e'),
      ],
    );

    expect(
      find.text('Getting started'),
      findsNothing,
      reason: 'A household that has been logging has answered this.',
    );
  });

  testWidgets('and no starter content is added to the library', (
    WidgetTester tester,
  ) async {
    await openDay(tester);
    await reachCard(tester);

    // The review asked for none: a library seeded with foods nobody eats is
    // worse than an empty one, because every search has to get past it.
    expect(find.text('Getting started'), findsOneWidget);
    await tester.tap(tabFor('/foods'));
    await pumpFrames(tester, frames: 12);
    expect(find.text('Oats'), findsNothing);
    expect(find.text('Chicken breast'), findsNothing);
  });
}
