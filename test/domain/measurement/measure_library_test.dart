/// The curated table, held to its own rules (packet §3).
///
/// A reference table is only worth having if every row can be rechecked and
/// no two rows disagree about the same thing. These are the checks that make
/// adding a row safe for somebody who has not read the file.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/measurement/measure_library.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/recipes/macro_calculator.dart';
import 'package:hearth/domain/text/text_normaliser.dart';
import 'package:hearth/domain/units/portion_measure.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/fixtures.dart';

String? _fold(String? s) {
  if (s == null) return null;
  final String folded = normaliseKey(s);
  return folded.isEmpty ? null : folded;
}

void main() {
  group('every row can be rechecked', () {
    test('names a source locator and the version of it', () {
      for (final LibraryMeasure entry in MeasureLibrary.entries) {
        final MeasureSource source = entry.measure.source;
        expect(
          source.locator,
          isNotNull,
          reason: '${entry.ingredient}: no locator, no row',
        );
        expect(source.locator, isNotEmpty, reason: entry.ingredient);
        expect(
          source.version,
          isNotNull,
          reason:
              '${entry.ingredient}: a locator without an edition cannot '
              'tell a correction from a disagreement',
        );
        expect(source.version, isNotEmpty, reason: entry.ingredient);
        expect(source.displayName, isNotNull, reason: entry.ingredient);
      }
    });

    test('states a usable weight for a usable portion', () {
      for (final LibraryMeasure entry in MeasureLibrary.entries) {
        expect(
          entry.measure.isUsable,
          isTrue,
          reason:
              '${entry.ingredient}: ${entry.measure.grams} g per '
              '${entry.measure.portion.canonicalAmount}',
        );
      }
    });

    test('is marked approximate while identity is unverifiable', () {
      // Policy, asserted so that unflagging a row is a decision somebody
      // makes on purpose rather than a default nobody noticed. The table is
      // keyed by recipe wording and applied to whatever food was matched, so
      // a figure here may be a generic reference borrowed for a brand.
      for (final LibraryMeasure entry in MeasureLibrary.entries) {
        expect(
          entry.measure.isApproximate,
          isTrue,
          reason: '${entry.ingredient}: see MeasureLibrary.version\'s note',
        );
      }
    });
  });

  group('no two rows disagree about the same thing', () {
    test('no duplicate form for one ingredient in one unit', () {
      final Set<String> seen = <String>{};
      for (final LibraryMeasure entry in MeasureLibrary.entries) {
        final PortionMeasure m = entry.measure;
        final String key = <String?>[
          normaliseKey(entry.ingredient),
          _fold(m.preparation) ?? '-',
          m.basis.name,
          m.portion.preferredUnit?.id ?? m.portion.kind.name,
        ].join('|');
        expect(
          seen.add(key),
          isTrue,
          reason:
              'two rows claim $key — one of them is wrong and nothing '
              'says which',
        );
      }
    });

    test('an alias never points at two different ingredients', () {
      final Map<String, String> owner = <String, String>{};
      for (final LibraryMeasure entry in MeasureLibrary.entries) {
        final String canonical = normaliseKey(entry.ingredient);
        for (final String name in <String>[
          entry.ingredient,
          ...entry.aliases,
        ]) {
          final String key = normaliseKey(name);
          final String? already = owner[key];
          expect(
            already == null || already == canonical,
            isTrue,
            reason:
                '"$name" answers to both $already and $canonical, so a '
                'lookup would quietly pick whichever came first',
          );
          owner[key] = canonical;
        }
      }
    });
  });

  group('qualifiers and basis agree', () {
    test('packing words match the recorded basis', () {
      for (final LibraryMeasure entry in MeasureLibrary.entries) {
        final String form = _fold(entry.measure.preparation) ?? '';
        final EdibleBasis basis = entry.measure.basis;
        // "not packed" and "loosely packed" both contain "packed", and mean
        // the opposite of it. Order matters here for the same reason it
        // matters in the USDA parser.
        if (form.contains('not packed') || form.contains('loosely')) {
          expect(basis, EdibleBasis.loose, reason: entry.ingredient);
        } else if (form.contains('packed')) {
          expect(basis, EdibleBasis.packed, reason: entry.ingredient);
        }
      }
    });

    test('hull and shell words match the recorded basis', () {
      for (final LibraryMeasure entry in MeasureLibrary.entries) {
        final String form = _fold(entry.measure.preparation) ?? '';
        final EdibleBasis basis = entry.measure.basis;
        if (form.contains('without hulls') || form.contains('shelled')) {
          expect(basis, EdibleBasis.shelled, reason: entry.ingredient);
        } else if (form.contains('with hulls') || form.contains('in shell')) {
          expect(basis, EdibleBasis.inShell, reason: entry.ingredient);
        }
      }
    });

    test('a richer caption still names the form it is matched by', () {
      // Display and matching are separate fields; this stops them drifting.
      // "chopped, ½-inch pieces, loosely packed" is shown, "chopped" is
      // matched, and the caption has to still contain the word or a cook
      // reads one thing while the resolver answers another.
      for (final LibraryMeasure entry in MeasureLibrary.entries) {
        final String? described = _fold(entry.measure.description);
        if (described == null) continue;
        final String? form = _fold(entry.measure.preparation);
        expect(
          form,
          isNotNull,
          reason: '${entry.ingredient}: a caption with no form to match',
        );
        expect(
          described.contains(form!),
          isTrue,
          reason: '${entry.ingredient}: shows "$described", matches "$form"',
        );
      }
    });
  });

  group('lookup', () {
    test('finds an ingredient by any of its aliases', () {
      expect(MeasureLibrary.lookup('iceberg lettuce'), hasLength(2));
      expect(MeasureLibrary.lookup('Lettuce'), hasLength(2));
      expect(MeasureLibrary.lookup('sultanas'), hasLength(2));
      expect(MeasureLibrary.lookup('balsamic'), hasLength(1));
    });

    test('keeps preparation words, which the density table strips', () {
      // The two tables fold names differently on purpose: one holds a number
      // per food, this one holds a number per form, and a fold that drops
      // "chopped" makes the second impossible.
      expect(MeasureLibrary.lookup('chopped lettuce'), isEmpty);
      expect(MeasureLibrary.knows('lettuce'), isTrue);
    });

    test('says nothing rather than guessing for an unknown name', () {
      expect(MeasureLibrary.lookup('quinoa'), isEmpty);
      expect(MeasureLibrary.lookup(''), isEmpty);
      expect(MeasureLibrary.knows('couscous'), isFalse);
    });
  });
  group('the unsourced table stays visibly unsourced', () {
    // `DensityTable` chose its numbers from "standard baking references"
    // with no locator on any row. The packet allows it as a last resort and
    // forbids presenting it as newly verified, so a weight borrowed from it
    // has to read as an estimate wherever nutrition is shown.
    test('a generic-density conversion is an estimate', () {
      final Food flour = aFood(
        'all-purpose flour',
        servingOptions: <ServingOption>[
          aServing(
            amount: 100,
            unit: Units.gram,
            macros: const Macros(kcal: 364, proteinG: 10, carbG: 76, fatG: 1),
          ),
        ],
      );

      final IngredientMacros result = MacroCalculator.forIngredient(
        anIngredient('all-purpose flour', amount: 1, unit: Units.cup),
        food: flour,
      );

      expect(result.status, IngredientMacroStatus.resolved);
      expect(result.usesGenericDensity, isTrue);
      expect(
        result.isEstimate,
        isTrue,
        reason:
            'a cup-to-gram figure nobody can recheck must not read as '
            'exact arithmetic',
      );
    });

    test('a weight the food itself states is not an estimate', () {
      final Food cheddar = aFood(
        'shredded cheddar',
        servingOptions: <ServingOption>[
          aServing(
            amount: 0.25,
            unit: Units.cup,
            macros: const Macros(kcal: 110, proteinG: 7, carbG: 1, fatG: 9),
          ),
        ],
      );

      final IngredientMacros result = MacroCalculator.forIngredient(
        anIngredient('shredded cheddar', amount: 0.25, unit: Units.cup),
        food: cheddar,
      );

      expect(result.status, IngredientMacroStatus.resolved);
      expect(result.usesGenericDensity, isFalse);
      expect(result.isEstimate, isFalse);
    });
  });
}
