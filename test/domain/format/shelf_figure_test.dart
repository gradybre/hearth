import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/format/quantity_format.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

/// Review N16: a shopping row read "3.53 lb" and "8.01 oz". Both exact,
/// both two decimals of a figure nobody can weigh out, and the hundredths
/// come from the conversion rather than from anything a recipe asked for.
void main() {
  String shelf(double amount, Unit unit) =>
      QuantityFormat.forShelf(Quantity.of(amount, unit));

  test('conversion noise goes, so eight ounces reads as eight ounces', () {
    expect(shelf(227, Units.gram), '8 oz');
  });

  test('a real fraction of a pound survives as a tenth', () {
    expect(shelf(1600, Units.gram), '3.5 lb');
  });

  test('and so does a near-miss below the whole number', () {
    expect(shelf(450.5, Units.gram), '15.9 oz');
  });

  test('a figure that was already shelf-ready is untouched', () {
    expect(
      shelf(1000, Units.gram),
      QuantityFormat.format(Quantity.of(1000, Units.gram)),
    );
    expect(shelf(2, Units.pound), '2 lb');
  });

  test('counts and volumes are not weights and are left alone', () {
    expect(
      shelf(3, Units.can),
      QuantityFormat.format(Quantity.of(3, Units.can)),
    );
    expect(
      shelf(1.5, Units.cup),
      QuantityFormat.format(Quantity.of(1.5, Units.cup)),
    );
  });

  test('zero and a hair above it do not become a bare zero', () {
    expect(
      shelf(0, Units.gram),
      QuantityFormat.format(Quantity.of(0, Units.gram)),
    );
    // A hundredth of an ounce of something is still some of it, and the
    // rounding would have reported the opposite of the truth. The exact
    // figure stands rather than a bare zero.
    expect(shelf(0.3, Units.gram), isNot(startsWith('0 ')));
    expect(
      shelf(0.3, Units.gram),
      QuantityFormat.format(Quantity.of(0.3, Units.gram)),
    );
  });

  test('a package weight keeps every decimal it was printed with', () {
    // The other case, and the reason this is a separate function: a
    // 14.5-ounce can is not a 15-ounce can, whatever the arithmetic says.
    expect(
      QuantityFormat.formatAsAuthored(Quantity.of(14.5, Units.ounce)),
      '14.5 oz',
    );
  });

  test('and it spells a big number the way the rest of the app does', () {
    // No thousands separator, because `format` has none: two spellings of
    // the same shelf is worse than neither.
    expect(shelf(1000, Units.pound), '1000 lb');
    expect(shelf(453600, Units.gram), '1000 lb');
  });
}
