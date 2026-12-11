import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:hearth/features/plan/log_sheet.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';
import '../../support/swept_surfaces.dart';

/// The log sheet's action is on screen when the sheet opens.
///
/// Logging speed is the success bar, and a sheet that opens with its own
/// confirm button below the fold costs a drag before every meal. This is not
/// hypothetical: the sheet opened at half the screen, the deepest ordinary
/// confirm view came to eight pixels less than that, and the eight pixels
/// were luck. Changing the sans to Inter wrapped the action's label onto its
/// own line, the view grew by fifty pixels, and the button went off the
/// bottom of a 390×844 phone — caught by a save test that happened to tap
/// it, which is a thin thread to hang this on.
///
/// So it is asserted directly, for the deepest view this sheet draws at
/// ordinary text: a package food carrying a weight serving, a volume
/// serving and an approximate package note, on a day that is not today.
void main() {
  Food corn() => aFood(
    'Corn',
    id: 'corn',
    servingOptions: <ServingOption>[
      aServing(
        id: 'corn-cup',
        label: 'Label cup',
        amount: 125,
        unit: Units.gram,
        macros: const Macros(kcal: 120, proteinG: 4, carbG: 25, fatG: 1),
      ),
      aServing(
        id: 'corn-g',
        amount: 100,
        unit: Units.gram,
        macros: const Macros(kcal: 96, proteinG: 3, carbG: 21, fatG: 1),
      ),
    ],
  );

  for (final ({String name, Size size}) phone in <({String name, Size size})>[
    (name: '390×844', size: const Size(390, 844)),
    (name: '320×568', size: const Size(320, 568)),
  ]) {
    testWidgets('the confirm action is on screen on a ${phone.name} phone', (
      WidgetTester tester,
    ) async {
      await pumpHearthApp(tester, size: phone.size, foods: <Food>[corn()]);
      unawaited(
        showLogSheet(
          tester.element(find.byType(Scaffold).first),
          date: DateTime.now().add(const Duration(days: 1)),
          slot: MealSlot.lunch,
        ),
      );
      await pumpFrames(tester, frames: 12);
      // The picker is a list and the food is at the foot of it on a small
      // screen, so reach it rather than tapping where it would be on a
      // bigger phone. Choosing it is what opens the confirm view this test
      // is about.
      await SweepTools(tester).reach(find.text('Corn').last);
      await pumpFrames(tester, frames: 12);

      // Scoped to the sheet. The diary is underneath it and has a filled
      // Log food button of its own, which is drawn but unreachable behind a
      // modal — exactly the state this test exists to catch, found on the
      // wrong widget.
      final Finder action = find.descendant(
        of: find.byType(DraggableScrollableSheet),
        matching: find.byType(FilledButton),
      );
      expect(action, findsAtLeastNWidgets(1));
      final Rect bounds = tester.getRect(action.first);
      final Rect screen = Rect.fromLTWH(
        0,
        0,
        phone.size.width,
        phone.size.height,
      );
      expect(
        screen.contains(bounds.topLeft) && screen.contains(bounds.bottomRight),
        isTrue,
        reason:
            'the sheet opened with its action at $bounds, outside $screen — '
            'raise initialChildSize, or make the action row shorter',
      );
      expect(
        action.first.hitTestable().evaluate(),
        isNotEmpty,
        reason: 'the action is drawn but cannot be tapped where it is',
      );
    });
  }
}
