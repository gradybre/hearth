import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/app/widgets/screen_title.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';
import '../../support/swept_surfaces.dart';

/// A screen at three times the text is still a screen (spec §6.3).
///
/// Everything in Hearth scales without limit except one face: the 45pt serif
/// a screen states its own name in. At 3x that is 135 points a line, and on a
/// 320pt phone "Where did you eat?" runs to four of them — a viewport with a
/// title in it and nothing else, no list, no search, nothing to act on until
/// you have scrolled past a wall of your own screen's name.
///
/// The cap is on the display face alone. Every other word on these screens —
/// the instruction under the title, the menu rows, the search field, the
/// buttons — keeps growing at whatever the OS asks for, which is the part of
/// §6.3 that matters: the person who set 3x set it to read the content.
void main() {
  Food item(String name, String restaurant) => aFood(
    name,
    id: 'f-${name.toLowerCase()}',
    brand: restaurant,
    source: FoodSource.restaurant,
    servingOptions: <ServingOption>[
      aServing(
        amount: 4,
        unit: Units.ounce,
        macros: const Macros(kcal: 250, proteinG: 13),
      ),
    ],
  );

  Future<void> openRestaurants(WidgetTester tester) async {
    await pumpHearthApp(
      tester,
      // The smallest phone the app supports, at the largest text it offers.
      size: const Size(320, 568),
      textScale: 3,
      foods: <Food>[item('Nuggets', 'Freddys'), item('Falafel', 'Cava')],
    );
    await pumpFrames(tester, frames: 12);
    await addRecipeVia(tester, 'Build what you ordered');
    await pumpFrames(tester, frames: 16);
  }

  /// How much of the window a title is allowed to be.
  ///
  /// Half, which is generous: uncapped, "Where did you eat?" ran to four
  /// 135pt lines on this phone — 540 points of a 568 point screen.
  void expectFitsInHalf(WidgetTester tester, String title) {
    final double window =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(
      tester.getSize(find.text(title)).height,
      lessThan(window / 2),
      reason: '"$title" is more than half of a 320pt phone at 3x text',
    );
  }

  group('a screen title cannot be the whole screen', () {
    testWidgets('the restaurant list has its search field on screen', (
      WidgetTester tester,
    ) async {
      await openRestaurants(tester);

      expectFitsInHalf(tester, 'Where did you eat?');
      expect(
        find.byType(TextField).hitTestable(),
        findsOneWidget,
        reason: 'nothing on this screen could be acted on without scrolling',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets("and a chain's name does not fill its menu", (
      WidgetTester tester,
    ) async {
      await openRestaurants(tester);
      // Below the fold on this phone, which is the screen behaving: the
      // claim is about the title, not about a list fitting in a viewport
      // three times too small for it.
      await SweepTools(tester).reach(find.text('Freddys'));

      expectFitsInHalf(tester, 'Freddys');
      expect(find.byKey(const Key('restaurant-items')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the cap is on the display face only', () {
    Future<void> pumpTitle(WidgetTester tester, double scale) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: HearthTheme.light(),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: const Scaffold(body: ScreenTitle('Where did you eat?')),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('it grows with the OS up to the cap', (
      WidgetTester tester,
    ) async {
      await pumpTitle(tester, 1.4);
      final Text title = tester.widget<Text>(find.text('Where did you eat?'));
      expect(title.textScaler, const TextScaler.linear(1.4));
    });

    testWidgets('and stops there rather than at the OS setting', (
      WidgetTester tester,
    ) async {
      await pumpTitle(tester, 3);
      final Text title = tester.widget<Text>(find.text('Where did you eat?'));
      expect(title.textScaler, const TextScaler.linear(ScreenTitle.maxScale));
      expect(ScreenTitle.maxScale, lessThan(3));
    });
  });
}
