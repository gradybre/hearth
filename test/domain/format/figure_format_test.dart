import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/format/figure_format.dart';

void main() {
  group('groupedFigure', () {
    test('leaves anything under a thousand alone', () {
      expect(groupedFigure(0), '0');
      expect(groupedFigure(7), '7');
      expect(groupedFigure(999), '999');
    });

    test('groups at every thousand', () {
      expect(groupedFigure(1000), '1,000');
      expect(groupedFigure(1350), '1,350');
      expect(groupedFigure(2200), '2,200');
      expect(groupedFigure(12345), '12,345');
      expect(groupedFigure(123456), '123,456');
      expect(groupedFigure(1234567), '1,234,567');
    });

    test('never opens with a separator', () {
      // The off-by-one this guards: grouping "before every third digit
      // from the end" puts a comma in front of a figure whose length is
      // itself a multiple of three.
      for (final int value in <int>[100, 1000, 100000, 1000000]) {
        expect(groupedFigure(value).startsWith(','), isFalse);
      }
    });

    test('keeps the sign outside the digits', () {
      // Over-target remainders are taken as absolutes before they reach a
      // screen, but nothing in the signature says so.
      expect(groupedFigure(-1350), '-1,350');
      expect(groupedFigure(-42), '-42');
    });
  });
}
