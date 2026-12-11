import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/local/food_store.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/domain/models/food.dart';

import '../../support/app_harness.dart';
import 'editor_navigation.dart';

/// What Save does about an unconfirmed package relationship (S34, F01).
///
/// It used to refuse: set `_showErrors`, and leave the explanation somewhere
/// below the viewport on a form long enough that nobody would find it. That
/// was the review's first finding. Save asks the question now, and both of
/// the answers save — confirming is still an explicit act, and so is
/// declining.
void main() {
  Future<void> openNewFood(WidgetTester tester) async {
    await tester.tap(find.text('Foods').last);
    await pumpFrames(tester);
    await tester.tap(find.text('Add food'));
    await pumpFrames(tester);
    await tester.tap(find.text('Enter it by hand'));
    await pumpFrames(tester, frames: 8);
  }

  /// Taps something after scrolling it into view and letting the scroll
  /// land. A tap in the same frame as the scroll goes to where the widget
  /// used to be.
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

  /// A cheese with a cup serving and a complete, unconfirmed package entry.
  Future<HearthDatabase> fillUnconfirmedPackage(WidgetTester tester) async {
    final HearthDatabase db = await pumpHearthApp(tester);
    await openNewFood(tester);

    await tester.enterText(find.byType(TextField).first, 'Shredded cheddar');
    await pumpFrames(tester);
    await enterLabelled(tester, 'Amount', '1');
    await enterLabelled(tester, 'kcal', '110');
    // A package relationship anchors to a volume serving.
    await tapVisible(tester, find.text('g').first);
    await tapVisible(tester, find.text('cup').last);

    await openServingAndPackage(tester);
    await enterLabelled(tester, 'Package amount', '10 oz');
    await enterLabelled(tester, 'Servings per package', '2');
    await tapVisible(tester, find.text('Choose a serving'));
    await tapVisible(tester, find.text('1 cup').last);
    await useThesePortions(tester);
    return db;
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await pumpFrames(tester, frames: 16);
  }

  testWidgets('Save asks rather than refusing', (WidgetTester tester) async {
    final HearthDatabase db = await fillUnconfirmedPackage(tester);
    await save(tester);

    expect(find.text('Review package servings'), findsOneWidget);
    // In facts, not in a formula: a figure for the whole package is one
    // somebody can recognise as wrong, which "2 servings per package" is not.
    expect(find.text('One package'), findsOneWidget);
    expect(find.text('10 oz'), findsWidgets);
    expect(find.textContaining('220'), findsOneWidget);
    // And nothing written on the way here (CLAUDE.md rule 4).
    expect(await db.select(db.foods).get(), isEmpty);
  });

  testWidgets('confirming saves the food with the conversion', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await fillUnconfirmedPackage(tester);
    await save(tester);
    await tester.tap(find.byKey(const Key('package-review-confirm')));
    await pumpFrames(tester, frames: 20);

    final List<FoodRow> rows = await db.select(db.foods).get();
    expect(rows, hasLength(1));
    final Food? saved = await FoodStore(db).byId(rows.single.id);
    expect(saved!.packageNutrition, isNotNull);
    expect(saved.activePackageServing, isNotNull);
    // One action, not two: the editor is gone.
    expect(find.text('Review package servings'), findsNothing);
    expect(find.text('New food'), findsNothing);
  });

  testWidgets('declining saves the food without it', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await fillUnconfirmedPackage(tester);
    await save(tester);
    await tester.tap(find.byKey(const Key('package-review-without')));
    await pumpFrames(tester, frames: 20);

    final List<FoodRow> rows = await db.select(db.foods).get();
    expect(rows, hasLength(1));
    final Food? saved = await FoodStore(db).byId(rows.single.id);
    // The food is there and the conversion is not — which is the whole point
    // of offering this rather than a wall: §5.5 says a serving is enough.
    expect(saved!.packageNutrition, isNull);
    expect(saved.servingOptions, hasLength(1));
    expect(find.text('New food'), findsNothing);
  });

  testWidgets('declining keeps the half-finished package for later', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await fillUnconfirmedPackage(tester);
    await save(tester);
    await tester.tap(find.byKey(const Key('package-review-without')));
    await pumpFrames(tester, frames: 20);
    final FoodRow row = (await db.select(db.foods).get()).single;

    // Against the saved food, not the "new food" slot: S32's promise is that
    // declining costs nothing but the conversion. Clearing the typing would
    // make "not now" and "never" the same answer.
    // Read off the table rather than through the store, whose reader needs
    // an account id this test has no business knowing.
    final List<EditorDraftRow> drafts = await db.select(db.editorDrafts).get();
    final EditorDraftRow kept = drafts.singleWhere(
      (EditorDraftRow d) => d.targetId == row.id,
    );
    final Map<String, Object?> payload =
        jsonDecode(kept.payload) as Map<String, Object?>;
    expect(payload['servings_per_package'], '2');
    expect(payload['existing_id'], row.id);
  });

  testWidgets('editing goes back to the package fields and saves nothing', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await fillUnconfirmedPackage(tester);
    await save(tester);
    await tester.tap(find.byKey(const Key('package-review-edit')));
    await pumpFrames(tester, frames: 20);

    expect(find.text('Serving & package'), findsOneWidget);
    expect(find.text('Package amount'), findsOneWidget);
    expect(await db.select(db.foods).get(), isEmpty);
  });

  testWidgets('backing out of the question saves nothing and keeps the draft', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await fillUnconfirmedPackage(tester);
    await save(tester);
    await tester.pageBack();
    await pumpFrames(tester, frames: 16);

    expect(await db.select(db.foods).get(), isEmpty);
    // Back on the editor with the work intact, not on a cleared form.
    expect(find.widgetWithText(TextField, 'Shredded cheddar'), findsOneWidget);
  });
}
