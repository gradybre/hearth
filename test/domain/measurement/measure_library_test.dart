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
      // Molasses, not flour. Flour was the example here until the library
      // gained a sourced cup row for it on 2026-12-15 — at which point it
      // stopped going through the generic table at all, which is the whole
      // point of adding the row. This test needs an ingredient the table is
      // still the only answer for, and molasses is one: `density.dart` has
      // it at 1.4 g/ml with no locator, and nothing in the library does.
      //
      // When molasses eventually gets a sourced row too, move this again
      // rather than weakening it. The day nothing is left to move it to is
      // the day the generic table can go.
      final Food molasses = aFood(
        'molasses',
        servingOptions: <ServingOption>[
          aServing(
            amount: 100,
            unit: Units.gram,
            macros: const Macros(kcal: 290, proteinG: 0, carbG: 75, fatG: 0),
          ),
        ],
      );

      final IngredientMacros result = MacroCalculator.forIngredient(
        anIngredient('molasses', amount: 1, unit: Units.cup),
        food: molasses,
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

  group('the four categories that used to be empty', () {
    test('one nut, four cup weights, a third apart end to end', () {
      final List<PortionMeasure> almonds = MeasureLibrary.lookup('almonds');

      final Map<String?, double> byForm = <String?, double>{
        for (final PortionMeasure m in almonds) m.preparation: m.grams,
      };
      // 143 g whole against 92 g sliced, from the same nut. This is the
      // argument for the whole table in one row set: a single density per
      // food cannot hold a third of the weight.
      expect(byForm['whole'], 143);
      expect(byForm['slivered'], 108);
      expect(byForm['ground'], 95);
      expect(byForm['sliced'], 92);
    });

    test('every new row says which record it came from', () {
      for (final String ingredient in <String>[
        'milk, whole',
        'olive oil',
        'honey',
        'flour, all-purpose',
        'rice, white, long-grain',
        'oats, rolled',
        'almonds',
        'walnuts',
        'cheese, parmesan, grated',
        'cheese, cheddar',
      ]) {
        final List<PortionMeasure> rows = MeasureLibrary.lookup(ingredient);
        expect(rows, isNotEmpty, reason: '$ingredient has no row');
        for (final PortionMeasure m in rows) {
          expect(
            m.source.locator,
            isNotNull,
            reason: '$ingredient has a row nobody can recheck',
          );
          expect(m.source.version, isNotNull, reason: ingredient);
        }
      }
    });

    test('a sourced row answers where the unsourced table used to', () {
      // Flour, milk, olive oil and honey are all in `density.dart` as bare
      // constants with no locator. They now have rows with an FDC id behind
      // them, and the library is consulted first — so the figure a cook sees
      // is one that can be checked, rather than one that cannot.
      for (final String ingredient in <String>[
        'flour, all-purpose',
        'milk, whole',
        'olive oil',
        'honey',
      ]) {
        final List<PortionMeasure> rows = MeasureLibrary.lookup(ingredient);
        expect(
          rows.any((PortionMeasure m) => m.statesUnit(Units.cup)),
          isTrue,
          reason: '$ingredient still has no cup row of its own',
        );
      }
    });

    test('a recipe word reaches the row, not just the catalogue name', () {
      // The table is keyed by what a recipe calls something. "2 cups
      // all-purpose flour" has to find a row filed as `flour, all-purpose`.
      expect(MeasureLibrary.lookup('all-purpose flour'), isNotEmpty);
      expect(MeasureLibrary.lookup('rolled oats'), isNotEmpty);
      expect(MeasureLibrary.lookup('grated parmesan'), isNotEmpty);
      expect(MeasureLibrary.lookup('shredded cheddar'), isNotEmpty);
      expect(MeasureLibrary.lookup('white rice'), isNotEmpty);
    });

    test('and the shelled nuts say they are shelled', () {
      final List<PortionMeasure> walnuts = MeasureLibrary.lookup('walnuts');

      expect(walnuts, isNotEmpty);
      for (final PortionMeasure m in walnuts) {
        // USDA states these off the shelled record, and the in-shell row of
        // the same food weighs a quarter of the shelled one. Recording the
        // basis is what keeps the two from answering for each other.
        expect(m.basis, EdibleBasis.shelled);
      }
    });
  });
}
