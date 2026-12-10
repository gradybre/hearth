import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/features/foods/food_draft.dart';
import 'package:hearth/features/foods/package_review_screen.dart';

/// When the package and the serving describe different food (S09, R9).
///
/// A panel that says "drained" against a net weight that includes the
/// packing liquid is not an unconfirmed relationship. It is two claims about
/// different things, and confirming it would write a figure wrong by however
/// much liquid was in the can.
void main() {
  FoodDraft conflicted() => const FoodDraft(
    name: 'Black beans',
    packSize: '14.5 oz',
    servingsPerPackage: '3.5',
    packageServingId: 's1',
    packageReviewNotes: <String>[
      'The label serving is drained; this needs manual confirmation.',
    ],
    servings: <ServingDraft>[
      ServingDraft(
        id: 's1',
        amount: '0.5',
        unitId: 'cup',
        kcal: '110',
        protein: '7',
        carbs: '20',
        fat: '0.5',
      ),
    ],
  );

  test('a basis warning is a conflict, not a pending confirmation', () {
    final FoodDraft draft = conflicted();

    // The distinction the screen turns on: there is nothing here to confirm.
    expect(draft.packageNutritionNeedsConfirmation, isFalse);
    expect(draft.packageNutritionError, isNotNull);
    expect(PackageReviewScreen(draft: draft).conflicts, isTrue);
  });

  test('acknowledging the preparation makes it confirmable again', () {
    // Somebody saying the two really do describe the same state is the one
    // thing that can resolve this, and R9 is that it has to be said rather
    // than inferred.
    final FoodDraft draft = conflicted().copyWith(
      packageBasisAcknowledged: true,
    );

    expect(draft.packageNutritionError, isNull);
    expect(PackageReviewScreen(draft: draft).conflicts, isFalse);
  });

  test('an ordinary unconfirmed relationship is not a conflict', () {
    final FoodDraft draft = conflicted().copyWith(
      packageReviewNotes: const <String>[],
    );

    expect(draft.packageNutritionError, isNull);
    expect(PackageReviewScreen(draft: draft).conflicts, isFalse);
    expect(draft.packageNutritionNeedsConfirmation, isTrue);
  });
}
