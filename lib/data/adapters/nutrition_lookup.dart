import 'package:flutter/foundation.dart';

import '../../domain/foods/food_relevance.dart';
import '../../domain/models/food.dart';
import '../../domain/text/text_normaliser.dart';
import 'barcode_scanner.dart';
import 'nutrition_source.dart';

/// The lookup chain: library → Open Food Facts → USDA → manual (spec §5.5).
///
/// Order is the whole design. The household's own library is asked first
/// because it works offline and because a food this household has already
/// corrected must outrank a stranger's version of it. External sources follow
/// in the order the spec sets, and a miss everywhere is not an error — it is
/// the manual-entry path, which is a first-class outcome rather than a
/// failure.
class NutritionLookup {
  NutritionLookup(this.sources);

  /// In priority order. The first source with an answer wins for a barcode;
  /// search gathers from all of them.
  final List<NutritionSource> sources;

  /// The first match for a barcode, or null when nobody has heard of it.
  ///
  /// Stops at the first hit rather than polling everything: the library
  /// answering means the answer is already the household's own, and asking
  /// the internet afterwards could only produce a worse one.
  Future<BarcodeOutcome> byBarcode(String barcode) async {
    // Every form of the number, not just the digits as scanned. UPC-A is
    // EAN-13 with a leading zero and the databases disagree about which they
    // store, so looking up only what the camera read misses half the shelf
    // for no reason anyone could understand.
    final List<String> variants = BarcodeVariants.of(barcode);
    final List<String> unreachable = <String>[];
    for (final NutritionSource source in sources) {
      // Per variant, not per source. A transient failure on the first form of
      // the number used to abandon the rest, which threw away the whole
      // reason for trying more than one: the form that failed may not be the
      // form the database stores. Each form gets asked on its own.
      NutritionSourceUnavailable? failure;
      for (final String variant in variants) {
        try {
          final NutritionMatch? match = await source.byBarcode(variant);
          if (match != null) {
            return BarcodeOutcome(match, unreachable: unreachable);
          }
        } on NutritionSourceUnavailable catch (error) {
          failure = error;
        }
      }
      if (failure != null) {
        // Recorded once per source however many forms failed, and only when
        // none of them produced a hit. A source that answered about one form
        // and never answered about another has not settled the question: the
        // code it never answered about could be the one it holds.
        //
        // The next source still gets its turn either way: one host being down
        // is no reason to stop asking the others. But the miss this may add
        // up to is a different miss from everybody having answered.
        unreachable.add(source.displayName);
        _log(source, failure);
      }
    }
    return BarcodeOutcome(null, unreachable: unreachable);
  }

  /// The household's own library only, by barcode.
  ///
  /// For codes that mean something here and nothing outside — a produce PLU
  /// saved against a food is this household's decision about what 4011 means
  /// to them, and asking the internet about the number would fetch an
  /// unrelated product rather than a better answer.
  Future<NutritionMatch?> fromLibraryByBarcode(String barcode) async {
    for (final NutritionSource source in sources) {
      try {
        final NutritionMatch? match = await source.byBarcode(barcode);
        if (match != null && match.fromLibrary) return match;
      } on NutritionSourceUnavailable {
        // Nothing to report: only a library answer counts here, and a library
        // read that fails leaves the produce table — which is local, and the
        // real answer for a PLU — to take over. Letting it escape would leave
        // the scan screen spinning on an error nobody catches.
        continue;
      }
    }
    return null;
  }

  /// Search results from every source, the household's own first.
  ///
  /// Every source is asked at once and each gets a guaranteed share of the
  /// results. Taking them strictly in order looked right and was not: Open
  /// Food Facts returns a full page for almost any word, so it filled the
  /// whole quota and USDA — much the better source for unbranded staples —
  /// was never reached at all. A search for "cheddar cheese" came back with
  /// bottled water and no cheese.
  ///
  /// Priority still decides ties: shares are filled in order, leftover slots
  /// go to the earlier sources, and duplicates collapse onto the first
  /// source that offered them.
  /// A source that cannot be reached is reported alongside the results rather
  /// than counted as having nothing: see [NutritionSourceUnavailable].
  Future<SearchOutcome> search(String query, {int limit = 20}) async {
    if (sources.isEmpty || limit <= 0) return const SearchOutcome.empty();

    // Concurrently, because these are independent network calls and asking
    // them in turn makes the user wait for the sum of every timeout.
    //
    // Each is caught on its own, inside the futures rather than around them:
    // `Future.wait` abandons every result the moment any one future throws,
    // so catching outside would let one unreachable source discard the
    // answers of every source that worked.
    final List<List<NutritionMatch>?> perSource = await Future.wait(
      <Future<List<NutritionMatch>?>>[
        for (final NutritionSource source in sources)
          _ask(source, query, limit),
      ],
    );

    final List<String> unreachable = <String>[
      for (int i = 0; i < sources.length; i++)
        if (perSource[i] == null) sources[i].displayName,
    ];

    final List<List<NutritionMatch>> relevant = <List<NutritionMatch>>[
      for (final List<NutritionMatch>? matches in perSource)
        <NutritionMatch>[
          for (final NutritionMatch match
              in matches ?? const <NutritionMatch>[])
            if (_isRelevant(match, query)) match,
        ],
    ];

    final int share = (limit / sources.length).ceil();
    final Set<String> seenBarcodes = <String>{};
    final List<NutritionMatch> found = <NutritionMatch>[];

    void take(int sourceIndex, int upTo) {
      for (final NutritionMatch match in relevant[sourceIndex]) {
        if (found.length >= limit || upTo <= 0) return;
        if (found.contains(match)) continue;
        final String? barcode = match.food.barcode;
        if (barcode != null && !seenBarcodes.add(barcode)) continue;
        found.add(match);
        upTo--;
      }
    }

    for (int i = 0; i < sources.length; i++) {
      take(i, share);
    }
    // Slack from sources that had little or nothing goes to the trusted ones.
    for (int i = 0; i < sources.length && found.length < limit; i++) {
      take(i, limit);
    }

    return SearchOutcome(_ranked(found, query), unreachable: unreachable);
  }

  /// One source's answer, or null when it could not give one.
  Future<List<NutritionMatch>?> _ask(
    NutritionSource source,
    String query,
    int limit,
  ) async {
    try {
      return await source.search(query, limit: limit);
    } on NutritionSourceUnavailable catch (error) {
      _log(source, error);
      return null;
    }
  }

  /// Only [NutritionSourceUnavailable] is caught, here and in [byBarcode].
  ///
  /// Anything else thrown by a source is a bug in that source, and quietly
  /// relabelling it "unreachable" would hide it behind a message the user
  /// cannot act on — which is the same mistake, one layer up, as the empty
  /// list this whole type exists to replace.
  static void _log(NutritionSource source, NutritionSourceUnavailable error) {
    // The console, and only in debug. What the user is shown is the source's
    // name; [NutritionSourceUnavailable.reason] is third-party text of
    // unknown shape, useful for working out *why* at a developer's machine
    // and not something to put in front of someone mid-shop.
    if (kDebugMode) {
      debugPrint('${source.displayName} could not be reached: ${error.reason}');
    }
  }

  /// Puts the likeliest answer first.
  ///
  /// Source order alone decided this before, which meant the list was whatever
  /// Open Food Facts happened to return followed by whatever USDA happened to
  /// return — relevant, after the filter, but in no order a person could see a
  /// reason for. Name similarity replaced that and was better, but it still
  /// answered "red bell pepper" with veggie chips, hummus, and sauce, because
  /// those names really do contain more of the query than the vegetable's own
  /// name does. What separates them is not wording but kind, which is what
  /// [FoodRelevance] reads.
  ///
  /// The household's own foods stay on top regardless: they are few, they are
  /// already vouched for, and burying one under a stranger's product would
  /// undo the point of keeping a library.
  static List<NutritionMatch> _ranked(
    List<NutritionMatch> matches,
    String query,
  ) {
    final List<String> terms = FoodRelevance.termsOf(query);
    final Map<String, FoodRelevance> relevance = <String, FoodRelevance>{
      for (final NutritionMatch match in matches)
        match.food.id: FoodRelevance.of(match.food.name, terms),
    };

    final List<NutritionMatch> ordered = <NutritionMatch>[...matches];
    ordered.sort((NutritionMatch a, NutritionMatch b) {
      if (a.fromLibrary != b.fromLibrary) return a.fromLibrary ? -1 : 1;

      final FoodRelevance x = relevance[a.food.id]!;
      final FoodRelevance y = relevance[b.food.id]!;

      if (x.sameKind != y.sameKind) return x.sameKind ? -1 : 1;

      final int byName = y.score.compareTo(x.score);
      if (byName != 0) return byName;

      // Something with no numbers on it cannot be logged, so it sinks — but
      // it is still shown, flagged as incomplete, rather than hidden.
      final int byUsable = _usable(b).compareTo(_usable(a));
      if (byUsable != 0) return byUsable;

      // Between two equally good answers, the plain ingredient beats the
      // packaged version of it. Recipes are written in ingredients.
      if (a.isGeneric != b.isGeneric) return a.isGeneric ? -1 : 1;

      return b.confidence.compareTo(a.confidence);
    });
    return ordered;
  }

  /// Whether a result carries numbers worth logging.
  ///
  /// A food the household has confirmed is genuinely zero counts as usable:
  /// black coffee has nothing to show and is not thereby a worse answer than
  /// the half-filled import beneath it.
  static int _usable(NutritionMatch match) =>
      match.food.isZeroCalorie ||
          match.food.servingOptions.any(
            (ServingOption option) => !option.macros.isZero,
          )
      ? 1
      : 0;

  /// Whether a result has anything to do with what was asked for.
  ///
  /// Open Food Facts matches loosely enough to answer "cheddar cheese" with
  /// mineral water. A result the user cannot recognise as what they searched
  /// for is not a lead they have to weigh — it is work they have to do to
  /// ignore it, and enough of it reads as the search being broken.
  ///
  /// Words shorter than four characters are not used to filter: "oat" would
  /// throw away "Oatly" for want of a word boundary, and dropping a real
  /// answer is the worse mistake.
  static bool _isRelevant(NutritionMatch match, String query) {
    final List<String> terms = <String>[
      for (final String word in normaliseKey(query).split(' '))
        if (word.length >= 4) word,
    ];
    if (terms.isEmpty) return true;

    final String haystack = normaliseKey(
      '${match.food.name} ${match.food.brand ?? ''}',
    );
    return terms.any(haystack.contains);
  }
}

/// What a search of the outside world came back with.
///
/// Carries the sources that could not be asked as well as the matches,
/// because the two together are the only way to tell an empty shelf from a
/// broken one. A screen that has only the matches has to guess, and the guess
/// it makes — "nothing found" — is the wrong one.
@immutable
class SearchOutcome {
  const SearchOutcome(this.matches, {this.unreachable = const <String>[]});

  const SearchOutcome.empty()
    : matches = const <NutritionMatch>[],
      unreachable = const <String>[];

  final List<NutritionMatch> matches;

  /// Display names of the sources that could not be reached, in chain order.
  ///
  /// Names, not reasons: this is what a screen may show.
  final List<String> unreachable;

  /// True when some source could not be asked, whatever the matches say.
  ///
  /// Worth showing even alongside results: a page of Open Food Facts hits
  /// with USDA unreachable is missing exactly the whole foods a recipe wants,
  /// and looks complete.
  bool get isPartial => unreachable.isNotEmpty;
}

/// What a barcode lookup turned up, and what it could not ask.
@immutable
class BarcodeOutcome {
  const BarcodeOutcome(this.match, {this.unreachable = const <String>[]});

  final NutritionMatch? match;

  /// Display names of the sources that could not be reached.
  final List<String> unreachable;

  /// Nobody had it *and* everybody answered — the manual-entry path (§5.5).
  bool get isMiss => match == null && unreachable.isEmpty;

  /// Nobody had it, but somebody never answered. Not the same thing: offering
  /// manual entry here invites typing in a food the scan would have found.
  bool get isInconclusive => match == null && unreachable.isNotEmpty;
}

/// What a barcode scan turned up, and where from.
///
/// A miss is modelled as a value rather than a null so the screen can say
/// "nobody has heard of this — add it yourself" with the barcode in hand,
/// which is the path §5.5 asks for.
class BarcodeResult {
  const BarcodeResult.found(this.barcode, NutritionMatch this.match);
  const BarcodeResult.miss(this.barcode) : match = null;

  final String barcode;
  final NutritionMatch? match;

  bool get isMiss => match == null;

  /// True when something was found but is not to be trusted without a look.
  bool get needsReview => match?.isLowConfidence ?? false;

  FoodSource? get source => match?.source;
}
