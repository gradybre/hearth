import 'package:supabase/supabase.dart';

import '../../domain/parsing/usda_portion_parser.dart';
import '../../domain/units/portion_measure.dart';

/// What is known about one food's documented portions.
///
/// Three absences that look identical on screen and mean opposite things, so
/// they are three values rather than an empty list: nobody has asked yet, the
/// asking is in progress, USDA answered and this food states none, the source
/// could not be reached. A spinner for the second, "no documented measure"
/// for the third, and "couldn't reach USDA — try again" for the fourth.
enum PortionLookupState { unasked, loading, answered, unavailable }

/// Documented portions for a chosen USDA food (packet §1, spec §5.5).
///
/// Separate from [UsdaNutritionSource] because it answers a different
/// question at a different moment. Search runs per keystroke and must stay
/// fast; this runs once something has been chosen, or for a short list
/// somebody is looking at, and it is the only call that costs a second
/// round trip to FDC.
///
/// Three rules it exists to keep:
///
///   * **Never per result per keystroke.** The caller asks by id, after a
///     choice or for a bounded list. Twenty at a time, which is FDC's own
///     limit on `POST /v1/foods` — ask for twenty-one and the whole request
///     fails rather than the twenty-first.
///   * **Ask once.** An id already answered is not asked again; an id already
///     being asked joins the request in flight rather than starting a second.
///   * **Failing here must not cost the search.** This never throws. A source
///     that could not be reached leaves the id `unavailable` and the matches
///     already on screen untouched — being told nothing about a weight is a
///     small problem, and losing the list of foods is a large one.
class UsdaPortionLookup {
  UsdaPortionLookup(this._client);

  static const String functionName = 'usda-lookup';

  /// FDC's cap on one `POST /v1/foods`.
  static const int batchLimit = 20;

  /// Part of every cache key, so a change to what the function returns or to
  /// how it is parsed cannot be served out of a cache filled by the old one.
  /// Bump it when either end of that contract moves.
  static const String contractVersion = 'fdc-portions-1';

  final SupabaseClient _client;

  final Map<String, List<PortionMeasure>> _answered =
      <String, List<PortionMeasure>>{};
  final Map<String, Future<void>> _inFlight = <String, Future<void>>{};
  final Set<String> _unavailable = <String>{};

  /// Bumped by [clear]. A reply from before the bump is stale and dropped:
  /// without this, a request in flight when the household switched would
  /// land afterwards and refill the cache with the previous one's answers.
  int _generation = 0;

  String _key(int fdcId) => '$contractVersion:$fdcId';

  PortionLookupState stateOf(int fdcId) {
    final String key = _key(fdcId);
    if (_answered.containsKey(key)) return PortionLookupState.answered;
    if (_inFlight.containsKey(key)) return PortionLookupState.loading;
    if (_unavailable.contains(key)) return PortionLookupState.unavailable;
    return PortionLookupState.unasked;
  }

  /// What is already known, without asking. Empty for every state but
  /// [PortionLookupState.answered], where empty means "USDA states none".
  List<PortionMeasure> cached(int fdcId) =>
      _answered[_key(fdcId)] ?? const <PortionMeasure>[];

  /// Forgets everything. For a sign-out or a household switch.
  void clear() {
    _generation++;
    _answered.clear();
    _inFlight.clear();
    _unavailable.clear();
  }

  /// Measures for [fdcIds], fetching only what is not already known.
  ///
  /// Returns an entry for every id that has an answer, including an empty
  /// list where USDA states no usable portion. An id whose lookup failed is
  /// absent — the caller tells the two apart with [stateOf], because a map
  /// cannot say "asked, and could not find out".
  Future<Map<int, List<PortionMeasure>>> measuresFor(
    Iterable<int> fdcIds,
  ) async {
    // A set literal, so the same food asked for twice in one call is asked
    // for once — and it keeps insertion order, so the answer comes back in
    // the order the caller listed.
    final List<int> wanted = <int>{
      for (final int id in fdcIds)
        if (id > 0) id,
    }.toList();
    if (wanted.isEmpty) return const <int, List<PortionMeasure>>{};

    // Joining a request already in flight rather than starting a second is
    // the whole of the deduplication: two lines matched to the same food ask
    // once between them.
    final List<Future<void>> waits = <Future<void>>[
      for (final int id in wanted)
        if (_inFlight[_key(id)] case final Future<void> pending) pending,
    ];

    // Unasked, or asked and not reached. An id that failed is retried when
    // somebody asks for it again — which is what "try again" on the row
    // means, and the only way that button can work. Nothing retries on a
    // timer: the caller decides when, because the caller is the one that
    // knows whether a person is looking at it.
    final List<int> toFetch = <int>[
      for (final int id in wanted)
        if (stateOf(id) == PortionLookupState.unasked ||
            stateOf(id) == PortionLookupState.unavailable)
          id,
    ];

    for (int i = 0; i < toFetch.length; i += batchLimit) {
      final List<int> batch = toFetch.sublist(
        i,
        (i + batchLimit).clamp(0, toFetch.length),
      );
      final Future<void> request = _fetch(batch);
      for (final int id in batch) {
        _inFlight[_key(id)] = request;
      }
      waits.add(request);
    }

    await Future.wait<void>(waits);

    return <int, List<PortionMeasure>>{
      for (final int id in wanted)
        if (_answered[_key(id)] case final List<PortionMeasure> found)
          id: found,
    };
  }

  Future<void> _fetch(List<int> batch) async {
    final int generation = _generation;
    Map<int, List<PortionMeasure>> parsed = const <int, List<PortionMeasure>>{};
    bool reached = false;

    try {
      final FunctionResponse response = await _client.functions.invoke(
        functionName,
        body: <String, Object?>{'fdcIds': batch},
      );
      parsed = _parse(response.data);
      reached = true;
    } on Object catch (_) {
      // Deliberately swallowed, and deliberately not rethrown as
      // `NutritionSourceUnavailable`: a caller that lost its list of foods
      // because a weight lookup failed would be a worse bug than the missing
      // weight. The state says what happened; the search is untouched.
      reached = false;
    }

    // Landed after a clear. Dropping it is the point of the generation: the
    // answers belong to a household, or a session, that is no longer the one
    // being asked about.
    if (generation != _generation) return;

    for (final int id in batch) {
      // `.ignore()` because this is the future we are running inside: it is
      // being dropped from the register, not abandoned, and its errors are
      // already handled above.
      _inFlight.remove(_key(id))?.ignore();
      if (!reached) {
        _unavailable.add(_key(id));
        continue;
      }
      _unavailable.remove(_key(id));
      _answered[_key(id)] = parsed[id] ?? const <PortionMeasure>[];
    }
  }

  /// The function's envelope, turned into measures by the one parser.
  Map<int, List<PortionMeasure>> _parse(Object? data) {
    if (data is! Map) return const <int, List<PortionMeasure>>{};
    final Object? portions = data['portions'];
    if (portions is! Map) return const <int, List<PortionMeasure>>{};

    final Map<int, List<PortionMeasure>> out = <int, List<PortionMeasure>>{};
    for (final MapEntry<Object?, Object?> entry in portions.entries) {
      final int? id = int.tryParse('${entry.key}');
      if (id == null) continue;
      final Object? rows = entry.value;
      if (rows is! List) continue;

      out[id] = UsdaPortionParser.measuresFrom(
        <UsdaPortionRow>[
          for (final Object? raw in rows)
            if (raw is Map)
              UsdaPortionRow(
                amount: _number(raw['amount']),
                gramWeight: _number(raw['gram_weight']),
                modifier: _text(raw['modifier']),
                measureUnitName: _text(raw['measure_unit']),
                portionDescription: _text(raw['portion_description']),
              ),
        ],
        // The exact FDC identity, not the display name: two records can read
        // the same and mean different foods, and a weight filed under a name
        // is a weight nobody can check.
        locator: 'fdc:$id',
        version: contractVersion,
        displayName: 'USDA FoodData Central',
      );
    }
    return out;
  }

  static num? _number(Object? value) =>
      value is num ? value : num.tryParse('${value ?? ''}');

  static String? _text(Object? value) {
    final String s = '${value ?? ''}'.trim();
    return s.isEmpty ? null : s;
  }
}
