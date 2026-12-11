import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/domain/models/food.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

/// Remembering a wording is a separate, explicit decision (spec §5.3,
/// review §6).
///
/// The two screens disagreed. Bulk review asked — an unchecked box per group,
/// reading "Remember 'x' for the household". The single picker did not ask at
/// all: `_applyMatch` wrote the remembered row on every successful pick, and
/// the `rememberOnChoose` flag that looked like it governed this gated
/// nothing but one sentence of copy.
///
/// So matching one awkward line made that correction the household's standing
/// rule for the wording, silently, and the only route to undoing it was a
/// screen that did not exist yet. Now the pick and the rule are two acts, and
/// the second one has a box.
void main() {
  Future<HearthDatabase> openPickerFor(
    WidgetTester tester, {
    required String line,
    required String name,
    List<Food> foods = const <Food>[],
  }) async {
    final HearthDatabase db = await pumpHearthApp(tester, foods: foods);
    await addRecipeVia(tester, 'Write or paste a recipe');
    await pumpFrames(tester);
    await tester.enterText(
      find.byWidgetPredicate(
        (Widget w) =>
            w is TextField &&
            (w.decoration?.hintText ?? '').startsWith('2 tbsp olive oil'),
      ),
      line,
    );
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.text(name));
    await pumpFrames(tester);
    return db;
  }

  List<Food> beans() => <Food>[
    aFoodPer100g('Black beans', id: 'food-beans', kcal: 91, protein: 6),
  ];

  Future<List<IngredientMatchRow>> remembered(HearthDatabase db) =>
      db.select(db.ingredientMatches).get();

  testWidgets('the box is there, and it starts off', (
    WidgetTester tester,
  ) async {
    await openPickerFor(
      tester,
      line: '100 g black beans',
      name: 'black beans',
      foods: beans(),
    );

    final Finder box = find.byKey(const Key('picker-remember'));
    expect(box, findsOneWidget);
    expect(tester.widget<CheckboxListTile>(box).value, isFalse);
    expect(find.text('Remember this choice for "black beans"'), findsOneWidget);
    // And it says what remembering costs: the household shares it, and
    // nothing already written changes (S16, F17).
    expect(find.textContaining('Shared with your household'), findsOneWidget);
    expect(
      find.textContaining('Existing recipes stay as they are'),
      findsOneWidget,
    );
  });

  testWidgets('picking without ticking fixes this recipe and nothing else', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await openPickerFor(
      tester,
      line: '100 g black beans',
      name: 'black beans',
      foods: beans(),
    );

    await tester.tap(find.byKey(const Key('picker-option-food-beans')));
    await pumpFrames(tester, frames: 20);

    // The line took the food — the sheet is gone.
    expect(find.byKey(const Key('picker-remember')), findsNothing);
    // And the household was told nothing.
    expect(await remembered(db), isEmpty);
  });

  testWidgets('ticking it first tells the household', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await openPickerFor(
      tester,
      line: '100 g black beans',
      name: 'black beans',
      foods: beans(),
    );

    await tester.tap(find.byKey(const Key('picker-remember')));
    await pumpFrames(tester);
    await tester.tap(find.byKey(const Key('picker-option-food-beans')));
    await pumpFrames(tester, frames: 20);

    final List<IngredientMatchRow> rows = await remembered(db);
    expect(rows, hasLength(1));
    expect(rows.single.ingredientString, 'black beans');
    expect(rows.single.foodId, 'food-beans');
  });

  testWidgets('the tick does not survive into the next line', (
    WidgetTester tester,
  ) async {
    // A sticky tick would be worse than an automatic one: it would look like
    // a choice and behave like a setting, and one awkward correction would go
    // on being broadcast for every line after it.
    await openPickerFor(
      tester,
      line: '100 g black beans\n2 tbsp olive oil',
      name: 'black beans',
      foods: beans(),
    );

    await tester.tap(find.byKey(const Key('picker-remember')));
    await pumpFrames(tester);
    await tester.tap(find.byKey(const Key('picker-option-food-beans')));
    await pumpFrames(tester, frames: 20);

    // The editor leads with the essentials now (S14), so the second line
    // may be below the fold by the time the sheet has closed.
    if (find.text('olive oil').evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        find.text('olive oil'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(find.text('olive oil'));
    await pumpFrames(tester);
    await tester.tap(find.text('olive oil'));
    await pumpFrames(tester, frames: 12);

    expect(
      tester
          .widget<CheckboxListTile>(find.byKey(const Key('picker-remember')))
          .value,
      isFalse,
    );
  });

  testWidgets('removing from this recipe leaves the household rule', (
    WidgetTester tester,
  ) async {
    // It used to forget without being asked, on the reasoning that there was
    // no other way to be rid of a bad rule from here. `/food/preferences`
    // lists every remembered wording with its own Forget now, so deleting a
    // shared rule as a side effect of editing one recipe is the silent
    // widening §5.3 exists to prevent (review N20).
    //
    // The narrow act happens; the wide one is offered beside it.
    final HearthDatabase db = await openPickerFor(
      tester,
      line: '100 g black beans',
      name: 'black beans',
      foods: beans(),
    );

    await tester.tap(find.byKey(const Key('picker-remember')));
    await pumpFrames(tester);
    await tester.tap(find.byKey(const Key('picker-option-food-beans')));
    await pumpFrames(tester, frames: 20);
    expect(await remembered(db), hasLength(1));

    // The matched row prints the food's own name, so that is what reopens
    // the sheet on it.
    await tester.tap(find.text('Black beans'));
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.text('Remove from this recipe'));
    await pumpFrames(tester, frames: 20);

    expect(
      (await remembered(db)).where((IngredientMatchRow r) => r.foodId != null),
      hasLength(1),
      reason: 'the household did not ask for its rule to be deleted',
    );
    expect(find.text('Forget it'), findsOneWidget);
    expect(
      find.textContaining('may fill in again'),
      findsOneWidget,
      reason:
          'the rule will re-apply next time the recipe is opened, and that '
          'should be heard rather than discovered',
    );
  });

  testWidgets('and Forget it takes the household rule away too', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await openPickerFor(
      tester,
      line: '100 g black beans',
      name: 'black beans',
      foods: beans(),
    );

    await tester.tap(find.byKey(const Key('picker-remember')));
    await pumpFrames(tester);
    await tester.tap(find.byKey(const Key('picker-option-food-beans')));
    await pumpFrames(tester, frames: 20);
    expect(await remembered(db), hasLength(1));

    await tester.tap(find.text('Black beans'));
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.text('Remove from this recipe'));
    await pumpFrames(tester, frames: 20);
    await tester.tap(find.text('Forget it'));
    await pumpFrames(tester, frames: 20);

    final List<IngredientMatchRow> rows = await remembered(db);
    expect(rows.where((IngredientMatchRow r) => r.foodId != null), isEmpty);
  });
}
