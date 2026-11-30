import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/foods/us_pack_conventions.dart';
import 'package:hearth/domain/units/mass_display_mode.dart';
import 'package:hearth/domain/units/unit.dart';

/// How a kind of product is measured in the US, held as a table.
///
/// The reason this is a table with a test rather than a judgement per food:
/// a 15.25 oz can read as "0.95 lb" is wrong in a way nobody reports, because
/// it is not an error — it is the right number in a unit no shelf uses. The
/// rules below are what stop that, so they are asserted rather than trusted.
void main() {
  group('the table answers for every category', () {
    test('and never leaves one unmapped', () {
      for (final PackCategory category in PackCategory.values) {
        expect(
          () => UsPackConventions.of(category),
          returnsNormally,
          reason: '$category has no convention',
        );
      }
      expect(UsPackConventions.categories, PackCategory.values);
    });

    test('with a serving order that is real and not repeated', () {
      for (final PackCategory category in PackCategory.values) {
        final PackConvention c = UsPackConventions.of(category);
        expect(c.servingOrder, isNotEmpty, reason: '$category orders nothing');
        expect(
          c.servingOrder.toSet().length,
          c.servingOrder.length,
          reason: '$category lists a unit twice, so the order is ambiguous',
        );
        for (final Unit unit in c.servingOrder) {
          expect(Units.byId(unit.id), isNotNull, reason: '${unit.id} unknown');
        }
        expect(Units.byId(c.packUnit.id), isNotNull);
      }
    });
  });

  group('the rules the brief actually asks for', () {
    test('a can is read in ounces and never promoted to pounds', () {
      // The whole point of the category. `automatic` would run the ladder and
      // turn 15.25 oz into pounds the moment it crossed 16.
      final PackConvention canned = UsPackConventions.of(
        PackCategory.cannedOrJarred,
      );

      expect(canned.massDisplayMode, MassDisplayMode.ounces);
      expect(canned.packUnit, Units.ounce);
      expect(
        canned.servingOrder,
        isNot(contains(Units.pound)),
        reason: 'a pound serving on a can is a unit no label states',
      );
    });

    test('fresh meat runs the pound-and-ounce ladder and packs in pounds', () {
      final PackConvention meat = UsPackConventions.of(PackCategory.freshMeat);

      expect(meat.massDisplayMode, MassDisplayMode.weight);
      expect(meat.packUnit, Units.pound);
      expect(meat.servingOrder.first, Units.ounce);
    });

    test('a container serving is only ever a word that names a package', () {
      // This is the load-bearing one. `2 cans` resolves through the
      // package-count path, and that path fires only for a unit carrying
      // `namesAPackage`. A container serving written in, say, `bar` would
      // look right in the library and silently never resolve.
      for (final PackCategory category in PackCategory.values) {
        final Unit? container = UsPackConventions.of(category).containerUnit;
        if (container == null) continue;
        expect(
          container.namesAPackage,
          isTrue,
          reason:
              '$category offers "1 ${container.label}" as a whole-package '
              'serving, but ${container.id} does not name a package, so the '
              'count path will never read it',
        );
      }
    });

    test('a can offers the container serving that makes "2 cans" work', () {
      expect(
        UsPackConventions.of(PackCategory.cannedOrJarred).containerUnit,
        Units.can,
      );
    });

    test('fresh meat offers no container serving', () {
      // "2 packages of chicken breast" is not how anyone writes a recipe, and
      // a container serving that exists only to be unused is a wrong answer
      // waiting for a line that names it.
      expect(UsPackConventions.of(PackCategory.freshMeat).containerUnit, null);
    });
  });

  group('guessing a category', () {
    test('answers nothing when the wording is not plainly one thing', () {
      // Null is the useful answer: the seeder asks rather than guessing, and
      // a wrong category changes how every amount of that food reads.
      for (final String vague in <String>[
        'corn',
        'cheese',
        'granola bar',
        'seasoning blend',
        '',
      ]) {
        expect(
          UsPackConventions.categoryFor(vague),
          isNull,
          reason: '"$vague" is not unambiguous enough to answer',
        );
      }
    });

    test('a can beats the vegetable inside it', () {
      // "canned corn" is a can first. Read as produce it would pack in pounds
      // and lose the container serving.
      expect(
        UsPackConventions.categoryFor('Del Monte canned whole kernel corn'),
        PackCategory.cannedOrJarred,
      );
    });

    test('broth is a liquid, not the bird it came from', () {
      expect(
        UsPackConventions.categoryFor('chicken broth'),
        PackCategory.bottledLiquid,
      );
    });

    test('and the plain meat cases land where they should', () {
      expect(
        UsPackConventions.categoryFor('boneless skinless chicken breast'),
        PackCategory.freshMeat,
      );
      expect(
        UsPackConventions.categoryFor('80/20 ground beef'),
        PackCategory.freshMeat,
      );
    });
  });
}
