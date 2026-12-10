/// Joins names the way a sentence does: "A", "A and B", "A, B and C".
///
/// Shared rather than written twice. Two screens report the sources that
/// could not be reached, and a list that reads "USDA, Open Food Facts" in one
/// place and "USDA and Open Food Facts" in the other is the kind of seam a
/// reader notices without being able to say why.
///
/// Returns an empty string for an empty list; a caller that needs a fallback
/// phrase supplies its own, because what to say when nothing is named depends
/// on the sentence it sits in.
String joinWithAnd(List<String> names) => switch (names.length) {
  0 => '',
  1 => names.single,
  _ => '${names.take(names.length - 1).join(', ')} and ${names.last}',
};
