import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/local/food_store.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/package_nutrition.dart';
import 'package:hearth/features/foods/food_draft.dart';

import '../../support/app_harness.dart';
import 'editor_navigation.dart';

/// A box of six pots, entered through the editor (S35, F10).
///
/// Before this there was one package question — a weighed package against a
/// volume serving — and a multipack had no way through it at all: the
/// package-amount field refused a count, and the nutrition dropdown offered
/// volume rows a yoghurt pot does not have. The screen is separate because
/// the question is: a pack holds six *of something*, and the something is
/// the thing anybody eats.
void main() {
  Future<void> openNewFood(WidgetTester tester) async {
    await tester.tap(find.text('Foods').last);
    await pumpFrames(tester);
    await tester.tap(find.text('Add food'));
    await pumpFrames(tester);
    await tester.tap(find.text('Enter it by hand'));
    await pumpFrames(tester, frames: 8);
  }

  Future<void> tapVisible(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await pumpFrames(tester, frames: 4);
    await tester.tap(target);
    await pumpFrames(tester, frames: 8);
  }

  Future<void> enterLabelled(
    WidgetTester tester,
    String label,
    String text,
  ) async {
    await tester.ensureVisible(find.text(label).first);
    await pumpFrames(tester, frames: 4);
    final Finder column = find
        .ancestor(of: find.text(label), matching: find.byType(Column))
        .first;
    await tester.enterText(
      find.descendant(of: column, matching: find.byType(TextField)).first,
      text,
    );
    await pumpFrames(tester);
  }

  /// A yoghurt with one 170 g pot entered, standing on S07 with the
  /// multipack relationship chosen.
  Future<HearthDatabase> aYoghurt(WidgetTester tester) async {
    final HearthDatabase db = await pumpHearthApp(tester);
    await openNewFood(tester);
    await enterLabelled(tester, 'Name', 'Greek yoghurt');
    await pumpFrames(tester, frames: 4);
    await enterLabelled(tester, 'Amount', '170');
    await pumpFrames(tester);
    await enterLabelled(tester, 'kcal', '100');
    await openServingAndPackage(tester);
    await tapVisible(tester, find.byKey(const Key('package-equivalence')));
    await tapVisible(tester, find.textContaining('A multipack').last);
    return db;
  }

  Future<void> openMultipack(WidgetTester tester) =>
      tapVisible(tester, find.byKey(const Key('open-multipack')));

  testWidgets('the pack question is asked separately from the container', (
    WidgetTester tester,
  ) async {
    await aYoghurt(tester);
    await openMultipack(tester);

    expect(find.text('Set up a multipack'), findsOneWidget);
    expect(find.text('One inner container'), findsOneWidget);
    expect(find.text('One outer package'), findsOneWidget);
    // The one serving there is, picked already: a dropdown with one item in
    // it is not a question.
    expect(find.text('Which serving is one container'), findsNothing);
    expect(find.text('170 g'), findsWidgets);
  });

  testWidgets('both figures are stated, each with its own basis', (
    WidgetTester tester,
  ) async {
    await aYoghurt(tester);
    await openMultipack(tester);
    await enterLabelled(tester, 'Contains', '6');

    expect(find.byKey(const Key('multipack-preview')), findsOneWidget);
    expect(find.text('1 pack = 6 × 170 g'), findsOneWidget);
    // A pot and a whole pack are different portions, and the screen says
    // both rather than one number that could be read as either.
    expect(find.text('per 170 g'), findsOneWidget);
    expect(find.textContaining('per whole pack'), findsOneWidget);
    expect(find.text('100'), findsWidgets);
    expect(find.text('600'), findsWidgets);
  });

  testWidgets('and it says so in as many words', (WidgetTester tester) async {
    await aYoghurt(tester);
    await openMultipack(tester);
    expect(
      find.textContaining('separate portions'),
      findsOneWidget,
      reason: 'the review: never call six pots one ordinary portion',
    );
  });

  testWidgets('an incomplete pack cannot be used', (WidgetTester tester) async {
    await aYoghurt(tester);
    await openMultipack(tester);

    final Finder use = find.byKey(const Key('multipack-use'));
    expect(tester.widget<FilledButton>(use).onPressed, isNull);
    expect(find.textContaining('to use them'), findsOneWidget);

    await enterLabelled(tester, 'Contains', '6');
    expect(tester.widget<FilledButton>(use).onPressed, isNotNull);
  });

  testWidgets('using the portions confirms the relationship and saves it', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await aYoghurt(tester);
    await openMultipack(tester);
    await enterLabelled(tester, 'Contains', '6');
    await tapVisible(tester, find.byKey(const Key('multipack-use')));
    // Both screens' footers read "Use these portions", so the pop has to
    // finish before anything looks for one of them.
    await pumpFrames(tester, frames: 20);
    // Back on S07, which now says what the pack holds.
    expect(find.text('Serving sizes'), findsOneWidget);

    await useThesePortions(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await pumpFrames(tester, frames: 20);

    final List<FoodRow> rows = await db.select(db.foods).get();
    expect(rows, hasLength(1));
    final Food saved = (await FoodStore(db).byId(rows.single.id))!;
    final PackageNutrition? relation = saved.packageNutrition;
    expect(relation?.isValid, isTrue);
    expect(relation?.relation, PackageEquivalence.multipack);
    expect(relation?.version, 2);
    expect(saved.servingsPerActivePackage, 6);
    // A pot is still a pot: the inner row is untouched, which is what keeps
    // six pots from being one ordinary portion.
    expect(saved.defaultServing?.amount.canonicalAmount, 170);
    expect(saved.defaultServing?.macros.kcal, 100);
    // And no invented density: a counted pack of weighed pots says nothing
    // about millilitres.
    expect(saved.effectiveGramsPerMillilitre, isNull);
  });

  testWidgets('a pack size left over from another shape says so', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(tester);
    await openNewFood(tester);
    await enterLabelled(tester, 'Name', 'Oat bars');
    await pumpFrames(tester, frames: 4);
    await enterLabelled(tester, 'Amount', '45');
    await pumpFrames(tester, frames: 4);
    await openServingAndPackage(tester);
    // A weighed package, entered first, then the relationship changed under
    // it. The leftover ounces are not a count, and the screen says which
    // field is wrong rather than leaving Save to refuse later.
    await enterLabelled(tester, 'Package amount', '10 oz');
    await enterLabelled(tester, 'Servings per package', '6');
    await tapVisible(tester, find.byKey(const Key('package-equivalence')));
    await tapVisible(tester, find.textContaining('A multipack').last);

    expect(find.textContaining('needs a count'), findsOneWidget);
    expect(find.text('Remove package/nutrition link'), findsOneWidget);
  });

  testWidgets('a saved multipack reopens as a multipack', (
    WidgetTester tester,
  ) async {
    // Seeded rather than created here: the harness hands the library list a
    // fixed stream, so a food created through the editor is in the database
    // and not in the list. What this is about is the way back *in*.
    final Food saved = const FoodDraft(
      name: 'Greek yoghurt',
      packSize: '6 pieces',
      servingsPerPackage: '6',
      packageServingId: 'pot',
      packageEquivalence: PackageEquivalence.multipack,
      servings: <ServingDraft>[
        ServingDraft(id: 'pot', amount: '170', unitId: 'g', kcal: '100'),
      ],
    ).confirmPackageNutrition().toFood(idFactory: () => 'f-yoghurt');
    expect(saved.packageNutrition?.relation, PackageEquivalence.multipack);

    await pumpHearthApp(tester, foods: <Food>[saved]);
    await tester.tap(find.text('Foods').last);
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.text('Greek yoghurt').first);
    await pumpFrames(tester, frames: 12);
    // The library opens the editor straight away for a food you own.
    await openServingAndPackage(tester);

    // Reopened as what it is, offering to edit rather than to set up.
    expect(find.text('Edit the multipack'), findsOneWidget);
    await openMultipack(tester);
    expect(find.text('1 pack = 6 × 170 g'), findsOneWidget);
    expect(find.textContaining('per whole pack'), findsOneWidget);
  });
}
