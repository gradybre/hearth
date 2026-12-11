import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/format/nutrition_qualification.dart';

/// One place decides what a qualified figure says (review N03).
///
/// It was ten `≈` and `'about '` literals across six files, and the visible
/// and spoken forms were set independently — so the package review screen
/// could show `≈385` to one reader and "385" to another, from one widget.
void main() {
  group('missing is not zero', () {
    test('a dash, never a zero', () {
      // The specific dishonesty this type exists to prevent: a nutrient
      // nobody measured printed as though it had been measured as none.
      const QualifiedFigure missing = QualifiedFigure.missing();

      expect(missing.isMissing, isTrue);
      expect(missing.isKnownZero, isFalse);
      expect(Qualify.visible(missing, digits: '0'), '—');
    });

    test('and aloud it says it is not known', () {
      expect(
        Qualify.spoken(
          const QualifiedFigure.missing(),
          digits: '0',
          unit: 'fiber',
        ),
        'fiber not known',
      );
    });

    test('a measured zero is a zero', () {
      const QualifiedFigure none = QualifiedFigure.zero();

      expect(none.isKnownZero, isTrue);
      expect(none.isMissing, isFalse);
      expect(Qualify.visible(none, digits: '0'), '0');
    });

    test('and a zero with a caveat is not a known zero', () {
      // "Zero, as far as we counted" is a different claim.
      const QualifiedFigure counted = QualifiedFigure(
        0,
        caveats: <NutritionCaveat>{NutritionCaveat.partial},
      );

      expect(counted.isKnownZero, isFalse);
    });
  });

  group('inexact and incomplete are different', () {
    test('approximate blurs the number', () {
      const QualifiedFigure f = QualifiedFigure(
        385,
        caveats: <NutritionCaveat>{NutritionCaveat.approximatePackage},
      );

      expect(f.isApproximate, isTrue);
      expect(f.isPartial, isFalse);
      expect(Qualify.visible(f, digits: '385'), '≈385');
      expect(
        Qualify.spoken(f, digits: '385', unit: 'calories'),
        'about 385 calories',
      );
    });

    test('partial makes it a floor, and must not say "about"', () {
      // The number is exact as far as it goes. Calling it approximate
      // would be wrong in the other direction: it is not fuzzy, it is
      // short.
      const QualifiedFigure f = QualifiedFigure(
        420,
        caveats: <NutritionCaveat>{NutritionCaveat.partial},
      );

      expect(f.isApproximate, isFalse);
      expect(Qualify.visible(f, digits: '420'), '420+');
      expect(
        Qualify.spoken(f, digits: '420', unit: 'calories'),
        '420 calories or more',
      );
    });

    test('and both at once say both', () {
      const QualifiedFigure f = QualifiedFigure(
        420,
        caveats: <NutritionCaveat>{
          NutritionCaveat.approximateConversion,
          NutritionCaveat.partial,
        },
      );

      expect(Qualify.visible(f, digits: '420'), '≈420+');
      expect(
        Qualify.spoken(f, digits: '420', unit: 'calories'),
        'about 420 calories or more',
      );
    });
  });

  group('the two forms cannot drift apart', () {
    test('every caveat that marks the figure also speaks', () {
      for (final NutritionCaveat caveat in NutritionCaveat.values) {
        final QualifiedFigure f = QualifiedFigure(
          100,
          caveats: <NutritionCaveat>{caveat},
        );
        final String seen = Qualify.visible(f, digits: '100');
        final String heard = Qualify.spoken(f, digits: '100', unit: 'calories');

        expect(
          seen == '100',
          heard == '100 calories',
          reason:
              'a reader and a screen reader must be told the same thing '
              'about $caveat: saw "$seen", heard "$heard"',
        );
      }
    });

    test('an exact figure is unmarked in both', () {
      const QualifiedFigure f = QualifiedFigure.exact(110);

      expect(Qualify.visible(f, digits: '110'), '110');
      expect(
        Qualify.spoken(f, digits: '110', unit: 'calories'),
        '110 calories',
      );
    });
  });

  group('caveats accumulate through a total', () {
    test('a sum of an approximate part and an exact one is approximate', () {
      final Set<NutritionCaveat> caveats = QualifiedFigure.combined(
        <QualifiedFigure>[
          const QualifiedFigure.exact(200),
          const QualifiedFigure(
            185,
            caveats: <NutritionCaveat>{NutritionCaveat.approximatePackage},
          ),
        ],
      );

      expect(caveats, contains(NutritionCaveat.approximatePackage));
    });

    test('and a total never loses a caveat on the way up', () {
      // The arithmetic that keeps a total honest: caveats only ever
      // accumulate. A recipe scaled, portioned and summed must still say
      // that one of its ingredients was an AI estimate.
      final Set<NutritionCaveat> caveats = QualifiedFigure.combined(
        <QualifiedFigure>[
          const QualifiedFigure(
            50,
            caveats: <NutritionCaveat>{NutritionCaveat.aiEstimate},
          ),
          const QualifiedFigure(
            50,
            caveats: <NutritionCaveat>{NutritionCaveat.approximateConversion},
          ),
          const QualifiedFigure.exact(50),
        ],
      );

      expect(caveats, hasLength(2));
      expect(
        caveats,
        containsAll(<NutritionCaveat>[
          NutritionCaveat.aiEstimate,
          NutritionCaveat.approximateConversion,
        ]),
      );
    });

    test('notes come out in one fixed order whatever order they went in', () {
      // Two screens listing the same caveats must list them the same way.
      const QualifiedFigure a = QualifiedFigure(
        1,
        caveats: <NutritionCaveat>{
          NutritionCaveat.partial,
          NutritionCaveat.approximatePackage,
        },
      );
      const QualifiedFigure b = QualifiedFigure(
        1,
        caveats: <NutritionCaveat>{
          NutritionCaveat.approximatePackage,
          NutritionCaveat.partial,
        },
      );

      expect(a.notes, b.notes);
      expect(a.notes.first, NutritionCaveat.approximatePackage);
    });

    test('every caveat has a sentence of its own', () {
      for (final NutritionCaveat caveat in NutritionCaveat.values) {
        expect(caveat.note, isNotEmpty);
        expect(caveat.note, endsWith('.'));
      }
    });
  });

  test('withCaveat adds rather than replaces', () {
    const QualifiedFigure f = QualifiedFigure(
      100,
      caveats: <NutritionCaveat>{NutritionCaveat.aiEstimate},
    );

    final QualifiedFigure more = f.withCaveat(NutritionCaveat.partial);

    expect(more.caveats, hasLength(2));
    expect(f.caveats, hasLength(1), reason: 'the original is untouched');
  });
}
