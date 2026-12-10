import 'package:hearth/domain/models/package_nutrition.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:test/test.dart';

/// Version 2 of the package relationship (spec §4, Phase 2a contract 2).
///
/// Version 1 answered exactly one question — how many volume servings are in
/// a mass package — and refused everything else on purpose. These are the
/// four shapes a real label prints that it could not state.
void main() {
  PackageNutrition v1() => PackageNutrition.manual(
    servingsPerPackage: 2,
    servingOptionId: 'serving-cup',
    servingAmount: Quantity.of(1, Units.cup),
    packageAmount: Quantity.of(10, Units.ounce),
  );

  PackageNutrition v2({
    required PackageEquivalence relation,
    required Quantity package,
    required Quantity serving,
    PackageEquivalenceStatus status = PackageEquivalenceStatus.confirmed,
    PackageNutritionBasis basis = PackageNutritionBasis.asPackaged,
    double perPackage = 6,
  }) => PackageNutrition.equivalence(
    relation: relation,
    status: status,
    basis: basis,
    servingsPerPackage: perPackage,
    servingOptionId: 'serving-1',
    servingAmount: serving,
    packageAmount: package,
  );

  group('version 1 is untouched by version 2 existing', () {
    test('it still validates, and still states a density', () {
      expect(v1().isValid, isTrue);
      expect(v1().version, 1);
      expect(v1().gramsPerMillilitre, isNotNull);
      expect(v1().convertsOnItsOwn, isTrue);
    });

    test('and it still round-trips to the same bytes', () {
      // The whole of the skew safety. `manual` writes version 1, so an
      // ordinary package link made on the new build is read, applied and
      // re-sent unchanged by a phone that has not updated.
      final Map<String, dynamic> json = v1().toJson();
      expect(json['version'], 1);
      expect(json.containsKey('relation'), isFalse);
      expect(json.containsKey('status'), isFalse);
      expect(PackageNutrition.fromJson(json).isValid, isTrue);
    });

    test('a version-1 record carrying version-2 keys is refused', () {
      // A newer build's payload with the wrong number on it, which is the
      // one shape that would be read under the wrong rules.
      final PackageNutrition mislabelled = PackageNutrition.fromJson(
        <String, dynamic>{
          ...v1().toJson(),
          'relation': 'multipack',
          'status': 'confirmed',
        },
      );
      expect(mislabelled.isValid, isFalse);
    });
  });

  group('the four new equivalences', () {
    test('a mass package against a mass serving', () {
      expect(
        v2(
          relation: PackageEquivalence.packageToMass,
          package: Quantity.of(500, Units.gram),
          serving: Quantity.of(50, Units.gram),
          perPackage: 10,
        ).isValid,
        isTrue,
      );
    });

    test('a volume package against a volume serving', () {
      expect(
        v2(
          relation: PackageEquivalence.volumeToVolume,
          package: Quantity.of(2, Units.litre),
          serving: Quantity.of(250, Units.millilitre),
          perPackage: 8,
        ).isValid,
        isTrue,
      );
    });

    test('a counted serving out of a measured package', () {
      // "About 12 cloves in this bulb" — the question version 1 refused,
      // answerable now because somebody reviewed it rather than it being
      // derived from a density.
      expect(
        v2(
          relation: PackageEquivalence.namedCount,
          package: Quantity.of(60, Units.gram),
          serving: Quantity.of(1, Units.item),
          perPackage: 12,
        ).isValid,
        isTrue,
      );
    });

    test('a measured serving out of a counted package', () {
      expect(
        v2(
          relation: PackageEquivalence.multipack,
          package: Quantity.of(6, Units.item),
          serving: Quantity.of(45, Units.gram),
        ).isValid,
        isTrue,
      );
    });

    test('and each refuses the dimensions it does not relate', () {
      expect(
        v2(
          relation: PackageEquivalence.volumeToVolume,
          package: Quantity.of(500, Units.gram),
          serving: Quantity.of(250, Units.millilitre),
        ).isValid,
        isFalse,
      );
      expect(
        v2(
          relation: PackageEquivalence.multipack,
          package: Quantity.of(500, Units.gram),
          serving: Quantity.of(45, Units.gram),
        ).isValid,
        isFalse,
      );
      expect(
        v2(
          relation: PackageEquivalence.namedCount,
          package: Quantity.of(60, Units.gram),
          serving: Quantity.of(10, Units.gram),
        ).isValid,
        isFalse,
      );
    });
  });

  group('only a density relation states a density', () {
    test('a multipack of bars states none', () {
      // Real and useful, and says nothing about grams per millilitre.
      // Returning a number here would put a wrong density on the food.
      final PackageNutrition multipack = v2(
        relation: PackageEquivalence.multipack,
        package: Quantity.of(6, Units.item),
        serving: Quantity.of(45, Units.gram),
      );
      expect(multipack.isValid, isTrue);
      expect(multipack.gramsPerMillilitre, isNull);
    });

    test('a mass package against a volume serving still does', () {
      expect(
        v2(
          relation: PackageEquivalence.packageToServing,
          package: Quantity.of(10, Units.ounce),
          serving: Quantity.of(1, Units.cup),
          perPackage: 2,
        ).gramsPerMillilitre,
        isNotNull,
      );
    });
  });

  group('nothing converts before somebody has looked at it', () {
    test('an unconfirmed record is valid evidence and converts nothing', () {
      final PackageNutrition read = v2(
        relation: PackageEquivalence.packageToServing,
        package: Quantity.of(10, Units.ounce),
        serving: Quantity.of(1, Units.cup),
        status: PackageEquivalenceStatus.needsReview,
        perPackage: 2,
      );

      expect(read.isValid, isTrue, reason: 'worth storing and showing');
      expect(read.appliesAutomatically, isFalse);
      expect(read.convertsOnItsOwn, isFalse);
      expect(read.gramsPerMillilitre, isNull);
    });

    test('a version-2 record silent about its status is refused', () {
      // No safe default for "did a human look at this" (non-negotiable 4).
      final PackageNutrition noStatus = PackageNutrition.fromJson(
        <String, dynamic>{
          ...v2(
            relation: PackageEquivalence.packageToServing,
            package: Quantity.of(10, Units.ounce),
            serving: Quantity.of(1, Units.cup),
            perPackage: 2,
          ).toJson(),
        }..remove('status'),
      );
      expect(noStatus.isValid, isFalse);
    });

    test('and one silent about its relation, likewise', () {
      final PackageNutrition noRelation = PackageNutrition.fromJson(
        <String, dynamic>{
          ...v2(
            relation: PackageEquivalence.multipack,
            package: Quantity.of(6, Units.item),
            serving: Quantity.of(45, Units.gram),
          ).toJson(),
        }..remove('relation'),
      );
      expect(noRelation.isValid, isFalse);
    });
  });

  group('a measured state is recorded without activating', () {
    test('a drained record is valid and drives nothing', () {
      final PackageNutrition drained = v2(
        relation: PackageEquivalence.packageToServing,
        package: Quantity.of(10, Units.ounce),
        serving: Quantity.of(1, Units.cup),
        basis: PackageNutritionBasis.drained,
        perPackage: 2,
      );

      expect(drained.isValid, isTrue);
      expect(drained.appliesAutomatically, isTrue);
      // R9 stands: a net weight including packing liquid cannot state a
      // drained serving's weight, and recording which state was measured
      // does not change that.
      expect(drained.convertsOnItsOwn, isFalse);
      expect(drained.gramsPerMillilitre, isNull);
    });

    test('version 1 still refuses any basis but as-packaged', () {
      final PackageNutrition v1Drained = PackageNutrition.fromJson(
        <String, dynamic>{...v1().toJson(), 'basis': 'drained'},
      );
      expect(v1Drained.isValid, isFalse);
    });
  });

  group('a version this build does not know', () {
    test('is held whole and inert, as it always was', () {
      final PackageNutrition future = PackageNutrition.fromJson(
        <String, dynamic>{'version': 99, 'something_new': true},
      );

      expect(future.isValid, isFalse);
      expect(future.appliesAutomatically, isFalse);
      // Kept, not discarded: an unrelated edit on this build round-trips it
      // untouched rather than deleting a newer build's work.
      expect(future.toJson()['something_new'], isTrue);
    });
  });
}
