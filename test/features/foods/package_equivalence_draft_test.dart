import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/package_nutrition.dart';
import 'package:hearth/domain/recipes/macro_calculator.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:hearth/features/foods/food_draft.dart';

import '../../support/fixtures.dart';

/// The four equivalences version 1 could not state (spec §4 contract 2,
/// R9–R13; screen S35).
///
/// Phase 2a built the whole model — package↔mass, volume↔volume, named
/// counts, multipacks — and nothing outside its own file ever wrote one. The
/// draft only ever built `PackageNutrition.manual`, and the validator
/// hard-required a mass package against a volume serving, so a 16 oz bag of
/// 28 g servings and a box of six bars were both unsayable through the only
/// editor there is. These are the branches that make them sayable.
void main() {
  /// A draft for one relationship, with the fields that shape wants.
  FoodDraft draftFor(
    PackageEquivalence relation, {
    required String packSize,
    required String count,
    required String servingAmount,
    required String servingUnit,
    PackageNutritionBasis basis = PackageNutritionBasis.asPackaged,
  }) => FoodDraft(
    name: 'Test food',
    packSize: packSize,
    servingsPerPackage: count,
    packageServingId: 'anchor',
    packageEquivalence: relation,
    packageBasis: basis,
    servings: <ServingDraft>[
      ServingDraft(
        id: 'anchor',
        amount: servingAmount,
        unitId: servingUnit,
        kcal: '100',
      ),
    ],
  );

  group('a weighed package against a weighed serving (packageToMass)', () {
    final FoodDraft bag = draftFor(
      PackageEquivalence.packageToMass,
      packSize: '16 oz',
      count: '16',
      servingAmount: '28',
      servingUnit: 'g',
    );

    test('validates, where version 1 demanded a volume serving', () {
      expect(bag.packageNutritionError, isNull);
      expect(bag.packageNutritionNeedsConfirmation, isTrue);
    });

    test('confirms as version 2, carrying the relation it states', () {
      final PackageNutrition? saved = bag
          .confirmPackageNutrition()
          .originalPackageNutrition;
      expect(saved?.isValid, isTrue);
      expect(saved?.version, 2);
      expect(saved?.relation, PackageEquivalence.packageToMass);
      expect(saved?.status, PackageEquivalenceStatus.confirmed);
    });

    test('states no density, because it has a mass on both sides', () {
      expect(bag.packageGramsPerMillilitre, isNull);
      final Food food = bag.confirmPackageNutrition().toFood();
      expect(food.packageGramsPerMillilitre, isNull);
      // The relationship is still live: it answers a whole-package count,
      // which is the thing it actually knows.
      expect(food.activePackageServing?.id, 'anchor');
      expect(food.servingsPerActivePackage, 16);
    });

    test('a volume serving is refused, and says which kind it wants', () {
      final FoodDraft wrong = draftFor(
        PackageEquivalence.packageToMass,
        packSize: '16 oz',
        count: '16',
        servingAmount: '1',
        servingUnit: 'cup',
      );
      expect(wrong.packageNutritionError, contains('by weight'));
    });
  });

  group('a liquid package against a volume serving (volumeToVolume)', () {
    final FoodDraft bottle = draftFor(
      PackageEquivalence.volumeToVolume,
      packSize: '16 fl oz',
      count: '2',
      servingAmount: '8',
      servingUnit: 'fl_oz',
    );

    test('validates and confirms as version 2', () {
      expect(bottle.packageNutritionError, isNull);
      final PackageNutrition? saved = bottle
          .confirmPackageNutrition()
          .originalPackageNutrition;
      expect(saved?.relation, PackageEquivalence.volumeToVolume);
      expect(saved?.isValid, isTrue);
    });

    test('a weighed package is refused: this shape says litres', () {
      final FoodDraft wrong = draftFor(
        PackageEquivalence.volumeToVolume,
        packSize: '16 oz',
        count: '2',
        servingAmount: '8',
        servingUnit: 'fl_oz',
      );
      expect(wrong.packageNutritionError, contains('a volume'));
    });
  });

  group('named pieces in a measured package (namedCount)', () {
    final FoodDraft bulb = draftFor(
      PackageEquivalence.namedCount,
      packSize: '60 g',
      count: '12',
      servingAmount: '1',
      servingUnit: 'clove',
    );

    test('a counted serving is what this shape wants', () {
      expect(bulb.packageNutritionError, isNull);
      final PackageNutrition? saved = bulb
          .confirmPackageNutrition()
          .originalPackageNutrition;
      expect(saved?.relation, PackageEquivalence.namedCount);
      expect(saved?.isValid, isTrue);
    });

    test('the count field asks about pieces, not servings', () {
      final FoodDraft blank = draftFor(
        PackageEquivalence.namedCount,
        packSize: '60 g',
        count: '',
        servingAmount: '1',
        servingUnit: 'clove',
      );
      expect(blank.packageNutritionError, contains('pieces'));
    });

    test('it states no density either — no volume is involved', () {
      expect(bulb.packageGramsPerMillilitre, isNull);
      expect(
        bulb.confirmPackageNutrition().toFood().packageGramsPerMillilitre,
        isNull,
      );
    });
  });

  group('a multipack: counted items in one outer pack', () {
    final FoodDraft box = draftFor(
      PackageEquivalence.multipack,
      packSize: '6 bars',
      count: '6',
      servingAmount: '45',
      servingUnit: 'g',
    );

    test('a counted package with a measured item validates', () {
      expect(box.packageNutritionError, isNull);
      final PackageNutrition? saved = box
          .confirmPackageNutrition()
          .originalPackageNutrition;
      expect(saved?.relation, PackageEquivalence.multipack);
      expect(saved?.isValid, isTrue);
    });

    test('a weighed outer pack is refused: this shape counts items', () {
      final FoodDraft wrong = draftFor(
        PackageEquivalence.multipack,
        packSize: '270 g',
        count: '6',
        servingAmount: '45',
        servingUnit: 'g',
      );
      expect(wrong.packageNutritionError, contains('a count'));
    });

    test('one pack is six items, and never one ordinary portion', () {
      final Food food = box.confirmPackageNutrition().toFood();
      expect(food.servingsPerActivePackage, 6);
      // The item's own row is untouched: a bar is still a bar.
      expect(food.defaultServing?.amount.canonicalAmount, 45);
    });

    test('the preview counts items, and claims no equivalent amount', () {
      expect(box.packageNutritionPreview, contains('6 items'));
      expect(box.packageNutritionPreview, contains('1 pack'));
      // "1 bar = 1 bar" is not a fact worth printing.
      expect(box.packageNutritionUnitPreview, isNull);
    });
  });

  group('the state the amounts were measured in', () {
    final FoodDraft drained = draftFor(
      PackageEquivalence.packageToServing,
      packSize: '14.5 oz',
      count: '3.5',
      servingAmount: '0.5',
      servingUnit: 'cup',
      basis: PackageNutritionBasis.drained,
    );

    test('a drained measurement is recordable, which R9 never denied', () {
      expect(drained.packageNutritionError, isNull);
      final PackageNutrition? saved = drained
          .confirmPackageNutrition()
          .originalPackageNutrition;
      expect(saved?.isValid, isTrue);
      expect(saved?.basis, PackageNutritionBasis.drained);
      expect(saved?.version, 2, reason: 'version 1 allows only as_packaged');
    });

    test('and converts nothing on its own, which is what R9 did deny', () {
      final Food food = drained.confirmPackageNutrition().toFood();
      expect(food.packageNutrition?.isValid, isTrue);
      expect(food.packageGramsPerMillilitre, isNull);
      expect(food.activePackageServing, isNull);
      expect(drained.packageGramsPerMillilitre, isNull);
    });

    test('saying which state was measured answers the basis warning', () {
      const FoodDraft scanned = FoodDraft(
        name: 'Beans',
        packSize: '14.5 oz',
        servingsPerPackage: '3.5',
        packageServingId: 'cup',
        packageBasis: PackageNutritionBasis.drained,
        packageReviewNotes: <String>[
          'The label describes a "drained" amount, which needs manual '
              'confirmation.',
        ],
        servings: <ServingDraft>[
          ServingDraft(id: 'cup', amount: '0.5', unitId: 'cup', kcal: '110'),
        ],
      );
      expect(scanned.packageBasisAcknowledged, isFalse);
      expect(scanned.packageNutritionError, isNull);
    });

    test('an as-packaged reading still has to be acknowledged', () {
      const FoodDraft scanned = FoodDraft(
        name: 'Beans',
        packSize: '14.5 oz',
        servingsPerPackage: '3.5',
        packageServingId: 'cup',
        packageReviewNotes: <String>[
          'The label describes a "drained" amount, which needs manual '
              'confirmation.',
        ],
        servings: <ServingDraft>[
          ServingDraft(id: 'cup', amount: '0.5', unitId: 'cup', kcal: '110'),
        ],
      );
      expect(scanned.packageNutritionError, contains('same preparation'));
    });
  });

  group('what the editor is allowed to offer', () {
    const FoodDraft mixed = FoodDraft(
      name: 'Mixed',
      servings: <ServingDraft>[
        ServingDraft(id: 'cup', amount: '1', unitId: 'cup', kcal: '100'),
        ServingDraft(id: 'gram', amount: '28', unitId: 'g', kcal: '100'),
        ServingDraft(id: 'bar', amount: '1', unitId: 'bar', kcal: '100'),
      ],
    );

    test('each shape offers only the rows it can anchor to', () {
      expect(
        mixed.eligiblePackageServings.map((ServingDraft s) => s.id),
        <String>['cup'],
      );
      expect(
        mixed
            .copyWith(packageEquivalence: PackageEquivalence.packageToMass)
            .eligiblePackageServings
            .map((ServingDraft s) => s.id),
        <String>['gram'],
      );
      expect(
        mixed
            .copyWith(packageEquivalence: PackageEquivalence.namedCount)
            .eligiblePackageServings
            .map((ServingDraft s) => s.id),
        <String>['bar'],
      );
      // A box can hold six of anything that can be measured.
      expect(
        mixed
            .copyWith(packageEquivalence: PackageEquivalence.multipack)
            .eligiblePackageServings
            .map((ServingDraft s) => s.id),
        <String>['cup', 'gram', 'bar'],
      );
    });

    test('what the draft will accept is what the record will accept', () {
      // The two kind tables agreeing is the thing that keeps the confirm
      // button from silently doing nothing: a draft that validated a pairing
      // `PackageNutrition.isValid` then refused would leave somebody
      // pressing a button that changed nothing and said nothing.
      const Map<PackageEquivalence, (String, String, String)> cases =
          <PackageEquivalence, (String, String, String)>{
            PackageEquivalence.packageToServing: ('10 oz', '1', 'cup'),
            PackageEquivalence.packageToMass: ('16 oz', '28', 'g'),
            PackageEquivalence.volumeToVolume: ('2 l', '250', 'ml'),
            PackageEquivalence.namedCount: ('60 g', '1', 'clove'),
            PackageEquivalence.multipack: ('6 bars', '45', 'g'),
          };
      for (final PackageEquivalence relation in PackageEquivalence.values) {
        final (String pack, String amount, String unit) = cases[relation]!;
        final FoodDraft draft = draftFor(
          relation,
          packSize: pack,
          count: '2',
          servingAmount: amount,
          servingUnit: unit,
        );
        expect(
          draft.packageNutritionError,
          isNull,
          reason: 'the draft should accept ${relation.name}',
        );
        expect(
          draft.confirmPackageNutrition().originalPackageNutrition?.isValid,
          isTrue,
          reason: 'and the record should too, for ${relation.name}',
        );
      }
    });
  });

  group('what the new shapes actually buy', () {
    test('a recipe line in whole packs reads a multipack correctly', () {
      // The point of the whole contract. A box of six 45 g bars, confirmed
      // through the editor, answers "2 packages" as twelve bars — through
      // `activePackageCount`, which never cared which version wrote the
      // record, only that somebody confirmed it.
      final Food box = const FoodDraft(
        name: 'Oat bars',
        packSize: '6 packages',
        servingsPerPackage: '6',
        packageServingId: 'bar',
        packageEquivalence: PackageEquivalence.multipack,
        servings: <ServingDraft>[
          ServingDraft(id: 'bar', amount: '45', unitId: 'g', kcal: '180'),
        ],
      ).confirmPackageNutrition().toFood();

      final IngredientMacros result = MacroCalculator.forIngredient(
        anIngredient(
          'oat bars',
          amount: 2,
          unit: Units.package,
          foodId: box.id,
        ),
        food: box,
      );
      expect(result.status, IngredientMacroStatus.resolved);
      expect(result.servingCount, closeTo(12, 1e-9));
      expect(result.macros.kcal, closeTo(2160, 1e-9));
    });

    test('a 16 oz bag of 28 g servings answers a whole-package line', () {
      final Food bag = const FoodDraft(
        name: 'Tortilla chips',
        packSize: '16 oz',
        servingsPerPackage: '16',
        packageServingId: 'serving',
        packageEquivalence: PackageEquivalence.packageToMass,
        servings: <ServingDraft>[
          ServingDraft(id: 'serving', amount: '28', unitId: 'g', kcal: '140'),
        ],
      ).confirmPackageNutrition().toFood();

      final IngredientMacros result = MacroCalculator.forIngredient(
        anIngredient(
          'tortilla chips',
          amount: 1,
          unit: Units.package,
          foodId: bag.id,
        ),
        food: bag,
      );
      expect(result.status, IngredientMacroStatus.resolved);
      expect(result.macros.kcal, closeTo(2240, 1e-9));
      // And still invents no density: a bag of chips has a mass on both
      // sides and says nothing about millilitres.
      expect(bag.effectiveGramsPerMillilitre, isNull);
    });
  });

  group('round-tripping the shape', () {
    test('the relation and basis survive draft JSON', () {
      final FoodDraft box = draftFor(
        PackageEquivalence.multipack,
        packSize: '6 bars',
        count: '6',
        servingAmount: '45',
        servingUnit: 'g',
        basis: PackageNutritionBasis.cooked,
      );
      final FoodDraft back = FoodDraft.fromJson(box.toJson());
      expect(back.packageEquivalence, PackageEquivalence.multipack);
      expect(back.packageBasis, PackageNutritionBasis.cooked);
      expect(back, box);
    });

    test('a draft written before these fields existed reads as version 1', () {
      final Map<String, dynamic> old = draftFor(
        PackageEquivalence.packageToServing,
        packSize: '10 oz',
        count: '2',
        servingAmount: '1',
        servingUnit: 'cup',
      ).toJson()..remove('package_equivalence');
      old.remove('package_basis');
      final FoodDraft back = FoodDraft.fromJson(old);
      expect(back.packageEquivalence, PackageEquivalence.packageToServing);
      expect(back.packageBasis, PackageNutritionBasis.asPackaged);
    });

    test('reopening a saved multipack reopens it as a multipack', () {
      final Food food = draftFor(
        PackageEquivalence.multipack,
        packSize: '6 bars',
        count: '6',
        servingAmount: '45',
        servingUnit: 'g',
      ).confirmPackageNutrition().toFood();
      final FoodDraft reopened = FoodDraft.fromFood(food);
      expect(reopened.packageEquivalence, PackageEquivalence.multipack);
      expect(reopened.packageNutritionError, isNull);
      // Reopened, not re-armed: nothing on screen has changed, so there is
      // nothing to confirm again.
      expect(reopened.packageNutritionNeedsConfirmation, isFalse);
      expect(reopened.hasStalePackageNutrition, isFalse);
    });

    test('an ordinary weighed packet is still written as version 1', () {
      final PackageNutrition? saved = draftFor(
        PackageEquivalence.packageToServing,
        packSize: '10 oz',
        count: '2',
        servingAmount: '1',
        servingUnit: 'cup',
      ).confirmPackageNutrition().originalPackageNutrition;
      expect(saved?.version, 1);
      expect(saved?.relation, isNull);
      expect(saved?.status, isNull);
      expect(saved?.gramsPerMillilitre, isNotNull);
    });

    test('changing the shape re-arms the confirm', () {
      final FoodDraft confirmed = draftFor(
        PackageEquivalence.packageToServing,
        packSize: '10 oz',
        count: '2',
        servingAmount: '1',
        servingUnit: 'cup',
      ).confirmPackageNutrition();
      expect(confirmed.packageNutritionNeedsConfirmation, isFalse);
      final FoodDraft moved = confirmed.withPackageField(
        packageBasis: PackageNutritionBasis.drained,
      );
      expect(moved.packageNutritionPendingChange, isTrue);
      expect(moved.packageNutritionNeedsConfirmation, isTrue);
    });
  });
}
