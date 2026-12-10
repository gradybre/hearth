import 'package:meta/meta.dart';

import '../models/food.dart';
import '../text/text_normaliser.dart';

/// How the food library is ordered.
///
/// Deliberately shorter than the recipe list's: a food has no cook time, and
/// its calories belong to a serving rather than to the food, so sorting a
/// library of mixed servings by them would compare a teaspoon against a tin.
enum FoodSort {
  /// Most recently added or edited first — the default, because the food you
  /// want next is usually one you just scanned or corrected.
  recent('Recent'),

  nameAsc('A–Z');

  const FoodSort(this.label);

  /// What the sort control shows.
  final String label;
}

/// The food library's filter chips.
///
/// Same combining rule as the recipe library (spec §5.2): dimensions AND
/// together, values within a dimension OR together.
@immutable
class FoodFilter {
  const FoodFilter({
    this.text = '',
    this.sources = const <FoodSource>{},
    this.storeTags = const <String>{},
    this.needsAttention = false,
    this.hasBarcode = false,
    this.isDefault = false,
    this.sort = FoodSort.recent,
  });

  final String text;

  /// Where the numbers came from. Worth filtering on because it separates
  /// entries this household vouched for from a stranger's (spec §5.5).
  final Set<FoodSource> sources;

  final Set<String> storeTags;

  /// Only foods that cannot actually be logged — see [Food.needsAttention].
  final bool needsAttention;

  /// Only foods with a barcode: scanned packets, as against hand-entered
  /// generics like "white onion".
  final bool hasBarcode;

  /// Only the household's standing choices (spec §5.3).
  final bool isDefault;

  /// Ordering. Not a filter — it hides nothing — so it stays out of
  /// [activeCount] and survives a "clear filters".
  final FoodSort sort;

  static const FoodFilter none = FoodFilter();

  bool get isEmpty =>
      text.trim().isEmpty &&
      sources.isEmpty &&
      storeTags.isEmpty &&
      !needsAttention &&
      !hasBarcode &&
      !isDefault;

  int get activeCount =>
      sources.length +
      storeTags.length +
      (needsAttention ? 1 : 0) +
      (hasBarcode ? 1 : 0) +
      (isDefault ? 1 : 0);

  FoodFilter copyWith({
    String? text,
    Set<FoodSource>? sources,
    Set<String>? storeTags,
    bool? needsAttention,
    bool? hasBarcode,
    bool? isDefault,
    FoodSort? sort,
  }) => FoodFilter(
    text: text ?? this.text,
    sources: sources ?? this.sources,
    storeTags: storeTags ?? this.storeTags,
    needsAttention: needsAttention ?? this.needsAttention,
    hasBarcode: hasBarcode ?? this.hasBarcode,
    isDefault: isDefault ?? this.isDefault,
    sort: sort ?? this.sort,
  );

  FoodFilter toggleSource(FoodSource source) =>
      copyWith(sources: _toggle(sources, source));

  FoodFilter toggleStoreTag(String tag) =>
      copyWith(storeTags: _toggle(storeTags, normaliseKey(tag)));

  static Set<T> _toggle<T>(Set<T> values, T value) => values.contains(value)
      ? (<T>{...values}..remove(value))
      : <T>{...values, value};
}

/// Search, filter, and sort over the food library.
///
/// Pure and synchronous, for the same reason as [RecipeSearch]: a household's
/// library is small enough to filter in Dart, which makes it testable without
/// a database and makes offline behave exactly like online.
abstract final class FoodSearch {
  /// Whether a food survives the filter.
  static bool matches(Food food, FoodFilter filter) {
    if (food.isDeleted) return false;

    final String needle = normaliseKey(filter.text);
    if (needle.isNotEmpty) {
      final String name = normaliseKey(food.name);
      final String brand = normaliseKey(food.brand ?? '');
      if (!_answers(needle, name: name, brand: brand)) return false;
    }

    if (filter.sources.isNotEmpty && !filter.sources.contains(food.source)) {
      return false;
    }

    if (filter.storeTags.isNotEmpty) {
      final String tag = normaliseKey(food.storeTag ?? '');
      if (tag.isEmpty || !filter.storeTags.contains(tag)) return false;
    }

    if (filter.needsAttention && !food.needsAttention) return false;
    if (filter.hasBarcode && (food.barcode ?? '').isEmpty) return false;
    if (filter.isDefault && !food.isDefault) return false;

    return true;
  }

  /// Whether a food's own words answer what was typed.
  ///
  /// Word by word, which the ingredient picker has done for a while and this
  /// did not. A `contains` check is a *character* test, and it was wrong in
  /// both directions at once.
  ///
  /// Forwards, it required the typed words adjacent and in that order, so a
  /// food saved as "Potato, sweet, raw" was hidden from a search for "sweet
  /// potato" — the entry a household is most likely to have, invisible to the
  /// obvious way to look for it. Now every typed word has to appear somewhere
  /// in the name or the brand, in any order.
  ///
  /// Backwards — `needle.contains(name)`, there so an entry saved plainly as
  /// "White onion" is still found by someone typing more than that — it let
  /// any short saved name answer any longer word containing its letters: "Tea"
  /// for steak, "Ham" for graham, "Oat" for goat. So that direction now keeps
  /// whole words, while the forward one still lets a typed word be part of a
  /// longer one, because "oat" has to find "Oatly".
  /// Whether [food]'s own words answer [query] — one predicate, for every
  /// screen that offers foods (review F07).
  ///
  /// The reasoning below was worked out for the library screen and then stayed
  /// there. The log sheet, which is where logging speed is actually decided,
  /// kept its own one-line `food.name.toLowerCase().contains(needle)`: no
  /// brand, no words, one direction. So a Chipotle row was findable there only
  /// by its own item name, searching "chipotle" found nothing, and "sweet
  /// potato" missed a food saved as "Potato, sweet, raw" — on the one screen
  /// where a miss means retyping the food by hand.
  ///
  /// Four implementations of "does this food answer this text" is three too
  /// many. This is the one with the reasons attached, so it is the one that
  /// gets shared.
  static bool answers(Food food, String query) {
    final String needle = normaliseKey(query);
    if (needle.isEmpty) return true;
    return _answers(
      needle,
      name: normaliseKey(food.name),
      brand: normaliseKey(food.brand ?? ''),
    );
  }

  static bool _answers(
    String needle, {
    required String name,
    required String brand,
  }) {
    // One or two letters: every search box's first keystrokes, and nothing
    // there is long enough to match a word at a time. Narrow by substring so
    // the list still shrinks, and only forwards — the reverse direction is
    // the one that showed "Tea" for "steak".
    if (significantWords(needle).isEmpty) {
      return name.contains(needle) || brand.contains(needle);
    }

    if (wordCoverage(needle, '$name $brand') == 1) return true;

    return name.isNotEmpty &&
        wordCoverage(name, needle, wholeWordsOnly: true) == 1;
  }

  /// The library as the screen shows it.
  ///
  /// Name is always the final tiebreaker, so an ordering that cannot separate
  /// two foods — two undated ones, most obviously — still lands somewhere a
  /// person can predict.
  static List<Food> apply(Iterable<Food> foods, FoodFilter filter) {
    final List<Food> kept = <Food>[
      for (final Food food in foods)
        if (matches(food, filter)) food,
    ];

    kept.sort((Food a, Food b) {
      final int bySort = switch (filter.sort) {
        // Unknown sinks rather than sorting as "now": a food with no
        // timestamp has not just been saved.
        FoodSort.recent => switch ((a.updatedAt, b.updatedAt)) {
          (null, null) => 0,
          (null, _) => 1,
          (_, null) => -1,
          (final DateTime x, final DateTime y) => y.compareTo(x),
        },
        FoodSort.nameAsc => 0,
      };
      if (bySort != 0) return bySort;

      return normaliseKey(a.name).compareTo(normaliseKey(b.name));
    });
    return kept;
  }

  /// The store tags the library actually uses — the chips worth offering.
  ///
  /// Folded and de-duplicated, so "Costco" and "costco" are one chip.
  static List<String> storeTagsIn(Iterable<Food> foods) {
    final Set<String> tags = <String>{
      for (final Food food in foods)
        if (!food.isDeleted && normaliseKey(food.storeTag ?? '').isNotEmpty)
          normaliseKey(food.storeTag!),
    };
    return tags.toList()..sort();
  }

  /// The sources present in the library, in enum order so the chip row does
  /// not reshuffle itself as the library changes.
  static List<FoodSource> sourcesIn(Iterable<Food> foods) {
    final Set<FoodSource> present = <FoodSource>{
      for (final Food food in foods)
        if (!food.isDeleted) food.source,
    };
    return <FoodSource>[
      for (final FoodSource source in FoodSource.values)
        if (present.contains(source)) source,
    ];
  }
}
