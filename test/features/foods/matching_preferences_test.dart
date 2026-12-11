import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/auth/local_auth_gateway.dart';
import 'package:hearth/data/local/food_store.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/data/local/ingredient_match_store.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

/// What the household has decided about matching, in one place (S24; spec
/// §5.3; review F05, F17, Q2).
///
/// Remembering became an opt-in tick in Phase 1, and an opt-in is a promise
/// that there is somewhere to go and undo it. Before this screen there was
/// not: the only route to undoing a remembered wording was to match the line
/// to something else and hope, and a wording the other phone remembered was
/// invisible here altogether.
void main() {
  Future<HearthDatabase> openPreferences(
    WidgetTester tester, {
    List<Food> foods = const <Food>[],
    double scale = 1.0,
  }) async {
    final HearthDatabase db = await pumpHearthApp(
      tester,
      foods: foods,
      textScale: scale,
    );
    await tester.tap(find.text('Foods').last);
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.byIcon(Icons.more_vert));
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.text('Household preferences'));
    await pumpFrames(tester, frames: 16);
    return db;
  }

  Future<void> remember(HearthDatabase db, String wording, String foodId) =>
      IngredientMatchStore(db).remember(
        householdId: LocalAuthGateway.account.householdId,
        ingredientString: wording,
        foodId: foodId,
        updatedAt: DateTime(2026),
      );

  testWidgets('it says which of the two things each list is', (
    WidgetTester tester,
  ) async {
    // The distinction the screen rests on. Without it the two headings read
    // as the same idea written twice, and nobody can predict which one a
    // recipe line will consult.
    await openPreferences(tester);

    expect(find.text('Household preferences'), findsWidgets);
    expect(find.text('Two different choices'), findsOneWidget);
    expect(find.textContaining('A preferred food is what you buy'), findsOne);
    expect(find.text('Foods you prefer'), findsOneWidget);
    expect(find.text('Remembered wording'), findsOneWidget);
  });

  testWidgets('and which signal wins, and that neither rewrites history', (
    WidgetTester tester,
  ) async {
    await openPreferences(tester);

    // F05's precedence, said where somebody can act on it. Frozen snapshots
    // are CLAUDE.md rule 3, and this is the screen most likely to make
    // somebody wonder.
    expect(
      find.textContaining('Remembered wording wins over a general preference'),
      findsOneWidget,
    );
    expect(
      find.textContaining('will not rewrite saved recipes or past logs'),
      findsOneWidget,
    );
  });

  testWidgets('an empty household is told how either list gets filled', (
    WidgetTester tester,
  ) async {
    // An empty list with no explanation reads as a broken feature.
    await openPreferences(tester);

    expect(
      find.textContaining('Mark a food as one you prefer'),
      findsOneWidget,
    );
    expect(find.textContaining('Remember this choice'), findsOneWidget);
  });

  testWidgets('a preferred food is listed with what it is', (
    WidgetTester tester,
  ) async {
    await openPreferences(
      tester,
      foods: <Food>[
        aFood(
          'Black beans',
          id: 'food-beans',
          brand: 'Everyday Pantry',
          isDefault: true,
          servingOptions: <ServingOption>[
            aServing(
              amount: 100,
              unit: Units.gram,
              macros: const Macros(kcal: 91),
            ),
          ],
        ),
      ],
    );

    expect(find.text('Black beans'), findsOneWidget);
    expect(find.text('Everyday Pantry'), findsOneWidget);
    expect(find.text('Change'), findsOneWidget);
  });

  testWidgets('and several preferred types of one food are one entry', (
    WidgetTester tester,
  ) async {
    // Whole and 2% milk are both things somebody buys, on purpose. Listed
    // flat they read as two competing answers to one question; grouped, they
    // read as what they are — and the screen says what happens to a recipe
    // line that names neither.
    await openPreferences(
      tester,
      foods: <Food>[
        aFood(
          'Whole milk',
          id: 'milk-whole',
          isDefault: true,
          servingOptions: <ServingOption>[
            aServing(
              amount: 100,
              unit: Units.gram,
              macros: const Macros(kcal: 61),
            ),
          ],
        ),
        aFood(
          '2% milk',
          id: 'milk-2',
          isDefault: true,
          servingOptions: <ServingOption>[
            aServing(
              amount: 100,
              unit: Units.gram,
              macros: const Macros(kcal: 50),
            ),
          ],
        ),
      ],
    );

    expect(find.text('Manage'), findsOneWidget);
    expect(find.text('Change'), findsNothing);
    expect(find.textContaining('both preferred'), findsOneWidget);
    expect(find.text('Recipes without a type will ask.'), findsOneWidget);
  });

  testWidgets('a remembered wording can be forgotten, and says so', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await pumpHearthApp(
      tester,
      foods: <Food>[
        aFoodPer100g('Olive oil', id: 'food-oil', kcal: 884, protein: 0),
      ],
    );
    await remember(db, 'evoo', 'food-oil');

    await tester.tap(find.text('Foods').last);
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.byIcon(Icons.more_vert));
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.text('Household preferences'));
    await pumpFrames(tester, frames: 20);

    expect(find.text('"evoo"'), findsOneWidget);
    expect(find.text('Olive oil'), findsOneWidget);

    await tester.tap(find.byKey(const Key('forget-evoo')));
    // The forget is a transaction and the list is rebuilt from a fresh read
    // of the table, so the row leaves two frames after the tap rather than
    // during it.
    await tester.pumpAndSettle();
    await pumpFrames(tester, frames: 20);

    // Gone from the screen and gone from the table: a rule that still exists
    // after being forgotten is the defect this screen was built against.
    expect(find.text('"evoo"'), findsNothing);
    expect(
      await IngredientMatchStore(db)
          .allFor(LocalAuthGateway.account.householdId),
      isEmpty,
    );
  });

  testWidgets('a wording whose food is gone says so rather than vanishing', (
    WidgetTester tester,
  ) async {
    // The other phone deleted the food — which in Hearth is a soft delete
    // (CLAUDE.md rule 3), so the row is still there and the foreign key
    // still holds, but the library no longer offers it. The rule is still a
    // rule, and it is still answering recipe lines with nothing, so it is
    // shown with the same Forget beside it.
    final HearthDatabase db = await pumpHearthApp(tester);
    await FoodStore(db).upsert(
      aFoodPer100g('Olive oil', id: 'food-that-left', kcal: 884),
      updatedAt: DateTime(2026),
    );
    await remember(db, 'evoo', 'food-that-left');

    await tester.tap(find.text('Foods').last);
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.byIcon(Icons.more_vert));
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.text('Household preferences'));
    await pumpFrames(tester, frames: 20);

    expect(find.text('"evoo"'), findsOneWidget);
    expect(
      find.textContaining('no longer here'),
      findsOneWidget,
      reason: 'a rule pointing at nothing is still a rule',
    );
    expect(find.byKey(const Key('forget-evoo')), findsOneWidget);
  });
}
