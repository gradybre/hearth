import 'package:hearth/domain/foods/us_pack_conventions.dart';
import 'package:hearth/domain/models/food.dart';

import '../../tool/seeder/batch.dart';
import '../../tool/seeder/build_food.dart';

/// A small, fake-but-realistic library for the linking rules.
///
/// Invented products with invented barcodes: nothing here is read from the
/// household's own data, and nothing here should ever be. The numbers are
/// plausible label readings because the point is to catch a matcher that
/// takes the wrong food, and an obviously fake library would not.
///
/// Built through [SeedFoodBuilder] rather than hand-assembled, so these
/// fixtures exercise the same path a real batch takes. A builder that stopped
/// producing a package relationship would fail these too, which is the point.
abstract final class SeedFixtures {
  static const String household = 'household-fixture';

  /// The canned corn the brief names, as a batch row.
  static SeedFood cornRow({
    required String name,
    required String barcode,
    double sodiumMg = 180,
    bool isDefault = true,
  }) => SeedFood(
    name: name,
    brand: 'Harvest Table',
    barcode: barcode,
    packAmount: 15.25,
    packUnitId: 'oz',
    category: PackCategory.cannedOrJarred,
    servingsPerPackage: 3.5,
    isDefault: isDefault,
    decision: RowDecision.approved,
    servings: <SeedServing>[
      SeedServing(
        label: '1/2 cup',
        amount: 0.5,
        unitId: 'cup',
        kcal: 60,
        proteinG: 1,
        carbG: 13,
        fatG: 0.5,
        fiberG: 2,
        sodiumMg: sodiumMg,
      ),
    ],
  );

  static SeedFood get chickenRow => const SeedFood(
    name: 'Chicken Breast',
    packAmount: 1.25,
    packUnitId: 'lb',
    category: PackCategory.freshMeat,
    isDefault: true,
    decision: RowDecision.approved,
    servings: <SeedServing>[
      SeedServing(
        label: '4 oz',
        amount: 4,
        unitId: 'oz',
        kcal: 120,
        proteinG: 26,
        carbG: 0,
        fatG: 1.5,
      ),
    ],
  );

  static SeedFood get groundBeefRow => const SeedFood(
    name: 'Ground Beef',
    packAmount: 1,
    packUnitId: 'lb',
    category: PackCategory.freshMeat,
    isDefault: true,
    decision: RowDecision.approved,
    servings: <SeedServing>[
      SeedServing(
        label: '4 oz',
        amount: 4,
        unitId: 'oz',
        kcal: 280,
        proteinG: 19,
        carbG: 0,
        fatG: 22,
      ),
    ],
  );

  /// A dry good whose label states only a weight: no cup reading, no pack
  /// relationship, so a volume line has nothing to stand on.
  static SeedFood get weightOnlyRow => const SeedFood(
    name: 'Almond Flour',
    category: PackCategory.dryGood,
    isDefault: true,
    decision: RowDecision.approved,
    servings: <SeedServing>[
      SeedServing(
        label: '28 g',
        amount: 28,
        unitId: 'g',
        kcal: 160,
        proteinG: 6,
        carbG: 6,
        fatG: 14,
      ),
    ],
  );

  static Food _build(SeedFood row) {
    final ({Food? food, List<String> problems}) built = SeedFoodBuilder.build(
      row,
      householdId: household,
    );
    if (built.food == null) {
      throw StateError(
        'fixture "${row.name}" did not build: ${built.problems}',
      );
    }
    return built.food!;
  }

  static Food get lessSodiumCorn => _build(
    cornRow(
      name: 'Whole Kernel Corn, 50% Less Sodium',
      barcode: '09900000001',
      sodiumMg: 180,
    ),
  );

  /// The regular can, so "variant safety" has two real things to confuse.
  static Food get regularCorn => _build(
    cornRow(name: 'Whole Kernel Corn', barcode: '09900000002', sodiumMg: 360),
  );

  static Food get chickenBreast => _build(chickenRow);
  static Food get groundBeef => _build(groundBeefRow);
  static Food get almondFlour => _build(weightOnlyRow);

  /// The library with one corn in it — the ordinary case.
  static List<Food> get library => <Food>[
    lessSodiumCorn,
    chickenBreast,
    groundBeef,
    almondFlour,
  ];

  /// The library with both corns — the variant-safety case.
  static List<Food> get libraryWithBothCorns => <Food>[
    lessSodiumCorn,
    regularCorn,
    chickenBreast,
    groundBeef,
    almondFlour,
  ];
}
