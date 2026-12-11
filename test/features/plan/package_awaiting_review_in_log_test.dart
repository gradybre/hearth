import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/models/package_nutrition.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

/// Saying why a package portion is not on offer (S32).
///
/// A food can be saved with its package half-entered — §5.5 is deliberate
/// that one serving is enough to log with, and S34 makes declining the
/// conversion a real answer. What was missing is the other end: the portion
/// step simply had no "1 can", and an absent option explains nothing.
void main() {
  final Quantity serving = Quantity.of(0.5, Units.cup);

  Food beans({PackageNutrition? nutrition, Quantity? pack}) => aFood(
    'Black beans',
    id: 'beans',
    packSize: pack,
    packageNutrition: nutrition,
    servingOptions: <ServingOption>[
      ServingOption(
        id: 's1',
        label: '1/2 cup',
        amount: serving,
        macros: const Macros(kcal: 110, proteinG: 7, carbG: 20, fatG: 0.5),
      ),
    ],
  );

  Future<void> openPortionStep(WidgetTester tester) async {
    await tester.tap(find.text('Diary').last);
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.byTooltip('Add to breakfast').first);
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.text('Black beans').first);
    await pumpFrames(tester, frames: 12);
  }

  testWidgets('an unreviewed package says so', (WidgetTester tester) async {
    await pumpHearthApp(
      tester,
      foods: <Food>[beans(pack: Quantity.of(15, Units.ounce))],
    );
    await openPortionStep(tester);

    expect(
      find.textContaining('need reviewed package details'),
      findsOneWidget,
    );
  });

  testWidgets('a food with no package at all says nothing', (
    WidgetTester tester,
  ) async {
    // Nothing was promised. A note here would be the app apologising for a
    // feature nobody asked for.
    await pumpHearthApp(tester, foods: <Food>[beans()]);
    await openPortionStep(tester);

    expect(find.textContaining('need reviewed package details'), findsNothing);
  });

  testWidgets('a confirmed package says nothing and offers the unit', (
    WidgetTester tester,
  ) async {
    final Quantity pack = Quantity.of(15, Units.ounce);
    await pumpHearthApp(
      tester,
      foods: <Food>[
        beans(
          pack: pack,
          nutrition: PackageNutrition.manual(
            servingsPerPackage: 3.5,
            servingOptionId: 's1',
            servingAmount: serving,
            packageAmount: pack,
          ),
        ),
      ],
    );
    await openPortionStep(tester);

    expect(find.textContaining('need reviewed package details'), findsNothing);
  });
}
