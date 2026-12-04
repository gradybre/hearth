import '../units/mass_display_mode.dart';
import '../units/unit.dart';

/// How a kind of product is bought and measured in the US.
///
/// Keyed on the category rather than decided per item, so "canned goods read
/// in ounces" is one rule with one test rather than a judgement repeated at
/// every food and remembered differently each time.
enum PackCategory {
  /// Fresh meat and poultry: chicken breast, ground beef, pork chops.
  ///
  /// Sold by the pound, cooked by the ounce. The package reads "1.25 lb" and
  /// the recipe line reads "6 oz", so both have to be first-class.
  freshMeat,

  /// Cans and jars: corn, beans, tomatoes, sauce.
  ///
  /// The label states ounces and nothing else — a 15.25 oz can is never
  /// "0.95 lb" on any shelf in the country, which is why this category pins
  /// [MassDisplayMode.ounces] rather than letting the ladder promote it.
  cannedOrJarred,

  /// Bottled and cartoned liquids: milk, broth, oil, juice.
  bottledLiquid,

  /// Fresh produce sold loose or by the piece.
  produce,

  /// Boxed and bagged dry goods: rice, flour, oats, pasta.
  dryGood,
}

/// What a category decides about a food's presentation.
///
/// Three things, and deliberately only three — see [UsPackConventions] for
/// what this is not allowed to decide.
typedef PackConvention = ({
  /// How a mass amount is displayed. Per-food, as `§4` already defines it.
  MassDisplayMode massDisplayMode,

  /// The unit a package amount is authored in.
  Unit packUnit,

  /// The order serving options are written in.
  ///
  /// `Food.defaultServing` is literally `servingOptions.first`, so there is
  /// no primary-unit column to set — the order *is* the mechanism. Units the
  /// label does not support are skipped; this is a preference, not a demand.
  List<Unit> servingOrder,

  /// The container word that earns a whole-package serving, or null.
  ///
  /// Adding a "1 can" serving is what lets `2 cans` resolve through the
  /// package-count path. Always one of the five units carrying
  /// [Unit.namesAPackage]; anything else would read as a portion and never
  /// reach that path.
  Unit? containerUnit,
});

/// The US buying conventions, as a table.
///
/// ## What this is not
///
/// It never produces a density, a conversion factor, or any number that
/// crosses between volume and mass. §4 is explicit that "missing data never
/// creates a universal cup-to-ounce factor", and §12 leaves the density
/// table's scope open — so this answers neither. It chooses a display mode, a
/// package unit, a serving order and whether a container serving exists.
/// Volume↔mass still comes from the food's own density or its reviewed
/// package relationship, in the precedence `MacroCalculator` already applies.
///
/// A category whose US convention is genuinely unclear is not in this enum.
/// [categoryFor] answers null rather than guessing, and the seeder asks.
abstract final class UsPackConventions {
  static const Map<PackCategory, PackConvention> _table =
      <PackCategory, PackConvention>{
        PackCategory.freshMeat: (
          // The lb/oz ladder: a 1.25 lb package reads as pounds, a 6 oz
          // portion as ounces, which is what the ladder is for.
          massDisplayMode: MassDisplayMode.weight,
          packUnit: Units.pound,
          servingOrder: <Unit>[Units.ounce, Units.gram],
          containerUnit: null,
        ),
        PackCategory.cannedOrJarred: (
          // Pinned, not laddered. "15.25 oz" is how the can is sold, named
          // and shopped for; promoting it to pounds would make the food
          // disagree with the object in the cupboard.
          massDisplayMode: MassDisplayMode.ounces,
          packUnit: Units.ounce,
          servingOrder: <Unit>[Units.cup, Units.ounce, Units.gram],
          containerUnit: Units.can,
        ),
        PackCategory.bottledLiquid: (
          massDisplayMode: MassDisplayMode.automatic,
          packUnit: Units.flOz,
          servingOrder: <Unit>[Units.cup, Units.flOz, Units.millilitre],
          containerUnit: Units.bottle,
        ),
        PackCategory.produce: (
          // Loose produce is weighed at the till and cooked by the piece, so
          // the count leads and the weight backs it up.
          massDisplayMode: MassDisplayMode.automatic,
          packUnit: Units.pound,
          servingOrder: <Unit>[Units.item, Units.ounce, Units.gram],
          containerUnit: null,
        ),
        PackCategory.dryGood: (
          massDisplayMode: MassDisplayMode.ounces,
          packUnit: Units.ounce,
          servingOrder: <Unit>[Units.cup, Units.tbsp, Units.ounce, Units.gram],
          containerUnit: Units.package,
        ),
      };

  /// The convention for [category]. Total over the enum by construction.
  static PackConvention of(PackCategory category) => _table[category]!;

  /// Every category, for a caller that wants to show the choices.
  static List<PackCategory> get categories => PackCategory.values;

  /// A conservative guess at a category from a product's words, or null.
  ///
  /// Null is the useful answer and the common one. A wrong category silently
  /// changes how every amount of that food reads, and the seeder has a human
  /// reviewing each row anyway — so this only answers where the wording is
  /// unambiguous, and leaves the rest to be asked.
  static PackCategory? categoryFor(String product) {
    final String text = product.toLowerCase();

    bool has(List<String> words) => words.any(text.contains);

    // Order matters: "canned corn" is a can before it is produce, and
    // "chicken broth" is a liquid before it is meat.
    if (has(<String>['canned', ' can ', 'jarred', ' jar ', 'tinned'])) {
      return PackCategory.cannedOrJarred;
    }
    if (has(<String>['broth', 'stock', 'milk', 'juice', 'oil', 'vinegar'])) {
      return PackCategory.bottledLiquid;
    }
    if (has(<String>[
      'chicken breast',
      'chicken thigh',
      'ground beef',
      'ground turkey',
      'pork chop',
      'steak',
    ])) {
      return PackCategory.freshMeat;
    }
    if (has(<String>['rice', 'flour', 'oats', 'pasta', 'sugar'])) {
      return PackCategory.dryGood;
    }
    return null;
  }
}
