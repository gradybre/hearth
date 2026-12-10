import 'package:hearth/domain/text/list_prose.dart';
import 'package:test/test.dart';

void main() {
  group('joinWithAnd', () {
    test('one name is itself', () {
      expect(joinWithAnd(<String>['USDA']), 'USDA');
    });

    test('two names are joined with "and", not a comma', () {
      expect(
        joinWithAnd(<String>['USDA', 'Open Food Facts']),
        'USDA and Open Food Facts',
      );
    });

    test('three or more take commas and a final "and"', () {
      expect(joinWithAnd(<String>['A', 'B', 'C']), 'A, B and C');
    });

    test('nothing named is an empty string, not the word "none"', () {
      // The caller supplies its own fallback phrase, because what to say
      // depends on the sentence it sits in.
      expect(joinWithAnd(const <String>[]), '');
    });
  });
}
