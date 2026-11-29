/// Whole figures, grouped the way a kitchen reads them.
///
/// A calorie target is four digits more often than not, and "2200" is a
/// string of digits where "2,200" is a number. Board A2 writes the day's
/// figures with the separator, and the readouts of one day have to agree
/// with each other — a headline saying "1,350 kcal" over a line saying
/// "1350 of 2200" is two renderings of one fact.
///
/// A single meal's calories are left ungrouped: they are three digits
/// nearly always, and a comma there would be punctuation looking for a
/// number to need it.
///
/// US grouping, because Hearth is a US household app and the spec's own
/// examples are written that way (§5.6). No decimals: everything that
/// reaches this is already rounded for display.
library;

/// `1350` → `1,350`. Negatives keep their sign: `-1350` → `-1,350`.
String groupedFigure(int value) {
  final bool negative = value < 0;
  final String digits = value.abs().toString();
  final StringBuffer out = StringBuffer();
  for (int i = 0; i < digits.length; i++) {
    // A separator before every digit whose distance from the end is a
    // multiple of three, except at the very start — otherwise ",350".
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return negative ? '-$out' : out.toString();
}
