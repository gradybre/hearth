import '../../domain/models/food.dart';

/// How "which majors were stated" is stored, and why it is a string.
///
/// A comma-separated list of names, not a bitmask: a bitmask is smaller and
/// unreadable, and the one thing this field must never do is become
/// mysterious. Somebody reading a row in psql three years from now has to be
/// able to tell what it claims.
///
/// **Null round-trips as null**, and that is the contract (spec §4, Phase 2a
/// contract 3). Null means no record was kept, read as all four stated. The
/// empty string is a *different* thing — a row that genuinely states none of
/// them — and the two must never collapse into each other, which is why this
/// is not `(set ?? {}).join(',')`.
String? encodeStatedNutrients(Set<StatedNutrient>? stated) {
  if (stated == null) return null;
  // Written in the enum's own order so two equal sets never produce two
  // different strings, which would make a value look changed when nothing
  // had changed and send a pointless row up the outbox.
  return <String>[
    for (final StatedNutrient nutrient in StatedNutrient.values)
      if (stated.contains(nutrient)) nutrient.name,
  ].join(',');
}

/// The other direction, forgiving of anything a future build writes.
///
/// An unrecognised name is skipped rather than failing the read: this is a
/// device that has met data from a newer build, and refusing the whole row
/// would hide a food rather than one claim about it. A null stays null, so a
/// row from before the contract keeps its reading.
Set<StatedNutrient>? decodeStatedNutrients(String? raw) {
  if (raw == null) return null;
  final Set<StatedNutrient> stated = <StatedNutrient>{};
  for (final String part in raw.split(',')) {
    final StatedNutrient? nutrient = StatedNutrient.byName(part.trim());
    if (nutrient != null) stated.add(nutrient);
  }
  return stated;
}
