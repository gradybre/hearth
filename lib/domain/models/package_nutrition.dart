import 'dart:convert';

import 'package:meta/meta.dart';

import '../units/quantity.dart';
import '../units/unit.dart';

/// Where a package/nutrition relationship's numbers came from (spec R13).
enum PackageNutritionSource {
  /// Typed in by hand.
  manual,

  /// Read off a photographed label through the label-scan flow.
  photos,

  /// Some fields typed, some read from a photo.
  mixed,
}

/// What state the package and its nutrition serving were measured in.
///
/// Only `asPackaged` exists today — a package weighed and a serving measured
/// in the same state the label describes. Deliberately not a general
/// preparation-yield model (spec R9): a net weight that includes packing
/// liquid cannot state a drained serving's weight, and a dry weight cannot
/// state a cooked one's, so neither is allowed to activate automatically.
enum PackageNutritionBasis {
  /// Package and serving describe the same contents, as sold.
  asPackaged,

  /// Weighed after the packing liquid is poured off. A version-2 basis only:
  /// a net weight including liquid cannot state this, which is why R9
  /// refused it, and the answer is to let somebody *say* which state they
  /// measured rather than to infer it.
  drained,

  /// Measured cooked, from a package sold dry.
  cooked,

  /// Measured dry, from a package sold cooked or wet.
  dry,
}

/// Which two amounts a version-2 record relates (spec §4, contract 2).
///
/// Version 1 could state exactly one of these — a mass package against a
/// volume serving — and `isValid` enforced it narrowly and on purpose. The
/// other four are the ones a real label prints and the review asked for.
enum PackageEquivalence {
  /// A mass package, a volume serving. Version 1's only shape, and the only
  /// one that implies a density.
  packageToServing,

  /// A mass package, a mass serving: "500 g, 10 servings of 50 g".
  packageToMass,

  /// A volume package, a volume serving: a 2 l carton of 250 ml glasses.
  volumeToVolume,

  /// A mass or volume package against a counted serving: "about 12 cloves in
  /// this bulb". The question version 1 deliberately refused, now answerable
  /// because somebody reviewed it and said so rather than it being derived.
  namedCount,

  /// A counted package against a measured serving: a box of six 45 g bars.
  multipack;

  static PackageEquivalence? byName(String name) {
    for (final PackageEquivalence e in PackageEquivalence.values) {
      if (e.name == name) return e;
    }
    return null;
  }
}

/// Whether a version-2 record converts, or is only evidence awaiting review.
///
/// Non-negotiable 4: nothing automated writes user data without a human
/// pass. A record read off a label is kept the moment it is read, and
/// converts only once somebody has said it is right.
enum PackageEquivalenceStatus { confirmed, needsReview }

/// A reviewed, food-scoped relationship between a package's net amount, a
/// chosen nutrition serving, and how many of that serving the package holds
/// (spec R9–R13).
///
/// Deliberately does not import `Food` — this is the atomic value a food
/// carries, not a thing that knows about foods, and importing it back would
/// create a cycle between the two files.
///
/// Only version 1 is understood. An unrecognised future version is kept
/// entirely as opaque [rawJson] so an old client round-trips it untouched on
/// an unrelated edit rather than silently discarding it or half-parsing it
/// into something wrong.
@immutable
class PackageNutrition {
  const PackageNutrition._({
    required this.version,
    this.servingsPerPackage,
    this.servingOptionId,
    this.servingAmount,
    this.packageAmount,
    this.isApproximate = false,
    this.source,
    this.basis,
    this.relation,
    this.status,
    required this.rawJson,
  });

  /// Builds a version-2 record for one of the four new equivalences (spec
  /// §4, contract 2).
  ///
  /// Separate from [PackageNutrition.manual] rather than a parameter on it,
  /// so that no existing call site can wander into writing version 2 by
  /// omission. A mass-package/volume-serving relationship goes through
  /// `manual` and stays version 1; this is for the shapes version 1 cannot
  /// express.
  ///
  /// [status] is required and has no default on purpose. "Did a human look at
  /// this" is not a question with a safe default (non-negotiable 4), and a
  /// `= confirmed` here is how a label-reader's guess would eventually get
  /// written as somebody's reviewed answer.
  factory PackageNutrition.equivalence({
    required PackageEquivalence relation,
    required PackageEquivalenceStatus status,
    required double servingsPerPackage,
    required String servingOptionId,
    required Quantity servingAmount,
    required Quantity packageAmount,
    bool isApproximate = false,
    PackageNutritionSource source = PackageNutritionSource.manual,
    PackageNutritionBasis basis = PackageNutritionBasis.asPackaged,
  }) => PackageNutrition._(
    version: _equivalenceVersion,
    relation: relation,
    status: status,
    servingsPerPackage: servingsPerPackage,
    servingOptionId: servingOptionId,
    servingAmount: servingAmount,
    packageAmount: packageAmount,
    isApproximate: isApproximate,
    source: source,
    basis: basis,
    rawJson: const <String, dynamic>{},
  );

  /// Builds a version-1 record from reviewed, known-good inputs — the shape
  /// the food editor saves once the user has confirmed the preview sentence
  /// (spec R10).
  ///
  /// This does not itself validate the numbers; [isValid] is the single
  /// source of truth for whether a record — built this way or read back from
  /// storage — is usable, so the two paths can never disagree about what
  /// counts as valid.
  factory PackageNutrition.manual({
    required double servingsPerPackage,
    required String servingOptionId,
    required Quantity servingAmount,
    required Quantity packageAmount,
    bool isApproximate = false,
    PackageNutritionSource source = PackageNutritionSource.manual,
    PackageNutritionBasis basis = PackageNutritionBasis.asPackaged,
  }) => PackageNutrition._(
    version: 1,
    servingsPerPackage: servingsPerPackage,
    servingOptionId: servingOptionId,
    servingAmount: servingAmount,
    packageAmount: packageAmount,
    isApproximate: isApproximate,
    source: source,
    basis: basis,
    rawJson: const <String, dynamic>{},
  );

  /// Always 1 for anything this code understands. A different value means
  /// [rawJson] is the only trustworthy thing here.
  final int version;

  /// How many of [servingAmount] one package holds. Positive and finite —
  /// fractional counts (2.5 servings) are valid.
  final double? servingsPerPackage;

  /// The id of the `ServingOption` this relationship is anchored to. Never
  /// resolved to an actual serving here — that lookup, and the staleness
  /// check it implies, belongs to the food that owns both (see
  /// `Food.activePackageServing`).
  final String? servingOptionId;

  /// A snapshot of the selected serving's amount at the moment this was
  /// reviewed. Must be a volume — only mass-package/volume-serving
  /// relationships are supported today (spec R9).
  final Quantity? servingAmount;

  /// A snapshot of the package's net amount at the moment this was reviewed.
  /// Must be a mass.
  final Quantity? packageAmount;

  /// Whether the printed servings-per-package count was qualified as "about"
  /// on the label. Preserved and surfaced rather than silently treated as
  /// exact (spec R10).
  final bool isApproximate;

  final PackageNutritionSource? source;

  final PackageNutritionBasis? basis;

  /// Which two amounts this relates (spec §4, contract 2). Null on a
  /// version-1 record, which could only ever state [PackageEquivalence
  /// .packageToServing] — read it through [equivalence], which says so.
  final PackageEquivalence? relation;

  /// Whether a version-2 record converts or is evidence awaiting a human
  /// (non-negotiable 4). Null on a version-1 record, which is confirmed by
  /// construction: nothing could write one but a review screen.
  final PackageEquivalenceStatus? status;

  /// What this record relates, whatever version wrote it.
  PackageEquivalence get equivalence =>
      relation ?? PackageEquivalence.packageToServing;

  /// Whether somebody has said this is right.
  PackageEquivalenceStatus get reviewStatus =>
      status ?? PackageEquivalenceStatus.confirmed;

  /// Whether this record may be used to convert without further asking.
  ///
  /// Separate from [isValid] on purpose: a well-formed record read off a
  /// label and not yet confirmed is *valid evidence* and must be stored and
  /// shown, but it converts nothing until somebody has looked at it.
  bool get appliesAutomatically =>
      isValid && reviewStatus == PackageEquivalenceStatus.confirmed;

  /// Whether this record may drive a conversion on its own — the density
  /// route and the package-count route (spec R9, R12).
  ///
  /// Narrower than [appliesAutomatically], and left exactly where version 1
  /// had it: only an `as_packaged` record. R9's reasoning is that a net
  /// weight including packing liquid cannot state a drained serving's
  /// weight, and version 2's wider bases do not change that — they let
  /// somebody *record* that they measured a drained or cooked state, which is
  /// worth storing and showing, without that record silently answering
  /// "2 cans" for a can whose panel is drained.
  ///
  /// This is the property `package_count_units_test` was pinning by counting
  /// the basis enum's members. Said directly, it survives the enum growing.
  bool get convertsOnItsOwn =>
      appliesAutomatically && basis == PackageNutritionBasis.asPackaged;

  /// The decoded JSON this record was built from, verbatim. For an unknown
  /// [version] this is the entirety of what is known; for version 1 it is
  /// kept for reference but [toJson] rebuilds from the typed fields instead,
  /// so a value built through [PackageNutrition.manual] still serialises
  /// correctly despite never having had raw JSON of its own.
  final Map<String, dynamic> rawJson;

  /// What [PackageNutrition.manual] writes: still 1, deliberately.
  ///
  /// A plain mass-package/volume-serving relationship is expressible in
  /// version 1 and is written as version 1, byte for byte as before. Only a
  /// record using one of the four new equivalences is written as version 2.
  ///
  /// That ordering is the whole of the skew safety (CLAUDE.md rule 9). Had
  /// every new record become version 2, the other phone — and the hosted
  /// validator, until its migration lands — would have held every one of
  /// them inert, so an ordinary package link made on one phone would have
  /// stopped working on the other for no reason the user could see.
  static const int _currentVersion = 1;

  /// The version a new record using one of the four new equivalences gets.
  static const int _equivalenceVersion = 2;

  /// Every version this build can act on.
  ///
  /// A **set**, and that is the finding this contract turned on. `isValid`
  /// used to open with `version != _currentVersion`, so bumping the current
  /// version would have deactivated every existing version-1 record on the
  /// new build — not corrupting them, but quietly stopping every confirmed
  /// package relationship in prod from applying, with no message, because
  /// the staleness cue runs off the same getter. It would have looked like
  /// the new feature working.
  static const Set<int> _supportedVersions = <int>{1, 2};

  /// Whether this record is complete, well-formed, and describes a
  /// mass-package/volume-serving relationship this code can act on.
  ///
  /// False for an unknown version, missing fields, a non-finite or
  /// non-positive count, a package that isn't a mass, or a serving that
  /// isn't a volume — deliberately excluding count units, since "how many
  /// millilitres is one clove" is not a question this relationship answers
  /// (spec R9).
  bool get isValid {
    if (!_supportedVersions.contains(version)) return false;
    final double? count = servingsPerPackage;
    final String? id = servingOptionId;
    final Quantity? serving = servingAmount;
    final Quantity? package = packageAmount;
    if (count == null || !count.isFinite || count <= 0) return false;
    if (id == null || id.trim().isEmpty) return false;
    if (source == null) return false;
    if (rawJson.isNotEmpty && rawJson['is_approximate'] is! bool) return false;
    if (serving == null || package == null) return false;
    if (!_isUsable(serving) || !_isUsable(package)) return false;
    if (!_kindsAgreeWithRelation(package.kind, serving.kind)) return false;
    if (!_basisIsAllowed) return false;
    // Version 2 says which relation it means and whether anybody has looked
    // at it. Both are required, because a record silent about either is a
    // record whose rules cannot be chosen — and defaulting it to version 1's
    // would apply mass/volume rules to a multipack.
    if (version == _equivalenceVersion &&
        (relation == null || status == null)) {
      return false;
    }
    // And version 1 must not carry them. A record claiming version 1 with a
    // relation key is a newer build's payload with the wrong number on it,
    // which is exactly the shape that would be read under the wrong rules.
    if (version == _currentVersion && (relation != null || status != null)) {
      return false;
    }
    // A count of 1e308 servings is finite and positive, and still divides a
    // real package into an overflow -- which read as a confirmed
    // relationship that answered no question anybody could ask, with no
    // staleness cue to explain it (review L11).
    //
    // For version 1 this is literally the density check, since density is
    // the only thing that record states. For the version-2 relations it is
    // the same arithmetic used as an overflow guard: a multipack states no
    // density, but a multipack whose numbers divide into nothing
    // representable is just as useless and for the same reason.
    if (_impliedGramsPerMillilitre == null) return false;
    // Measured on exactly the bytes that would be written, so a record can
    // never be refused at one size and persisted at another (review B4).
    final int? bytes = _encodedBytes;
    if (bytes == null || bytes > 4096) return false;
    return true;
  }

  /// Whether the two measured dimensions are the pair [equivalence] claims.
  ///
  /// Version 1 is pinned to mass package / volume serving by being pinned to
  /// [PackageEquivalence.packageToServing] — its rule is unchanged, it is
  /// simply written here once instead of twice.
  bool _kindsAgreeWithRelation(UnitKind package, UnitKind serving) =>
      switch (equivalence) {
        PackageEquivalence.packageToServing =>
          package == UnitKind.mass && serving == UnitKind.volume,
        PackageEquivalence.packageToMass =>
          package == UnitKind.mass && serving == UnitKind.mass,
        PackageEquivalence.volumeToVolume =>
          package == UnitKind.volume && serving == UnitKind.volume,
        // A bulb of garlic weighed or measured, against a count of cloves.
        // The count is on the *serving* side: "how many cloves in this" is
        // the question, and a counted package with a counted serving says
        // nothing at all.
        PackageEquivalence.namedCount =>
          (package == UnitKind.mass || package == UnitKind.volume) &&
              serving == UnitKind.count,
        // A box of six bars: counted package, measured or counted serving.
        PackageEquivalence.multipack => package == UnitKind.count,
      };

  /// Which states a record may claim it measured in.
  ///
  /// Version 1 allows only `as_packaged`, and R9's reasoning is why: a net
  /// weight including packing liquid cannot state a drained serving, and
  /// nothing should infer one. Version 2 allows the other three because
  /// somebody *says* which state they measured rather than it being derived —
  /// and the record still converts only once confirmed.
  bool get _basisIsAllowed => version == _currentVersion
      ? basis == PackageNutritionBasis.asPackaged
      : basis != null;

  static bool _isUsable(Quantity q) =>
      q.canonicalAmount.isFinite &&
      q.canonicalAmount > 0 &&
      q.preferredUnit != null &&
      q.preferredUnit!.kind == q.kind;

  /// Grams per millilitre implied by this relationship — the package's mass
  /// spread across every serving it holds — or null when [isValid] is false.
  ///
  /// General rule (spec R9): for package mass P, N servings per package, and
  /// serving volume V, density = P / (N × V), all in canonical units.
  /// Only [PackageEquivalence.packageToServing] implies one: it is the one
  /// relation with a mass on one side and a volume on the other. A multipack
  /// of bars and a count of cloves state real, useful facts and state nothing
  /// about density, and returning a number here for them would put a wrong
  /// gram-per-millilitre on the food.
  ///
  /// And it is [convertsOnItsOwn], not [isValid] and not
  /// [appliesAutomatically]: a well-formed record nobody has confirmed
  /// converts nothing, and a *confirmed* record measured drained is the
  /// precise case R9 refuses — a net weight including packing liquid cannot
  /// state a drained cup's weight, however carefully somebody reviewed it.
  /// This gated on `appliesAutomatically` while I wrote it, and the test
  /// below caught it producing 0.599 g/ml for a drained panel.
  double? get gramsPerMillilitre =>
      convertsOnItsOwn && equivalence == PackageEquivalence.packageToServing
      ? _impliedGramsPerMillilitre
      : null;

  /// The same arithmetic without first asking whether the record is valid, so
  /// [isValid] can use it as one of its own conditions rather than the two
  /// calling each other for ever.
  double? get _impliedGramsPerMillilitre {
    final Quantity? serving = servingAmount;
    final Quantity? package = packageAmount;
    final double? count = servingsPerPackage;
    if (serving == null || package == null || count == null) return null;
    final double totalVolume = serving.canonicalAmount * count;
    if (!totalVolume.isFinite || totalVolume <= 0) return null;
    final double density = package.canonicalAmount / totalVolume;
    return density.isFinite && density > 0 ? density : null;
  }

  /// How many bytes [toJson] comes to, or null when it cannot be encoded at
  /// all -- a raw map from a future version holding something `jsonEncode`
  /// refuses. Either way this never throws out of [isValid], which is read on
  /// every food in the library.
  int? get _encodedBytes {
    try {
      final json = toJson();
      // The server bounds jsonb::text, whose separators and exponent numbers
      // can be longer than compact wire JSON. Enforce both representations.
      final wire = utf8.encode(jsonEncode(json)).length;
      final stored = _jsonbBytes(json);
      return wire > stored ? wire : stored;
    } on Object {
      return null;
    }
  }

  static int _jsonbBytes(Object? value) {
    if (value is Map) {
      return 2 +
          (value.isEmpty ? 0 : (value.length - 1) * 2) +
          value.entries.fold<int>(
            0,
            (n, e) =>
                n +
                utf8.encode(jsonEncode(e.key)).length +
                2 +
                _jsonbBytes(e.value),
          );
    }
    if (value is List) {
      return 2 +
          (value.isEmpty ? 0 : (value.length - 1) * 2) +
          value.fold<int>(0, (n, e) => n + _jsonbBytes(e));
    }
    final text = jsonEncode(value);
    if (value is num && text.toLowerCase().contains('e')) {
      final parts = text.toLowerCase().split('e');
      final negative = parts[0].startsWith('-');
      final mantissa = negative ? parts[0].substring(1) : parts[0];
      final dot = mantissa.indexOf('.');
      final digits = mantissa.replaceAll('.', '').length;
      final point = (dot < 0 ? digits : dot) + int.parse(parts[1]);
      final length = point <= 0
          ? 2 - point + digits
          : point >= digits
          ? point
          : digits + 1;
      return length + (negative ? 1 : 0);
    }
    return utf8.encode(text).length;
  }

  /// Pure comparison: whether [pack], [servingId] and [servingAmount] still
  /// describe what this relationship was reviewed against.
  ///
  /// No lookup here — the caller (a `Food`) supplies the current facts to
  /// compare against the snapshot. Reordering an unrelated serving list
  /// never changes this answer, because it never sees the list at all.
  bool matches({
    required Quantity? pack,
    required String? servingId,
    required Quantity? servingAmount,
  }) {
    if (!isValid) return false;
    if (servingId != servingOptionId) return false;
    if (pack == null || servingAmount == null) return false;
    return _sameQuantity(pack, packageAmount!) &&
        _sameQuantity(servingAmount, this.servingAmount!);
  }

  static bool _sameQuantity(Quantity a, Quantity b) {
    if (a.kind != b.kind || a.preferredUnit != b.preferredUnit) return false;
    final double scale = b.canonicalAmount.abs() < 1
        ? 1
        : b.canonicalAmount.abs();
    return (a.canonicalAmount - b.canonicalAmount).abs() <= 1e-9 * scale + 1e-9;
  }

  /// Serialises to the compact JSON shape persisted server-side (spec R13).
  ///
  /// For an unrecognised version this returns [rawJson] untouched — the
  /// whole point of keeping it, so an old client's unrelated edit does not
  /// clobber a future format it cannot understand.
  Map<String, dynamic> toJson() {
    // Parsed records are immutable evidence, including malformed fields and
    // extensions we cannot interpret. Only an explicit new confirmation
    // creates a fresh typed record; an unrelated save preserves the original.
    if (rawJson.isNotEmpty) return Map<String, dynamic>.of(rawJson);
    return <String, dynamic>{
      'version': version,
      'servings_per_package': servingsPerPackage,
      'serving_option_id': servingOptionId,
      'serving_amount': servingAmount == null
          ? null
          : _quantityToJson(servingAmount!),
      'package_amount': packageAmount == null
          ? null
          : _quantityToJson(packageAmount!),
      'is_approximate': isApproximate,
      'source': source == null ? null : _sourceToJson(source!),
      'basis': basis == null ? null : _basisToJson(basis!),
      // Omitted entirely on a version-1 record rather than written as null.
      // An older build and the hosted validator both reject unexpected keys
      // in some shapes, and a version-1 record has to stay the bytes it has
      // always been.
      if (relation != null) 'relation': relation!.name,
      if (status != null) 'status': _statusToJson(status!),
    };
  }

  /// Whether this record may be attached to an outgoing food payload (R13).
  ///
  /// A malformed version-1 record is kept locally -- the original facts are
  /// what a correction is made from (spec R10) -- but is never pushed, because
  /// the server's check constraint refuses the *whole* food upsert. The
  /// pending write then retries to its cap and that food stops syncing
  /// entirely, taking the name, macro and serving edits made alongside it
  /// with it (review B4).
  ///
  /// A record whose version this build does not understand is sendable so
  /// long as it fits the cap: it came from a server that accepted it, it is
  /// round-tripped verbatim, and withholding it here would be this build
  /// quietly deleting a newer build's work.
  ///
  /// Staleness is deliberately not consulted. A relationship whose package
  /// has since moved is still a true record of what somebody reviewed; it is
  /// the client that declines to compute from it until it is confirmed again.
  ///
  /// Note on basis (review M9): [PackageNutrition.manual] means a human
  /// reviewed these facts in the editor, which is the precondition for
  /// `asPackaged`. It deliberately takes no label-reading, and a caller
  /// applying a scanned panel must branch on that reading's own basis --
  /// prepared, drained or unreadable panels have no member here and must not
  /// reach this factory.
  bool get isSendable {
    final int? bytes = _encodedBytes;
    if (bytes == null || bytes > 4096) return false;
    return version > _currentVersion || isValid;
  }

  static Map<String, dynamic> _quantityToJson(Quantity q) => <String, dynamic>{
    'canonical_amount': q.canonicalAmount,
    'kind': q.kind.name,
    'unit': q.preferredUnit?.id,
  };

  /// Tolerant parse: never throws. Anything that does not decode into a
  /// sensible field is left null, and [isValid] reports the result rather
  /// than an exception interrupting an otherwise fine sync or load.
  factory PackageNutrition.fromJson(Map<String, dynamic> json) {
    final Object? versionRaw = json['version'];
    final int version =
        versionRaw is num &&
            versionRaw.isFinite &&
            versionRaw == versionRaw.roundToDouble()
        ? versionRaw.toInt()
        : -1;

    if (!_supportedVersions.contains(version)) {
      return PackageNutrition._(version: version, rawJson: json);
    }

    return PackageNutrition._(
      // The version the payload stated, not this build's current one. Both
      // are supported and they are read under different rules; collapsing
      // them here would read a version-2 multipack as a version-1 density.
      version: version,
      servingsPerPackage: _asFinite(json['servings_per_package']),
      servingOptionId: json['serving_option_id'] is String
          ? json['serving_option_id'] as String
          : null,
      servingAmount: _quantityFromJson(json['serving_amount']),
      packageAmount: _quantityFromJson(json['package_amount']),
      isApproximate: json['is_approximate'] == true,
      source: _sourceFromJson(json['source']),
      basis: _basisFromJson(json['basis']),
      relation: _relationFromJson(json['relation']),
      status: _statusFromJson(json['status']),
      rawJson: json,
    );
  }

  static double? _asFinite(Object? value) {
    if (value is! num) return null;
    final double d = value.toDouble();
    return d.isFinite ? d : null;
  }

  static Quantity? _quantityFromJson(Object? value) {
    if (value is! Map) return null;
    final Object? amountRaw = value['canonical_amount'];
    if (amountRaw is! num) return null;
    final double amount = amountRaw.toDouble();
    final UnitKind? kind = _kindFromJson(value['kind']);
    if (kind == null) return null;
    final Object? unitRaw = value['unit'];
    final Unit? unit = unitRaw is String ? Units.byId(unitRaw) : null;
    return Quantity.canonical(
      canonicalAmount: amount,
      kind: kind,
      preferredUnit: unit,
    );
  }

  static UnitKind? _kindFromJson(Object? value) {
    if (value is! String) return null;
    for (final UnitKind k in UnitKind.values) {
      if (k.name == value) return k;
    }
    return null;
  }

  static PackageNutritionSource? _sourceFromJson(Object? value) =>
      switch (value) {
        'manual' => PackageNutritionSource.manual,
        'photos' => PackageNutritionSource.photos,
        'mixed' => PackageNutritionSource.mixed,
        _ => null,
      };

  static String _sourceToJson(PackageNutritionSource source) =>
      switch (source) {
        PackageNutritionSource.manual => 'manual',
        PackageNutritionSource.photos => 'photos',
        PackageNutritionSource.mixed => 'mixed',
      };

  static PackageNutritionBasis? _basisFromJson(Object? value) =>
      switch (value) {
        'as_packaged' => PackageNutritionBasis.asPackaged,
        'drained' => PackageNutritionBasis.drained,
        'cooked' => PackageNutritionBasis.cooked,
        'dry' => PackageNutritionBasis.dry,
        _ => null,
      };

  static String _basisToJson(PackageNutritionBasis basis) => switch (basis) {
    PackageNutritionBasis.asPackaged => 'as_packaged',
    PackageNutritionBasis.drained => 'drained',
    PackageNutritionBasis.cooked => 'cooked',
    PackageNutritionBasis.dry => 'dry',
  };

  static PackageEquivalence? _relationFromJson(Object? value) =>
      value is String ? PackageEquivalence.byName(value) : null;

  static PackageEquivalenceStatus? _statusFromJson(Object? value) =>
      switch (value) {
        'confirmed' => PackageEquivalenceStatus.confirmed,
        'needs_review' => PackageEquivalenceStatus.needsReview,
        _ => null,
      };

  static String _statusToJson(PackageEquivalenceStatus status) =>
      switch (status) {
        PackageEquivalenceStatus.confirmed => 'confirmed',
        PackageEquivalenceStatus.needsReview => 'needs_review',
      };

  @override
  String toString() =>
      'PackageNutrition(v$version, valid: $isValid, servingOptionId: '
      '$servingOptionId)';
}
