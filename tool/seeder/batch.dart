import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:hearth/domain/foods/us_pack_conventions.dart';

/// Where a row stands. Nothing is written until this says so.
///
/// `pending` is the default and cannot be skipped past: non-negotiable 4
/// says anything automated that produces user data passes a human first, and
/// a default of "approved" would make that a formality.
enum RowDecision { pending, approved, rejected }

RowDecision _decisionFrom(Object? raw) => switch ('$raw') {
  'approved' => RowDecision.approved,
  'rejected' => RowDecision.rejected,
  _ => RowDecision.pending,
};

/// One serving row as gathered, with the macros exactly as the label states.
class SeedServing {
  const SeedServing({
    required this.label,
    required this.amount,
    required this.unitId,
    required this.kcal,
    required this.proteinG,
    required this.carbG,
    required this.fatG,
    this.fiberG,
    this.sodiumMg,
    this.cholesterolMg,
  });

  factory SeedServing.fromJson(Map<String, dynamic> json) => SeedServing(
    label: '${json['label'] ?? ''}',
    amount: (json['amount'] as num?)?.toDouble() ?? 0,
    unitId: '${json['unit'] ?? ''}',
    kcal: (json['kcal'] as num?)?.toDouble() ?? 0,
    proteinG: (json['protein_g'] as num?)?.toDouble() ?? 0,
    carbG: (json['carb_g'] as num?)?.toDouble() ?? 0,
    fatG: (json['fat_g'] as num?)?.toDouble() ?? 0,
    // Null is unknown and stays unknown. Coalescing to zero here would
    // claim a label said "0 g fiber" when it never mentioned fiber, which
    // is the distinction `upsert_food` deliberately preserves.
    fiberG: (json['fiber_g'] as num?)?.toDouble(),
    sodiumMg: (json['sodium_mg'] as num?)?.toDouble(),
    cholesterolMg: (json['cholesterol_mg'] as num?)?.toDouble(),
  );

  final String label;
  final double amount;
  final String unitId;
  final double kcal;
  final double proteinG;
  final double carbG;
  final double fatG;
  final double? fiberG;
  final double? sodiumMg;
  final double? cholesterolMg;

  Map<String, Object?> toJson() => <String, Object?>{
    'label': label,
    'amount': amount,
    'unit': unitId,
    'kcal': kcal,
    'protein_g': proteinG,
    'carb_g': carbG,
    'fat_g': fatG,
    if (fiberG != null) 'fiber_g': fiberG,
    if (sodiumMg != null) 'sodium_mg': sodiumMg,
    if (cholesterolMg != null) 'cholesterol_mg': cholesterolMg,
  };
}

/// One food in a batch, as gathered and as reviewed.
class SeedFood {
  const SeedFood({
    required this.name,
    this.brand,
    this.barcode,
    this.packAmount,
    this.packUnitId,
    this.category,
    this.servings = const <SeedServing>[],
    this.servingsPerPackage,
    this.isDefault = false,
    this.sources = const <String, String>{},
    this.conflicts = const <String>[],
    this.flags = const <String>[],
    this.matchWordings = const <String>[],
    this.decision = RowDecision.pending,
    this.replaces,
  });

  factory SeedFood.fromJson(Map<String, dynamic> json) => SeedFood(
    name: '${json['name'] ?? ''}',
    brand: json['brand'] as String?,
    barcode: json['barcode'] as String?,
    packAmount: (json['pack_amount'] as num?)?.toDouble(),
    packUnitId: json['pack_unit'] as String?,
    category: _categoryFrom(json['category']),
    servings: <SeedServing>[
      for (final dynamic s in (json['servings'] as List<dynamic>? ?? const []))
        SeedServing.fromJson(s as Map<String, dynamic>),
    ],
    servingsPerPackage: (json['servings_per_package'] as num?)?.toDouble(),
    isDefault: json['is_default'] == true,
    sources: <String, String>{
      for (final MapEntry<String, dynamic> e
          in (json['sources'] as Map<String, dynamic>? ?? const {}).entries)
        e.key: '${e.value}',
    },
    conflicts: <String>[
      for (final dynamic c in (json['conflicts'] as List<dynamic>? ?? const []))
        '$c',
    ],
    flags: <String>[
      for (final dynamic f in (json['flags'] as List<dynamic>? ?? const []))
        '$f',
    ],
    matchWordings: <String>[
      for (final dynamic w
          in (json['match_wordings'] as List<dynamic>? ?? const []))
        '$w',
    ],
    decision: _decisionFrom(json['decision']),
    replaces: json['replaces'] as String?,
  );

  static PackCategory? _categoryFrom(Object? raw) {
    for (final PackCategory c in PackCategory.values) {
      if (c.name == '$raw') return c;
    }
    return null;
  }

  final String name;
  final String? brand;
  final String? barcode;
  final double? packAmount;
  final String? packUnitId;
  final PackCategory? category;
  final List<SeedServing> servings;
  final double? servingsPerPackage;
  final bool isDefault;

  /// Where each field's value came from, field name to a short citation.
  final Map<String, String> sources;

  /// Fields where the sources disagreed. Never resolved silently.
  final List<String> conflicts;

  /// Anything else a human has to look at before this is written.
  final List<String> flags;

  /// Wordings to remember in `ingredient_match`, only once approved.
  final List<String> matchWordings;

  final RowDecision decision;

  /// An existing food this row replaces one-for-one, when you approved that.
  final String? replaces;

  String get display => brand == null ? name : '$brand $name';

  /// Everything standing between this row and being written.
  ///
  /// Returned as reasons rather than a bool so the review file can say what
  /// is wrong instead of only that something is.
  List<String> blockers() => <String>[
    if (decision == RowDecision.pending) 'not reviewed yet',
    if (name.trim().isEmpty) 'no name',
    if (category == null) 'no pack category — the US convention is unclear',
    if (servings.isEmpty) 'no serving rows',
    for (final String c in conflicts) 'sources disagree on $c',
    for (final String f in flags) f,
  ];

  bool get isWritable => decision == RowDecision.approved && blockers().isEmpty;

  Map<String, Object?> toJson() => <String, Object?>{
    'name': name,
    if (brand != null) 'brand': brand,
    if (barcode != null) 'barcode': barcode,
    if (packAmount != null) 'pack_amount': packAmount,
    if (packUnitId != null) 'pack_unit': packUnitId,
    if (category != null) 'category': category!.name,
    'servings': <Map<String, Object?>>[
      for (final SeedServing s in servings) s.toJson(),
    ],
    if (servingsPerPackage != null) 'servings_per_package': servingsPerPackage,
    'is_default': isDefault,
    if (sources.isNotEmpty) 'sources': sources,
    if (conflicts.isNotEmpty) 'conflicts': conflicts,
    if (flags.isNotEmpty) 'flags': flags,
    if (matchWordings.isNotEmpty) 'match_wordings': matchWordings,
    'decision': decision.name,
    if (replaces != null) 'replaces': replaces,
  };
}

/// A batch file: the single source of truth for a seeding run.
class SeedBatch {
  const SeedBatch({required this.name, required this.foods});

  factory SeedBatch.fromJson(Map<String, dynamic> json) => SeedBatch(
    name: '${json['batch'] ?? 'unnamed'}',
    foods: <SeedFood>[
      for (final dynamic f in (json['foods'] as List<dynamic>? ?? const []))
        SeedFood.fromJson(f as Map<String, dynamic>),
    ],
  );

  static SeedBatch read(String path) {
    final File file = File(path);
    if (!file.existsSync()) throw SeedBatchError('$path does not exist');
    try {
      return SeedBatch.fromJson(
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
      );
    } on SeedBatchError {
      rethrow;
    } on Object catch (error) {
      throw SeedBatchError('$path is not a readable batch: $error');
    }
  }

  final String name;
  final List<SeedFood> foods;

  List<SeedFood> get writable =>
      foods.where((SeedFood f) => f.isWritable).toList();
  List<SeedFood> get held => foods
      .where(
        (SeedFood f) => f.decision != RowDecision.rejected && !f.isWritable,
      )
      .toList();

  Map<String, Object?> toJson() => <String, Object?>{
    'batch': name,
    'foods': <Map<String, Object?>>[for (final SeedFood f in foods) f.toJson()],
  };

  /// A hash of what would be written, ignoring review bookkeeping.
  ///
  /// This is what ties a production run to a dev pass: the marker records
  /// this value, so editing a macro after passing on dev invalidates the
  /// pass, while merely re-reading the file does not.
  String contentHash() {
    final List<Object?> payload = <Object?>[
      for (final SeedFood f in writable)
        <Object?>[
          f.name,
          f.brand,
          f.barcode,
          f.packAmount,
          f.packUnitId,
          f.category?.name,
          f.servingsPerPackage,
          f.isDefault,
          <Object?>[for (final SeedServing s in f.servings) s.toJson()],
        ],
    ];
    return sha256.convert(utf8.encode(jsonEncode(payload))).toString();
  }
}

class SeedBatchError implements Exception {
  const SeedBatchError(this.message);
  final String message;
  @override
  String toString() => message;
}
