import 'package:hearth/features/foods/food_draft.dart';
import 'package:test/test.dart';

/// A serving row somebody typed into is never quietly discarded (review F02).
///
/// `usableServings` filtered on `isUsable` — a positive, readable amount —
/// and that was the only gate between the editor and `toFood`. So a second
/// serving with macros in it and no amount, or with "abc" where the amount
/// should be, was simply not among the rows that got written. No error, no
/// warning, and the row still sitting on screen when the editor closed. Work
/// that looked saved and was not.
///
/// The row nobody touched is a different thing and is still dropped without
/// comment — that is what makes an "Add" button bearable.
void main() {
  FoodDraft draftWith(List<ServingDraft> servings) =>
      FoodDraft.blank().copyWith(name: 'Black beans', servings: servings);

  ServingDraft usable() =>
      const ServingDraft(amount: '100', unitId: 'g', kcal: '91', id: 's-1');

  group('a row that was touched', () {
    test('with macros but no amount stops the save and says why', () {
      final FoodDraft draft = draftWith(<ServingDraft>[
        usable(),
        const ServingDraft(kcal: '120', id: 's-2'),
      ]);

      expect(draft.isValid, isFalse);
      expect(draft.servingProblems, hasLength(1));
      expect(draft.servingProblems.single.servingId, 's-2');
      expect(draft.servingProblems.single.field, ServingField.amount);
      expect(
        draft.servingProblems.single.message,
        'Enter a serving amount, such as 1 or 100.',
      );
    });

    test('with an unreadable amount is named as unreadable', () {
      final FoodDraft draft = draftWith(<ServingDraft>[
        usable(),
        const ServingDraft(amount: 'abc', kcal: '120', id: 's-2'),
      ]);

      expect(draft.isValid, isFalse);
      expect(
        draft.servingProblems.single.message,
        'The serving amount is not a number Hearth can read.',
      );
    });

    test('with a zero amount is told it has to be more than zero', () {
      final FoodDraft draft = draftWith(<ServingDraft>[
        usable(),
        const ServingDraft(amount: '0', kcal: '120', id: 's-2'),
      ]);

      expect(
        draft.servingProblems.single.message,
        'A serving amount has to be more than zero.',
      );
    });

    test('with a negative amount, likewise', () {
      final FoodDraft draft = draftWith(<ServingDraft>[
        usable(),
        const ServingDraft(amount: '-2', kcal: '120', id: 's-2'),
      ]);

      expect(draft.servingProblems, hasLength(1));
      expect(draft.servingProblems.single.field, ServingField.amount);
    });

    test('by one minor nutrient alone still counts as touched', () {
      // `isBlank` ignores the minor three, so a row holding only "0 mg
      // sodium" looked blank — and a stated zero is an answer.
      final FoodDraft draft = draftWith(<ServingDraft>[
        usable(),
        const ServingDraft(sodium: '0', id: 's-2'),
      ]);

      expect(draft.servingProblems, hasLength(1));
    });

    test('several bad rows are each reported, in order', () {
      final FoodDraft draft = draftWith(<ServingDraft>[
        usable(),
        const ServingDraft(kcal: '120', id: 's-2'),
        const ServingDraft(amount: 'abc', id: 's-3'),
      ]);

      expect(
        draft.servingProblems.map((ServingProblem p) => p.servingId),
        <String>['s-2', 's-3'],
      );
    });
  });

  group('a row that was not touched', () {
    test('is dropped without comment, as it always was', () {
      final FoodDraft draft = draftWith(<ServingDraft>[
        usable(),
        const ServingDraft(id: 's-2'),
      ]);

      expect(draft.servingProblems, isEmpty);
      expect(draft.isValid, isTrue);
      expect(draft.usableServings, hasLength(1));
    });

    test("and so is Hearth's own opening row", () {
      // `FoodDraft.blank` opens with 100 g and nothing else. Saving a food
      // whose real serving was typed into a second row must not complain
      // about the first.
      final FoodDraft draft = FoodDraft.blank().copyWith(name: 'Black beans');
      final ServingDraft starter = draft.servings.single;

      expect(starter.isUntouchedStarter, isTrue);
      expect(starter.isTouched, isFalse);
      expect(
        draft
            .copyWith(servings: <ServingDraft>[starter, usable()])
            .servingProblems,
        isEmpty,
      );
    });
  });

  group('what still holds', () {
    test('a usable row saves, and the amount is kept', () {
      final FoodDraft draft = draftWith(<ServingDraft>[usable()]);

      expect(draft.isValid, isTrue);
      expect(
        draft.toFood(idFactory: () => 'food-1').servingOptions,
        hasLength(1),
      );
    });

    test('no usable row at all is still the list-level message', () {
      final FoodDraft draft = draftWith(<ServingDraft>[
        const ServingDraft(id: 's-1'),
      ]);

      expect(draft.servingsError, 'Add at least one serving size.');
    });

    test('an unreadable macro on a usable row is still named', () {
      final FoodDraft draft = draftWith(<ServingDraft>[
        const ServingDraft(amount: '100', kcal: 'abc', id: 's-1'),
      ]);

      expect(draft.macrosError, contains('kcal'));
    });
  });
}
