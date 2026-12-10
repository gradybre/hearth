import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/models/package_nutrition.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

/// Whether a food is waiting on package review (S32).
///
/// The portion step offers package and weight units only when there is a
/// conversion to compute them from. Saying so is the point: an option that
/// is simply absent reads as the app having forgotten what somebody typed.
void main() {
  final Quantity serving = Quantity.of(0.5, Units.cup);
  final Quantity pack = Quantity.of(15, Units.ounce);

  Food food({Quantity? packSize, PackageNutrition? nutrition}) => Food(
    id: 'f1',
    householdId: 'h1',
    name: 'Black beans',
    source: FoodSource.manual,
    packSize: packSize,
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

  test('a package with no conversion is waiting', () {
    expect(food(packSize: pack).awaitsPackageReview, isTrue);
  });

  test('no package size at all is not waiting', () {
    // Nothing was promised, so there is nothing to explain. A note here
    // would be the app apologising for a feature nobody asked for.
    expect(food().awaitsPackageReview, isFalse);
  });

  test('a confirmed conversion is not waiting', () {
    expect(
      food(
        packSize: pack,
        nutrition: PackageNutrition.manual(
          servingsPerPackage: 3.5,
          servingOptionId: 's1',
          servingAmount: serving,
          packageAmount: pack,
        ),
      ).awaitsPackageReview,
      isFalse,
    );
  });

  test('a stale conversion is waiting again', () {
    // The package changed under a relationship that was reviewed against the
    // old one. R10 says stop computing from it; S32 says say so.
    expect(
      food(
        packSize: Quantity.of(20, Units.ounce),
        nutrition: PackageNutrition.manual(
          servingsPerPackage: 3.5,
          servingOptionId: 's1',
          servingAmount: serving,
          packageAmount: pack,
        ),
      ).awaitsPackageReview,
      isTrue,
    );
  });
}
