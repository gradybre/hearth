import 'package:hearth/domain/foods/us_pack_conventions.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/models/package_nutrition.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

import 'batch.dart';
import 'ids.dart';

/// Turns a reviewed row into the `Food` the app would have made.
///
/// Everything here is the app's own domain types, so a seeded food is not a
/// special kind of food — it is the same object the editor produces, with
/// its serving order and display mode chosen by [UsPackConventions] instead
/// of by hand.
abstract final class SeedFoodBuilder {
  /// The food, or an explanation of why the row cannot become one.
  ///
  /// Never throws on bad data: a batch row is human-edited, and a stack
  /// trace is a worse answer than a sentence in the review file.
  static ({Food? food, List<String> problems}) build(
    SeedFood row, {
    required String householdId,

    /// Build under this id instead of the derived one.
    ///
    /// Used only for an approved one-for-one replacement, where the row has
    /// to land on the existing food's id. Passing it here rather than
    /// rewriting ids afterwards keeps the serving ids and the package
    /// relationship consistent — a relationship naming a serving id that
    /// moved stops answering "2 cans" and says nothing about why.
    String? overrideId,
  }) {
    final List<String> problems = <String>[];

    final PackCategory? category = row.category;
    if (category == null) {
      return (food: null, problems: <String>['no pack category']);
    }
    final PackConvention convention = UsPackConventions.of(category);

    final String id =
        overrideId ??
        SeedIds.food(
          barcode: row.barcode,
          brand: row.brand,
          name: row.name,
          pack: row.packAmount == null
              ? null
              : '${row.packAmount} ${row.packUnitId ?? ''}',
        );

    // Serving rows, ordered by the convention. Units the label did not state
    // are simply absent — the order is a preference, not a demand.
    final List<ServingOption> servings = <ServingOption>[];
    for (final SeedServing s in _ordered(row.servings, convention)) {
      final Unit? unit = Units.byId(s.unitId) ?? Units.parse(s.unitId);
      if (unit == null) {
        problems.add('serving "${s.label}" uses unknown unit "${s.unitId}"');
        continue;
      }
      if (s.amount <= 0) {
        problems.add('serving "${s.label}" has a non-positive amount');
        continue;
      }
      servings.add(
        ServingOption(
          id: SeedIds.serving(foodId: id, label: s.label),
          label: s.label,
          amount: Quantity.of(s.amount, unit),
          macros: Macros(
            kcal: s.kcal,
            proteinG: s.proteinG,
            carbG: s.carbG,
            fatG: s.fatG,
            fiberG: s.fiberG,
            sodiumMg: s.sodiumMg,
            cholesterolMg: s.cholesterolMg,
          ),
        ),
      );
    }
    if (servings.isEmpty) {
      problems.add('no usable serving rows');
      return (food: null, problems: problems);
    }

    final Quantity? pack = _pack(row, convention, problems);
    final PackageNutrition? relation = _relation(
      row: row,
      convention: convention,
      servings: servings,
      pack: pack,
      problems: problems,
    );

    return (
      food: Food(
        id: id,
        householdId: householdId,
        name: row.name.trim(),
        brand: row.brand?.trim(),
        barcode: row.barcode?.trim(),
        packSize: pack,
        servingOptions: servings,
        source: FoodSource.manual,
        isDefault: row.isDefault,
        massDisplayMode: convention.massDisplayMode,
        packageNutrition: relation,
      ),
      problems: problems,
    );
  }

  /// Serving rows in the convention's order, with anything unlisted after.
  static List<SeedServing> _ordered(
    List<SeedServing> rows,
    PackConvention convention,
  ) {
    int rank(SeedServing s) {
      final int at = convention.servingOrder.indexWhere(
        (Unit u) => u.id == s.unitId,
      );
      return at < 0 ? convention.servingOrder.length : at;
    }

    final List<SeedServing> sorted = <SeedServing>[...rows];
    // Stable: equal ranks keep the order the label was read in.
    sorted.sort((SeedServing a, SeedServing b) => rank(a).compareTo(rank(b)));
    return sorted;
  }

  static Quantity? _pack(
    SeedFood row,
    PackConvention convention,
    List<String> problems,
  ) {
    if (row.packAmount == null) return null;
    final Unit unit = row.packUnitId == null
        ? convention.packUnit
        : (Units.byId(row.packUnitId!) ??
              Units.parse(row.packUnitId!) ??
              convention.packUnit);
    if (row.packAmount! <= 0) {
      problems.add('pack amount is not positive');
      return null;
    }
    return Quantity.of(row.packAmount!, unit);
  }

  /// The reviewed package relationship, when this product has one.
  ///
  /// This is what makes "2 cans" answerable. `MacroCalculator` reads a
  /// container word through `activePackageCount`, which exists only when the
  /// relationship is valid *and* still matches the pack and the serving it
  /// was reviewed against. Version 1 is narrow on purpose: the serving must
  /// be a volume and the package a mass, because the pair is what implies a
  /// density. A product that cannot meet that gets no relationship rather
  /// than an invented one.
  static PackageNutrition? _relation({
    required SeedFood row,
    required PackConvention convention,
    required List<ServingOption> servings,
    required Quantity? pack,
    required List<String> problems,
  }) {
    if (convention.containerUnit == null) return null;
    final double? per = row.servingsPerPackage;
    if (per == null) {
      problems.add(
        'a ${convention.containerUnit!.label} is countable, but no '
        'servings-per-package was reviewed, so "2 '
        '${convention.containerUnit!.label}s" will not resolve',
      );
      return null;
    }
    if (pack == null ||
        pack.kind != UnitKind.volume && pack.kind != UnitKind.mass) {
      problems.add('no package amount to anchor the container serving');
      return null;
    }

    ServingOption? volume;
    for (final ServingOption option in servings) {
      if (option.amount.kind == UnitKind.volume) {
        volume = option;
        break;
      }
    }
    if (volume == null) {
      problems.add(
        'the package relationship needs a volume serving (a cup reading on '
        'the label); without one "2 ${convention.containerUnit!.label}s" '
        'cannot be answered',
      );
      return null;
    }

    final PackageNutrition relation = PackageNutrition.manual(
      servingsPerPackage: per,
      servingOptionId: volume.id,
      servingAmount: volume.amount,
      packageAmount: pack,
    );
    if (!relation.isValid) {
      problems.add(
        'the package relationship is not a complete version 1 record, so '
        'the server would refuse it',
      );
      return null;
    }
    return relation;
  }
}
