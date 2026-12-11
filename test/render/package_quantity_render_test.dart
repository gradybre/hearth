@Tags(<String>['render'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/adapters/photo_picker.dart';
import 'package:hearth/domain/shopping/shopping_line.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

import '../features/foods/editor_navigation.dart';
import '../support/app_harness.dart';
import '../support/package_fixtures.dart';
import 'gallery.dart';

class _Photos implements PhotoPicker {
  _Photos({this.frontOnly = false});
  final bool frontOnly;
  int picks = 0;
  @override
  bool get canUseCamera => true;
  @override
  Future<PickedPhoto?> pick(PhotoOrigin origin) async => PickedPhoto(
    bytes: File(
      frontOnly || picks++ > 0
          ? 'test/fixtures/package_front_10oz.png'
          : 'test/fixtures/package_nutrition_back.png',
    ).readAsBytesSync(),
    extension: 'png',
  );
  @override
  Future<List<PickedPhoto>> pickMultiple({int max = 10}) async => [];
}

/// Opens S07's "Package & nutrition" from wherever the editor has landed.
///
/// S06 moved the package fields off the editor and onto the "Serving &
/// package" screen a tap away, so the old path here -- scroll the editor
/// until the words appear -- was scrolling a screen that no longer holds
/// them, for thirty tries, and then failing on an empty finder.
Future<void> openPackageSection(WidgetTester tester) async {
  await openServingAndPackage(tester);
  final Finder target = find.text('Package & nutrition');
  final Finder own = find.descendant(
    of: find.byKey(const Key('serving-package-scroll')),
    matching: find.byType(Scrollable),
  );
  // The editor's own scroll view is still mounted under the pushed route and
  // comes first in the tree, so `.first` scrolls the wrong one -- silently.
  final Finder list = own.evaluate().isNotEmpty
      ? own.first
      : find.byType(Scrollable).first;
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      250,
      scrollable: list,
      maxScrolls: 30,
    );
  }
  await tester.ensureVisible(target);
  await pumpFrames(tester);
}

void main() {
  setUpAll(() async {
    if (renderingGallery) await loadIconFont();
  });
  const scenes = <Scene>[
    Scene(name: 'package-editor-phone'),
    Scene(name: 'package-editor-dark', brightness: Brightness.dark),
    Scene(name: 'package-editor-desktop', size: Size(1280, 900)),
    Scene(name: 'package-editor-small-2x', size: Size(320, 568), textScale: 2),
  ];
  for (final scene in scenes) {
    testWidgets(scene.name, (tester) async {
      await pumpHearthApp(
        tester,
        size: scene.size,
        textScale: scene.textScale,
        brightness: scene.brightness,
        foods: [packageCorn(approximate: true)],
      );
      await tester.tap(tabFor('/foods'));
      await pumpFrames(tester);
      await tester.ensureVisible(find.text('Frozen corn'));
      await pumpFrames(tester);
      await tester.tap(find.text('Frozen corn'));
      await pumpFrames(tester);
      // S23 put a portion-first detail screen between the library and the
      // editor, so the library no longer lands on fields at all.
      await tester.tap(find.text('Edit food'));
      await pumpFrames(tester, frames: 12);
      await openPackageSection(tester);
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
      await tester.scrollUntilVisible(
        find.text('Weight display'),
        200,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 30,
      );
      await tester.ensureVisible(find.text('Weight display'));
      await pumpFrames(tester);
      await writeScene(tester, Scene(name: '${scene.name}-lower'));
    }, skip: !renderingGallery);
  }
  for (final scene in const <Scene>[
    Scene(name: 'package-photos-phone'),
    Scene(name: 'package-photos-small-2x', size: Size(320, 568), textScale: 2),
  ]) {
    testWidgets(scene.name, (tester) async {
      await pumpHearthApp(
        tester,
        size: scene.size,
        textScale: scene.textScale,
        labelReader: PackageFixtureReader(),
        photoPicker: _Photos(),
      );
      await tester.tap(tabFor('/foods'));
      await pumpFrames(tester);
      await tester.tap(find.text('Add food'));
      await pumpFrames(tester);
      await tester.tap(find.text('Read a label'));
      await pumpFrames(tester);
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
      final back = find.byKey(
        const ValueKey<String>('LabelSlot.nutrition-camera'),
      );
      await tester.ensureVisible(back);
      await tester.tap(back);
      await pumpFrames(tester);
      final front = find.byKey(
        const ValueKey<String>('LabelSlot.package-camera'),
      );
      await tester.ensureVisible(front);
      await tester.tap(front);
      await pumpFrames(tester);
      await tester.ensureVisible(find.text('Read photos'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await writeScene(tester, Scene(name: '${scene.name}-selected'));
      await tester.tap(find.text('Read photos'));
      await pumpFrames(tester);
      await openPackageSection(tester);
      await writeScene(tester, Scene(name: '${scene.name}-review'));
    }, skip: !renderingGallery);
  }
  testWidgets('package recipe amounts', (tester) async {
    await pumpHearthApp(
      tester,
      recipes: [packageRecipe()],
      foods: [packageCorn()],
    );
    await tester.tap(tabFor('/recipes'));
    await pumpFrames(tester);
    await tester.tap(find.text('Three-pack corn soup'));
    await pumpFrames(tester);
    expect(find.text('30 oz'), findsOneWidget);
    await writeScene(tester, const Scene(name: 'package-recipe'));
    await tester.tap(find.text('2×'));
    await pumpFrames(tester);
    expect(find.text('60 oz'), findsOneWidget);
    await writeScene(tester, const Scene(name: 'package-recipe-scaled'));
    await tester.tap(find.text('Start cooking'));
    await tester.pumpAndSettle();
    expect(find.textContaining('60 oz'), findsWidgets);
    await writeScene(tester, const Scene(name: 'package-cook-scaled'));
  }, skip: !renderingGallery);
  testWidgets('package shopping amounts', (tester) async {
    final food = packageCorn();
    await pumpHearthApp(
      tester,
      foods: [food],
      shoppingLines: [
        ShoppingLine(
          key: food.id,
          foodId: food.id,
          name: food.name,
          planned: [Quantity.of(30, Units.ounce)],
        ),
      ],
    );
    await tester.tap(tabFor('/shopping'));
    await pumpFrames(tester);
    expect(tester.takeException(), isNull);
    await writeScene(tester, const Scene(name: 'package-shopping'));
    await tester.tap(find.text('3 × 10 oz'));
    await tester.pumpAndSettle();
    expect(find.text('Total needed'), findsOneWidget);
    await writeScene(tester, const Scene(name: 'package-shopping-detail'));
  }, skip: !renderingGallery);
  testWidgets('two photos survive a failed read and retry', (tester) async {
    await pumpHearthApp(
      tester,
      labelReader: PackageFixtureReader(failFirst: true),
      photoPicker: _Photos(),
    );
    await tester.tap(tabFor('/foods'));
    await pumpFrames(tester);
    await tester.tap(find.text('Add food'));
    await pumpFrames(tester);
    await tester.tap(find.text('Read a label'));
    await pumpFrames(tester);
    for (final slot in ['nutrition', 'package']) {
      final button = find.byKey(ValueKey<String>('LabelSlot.$slot-camera'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await pumpFrames(tester);
    }
    await tester.ensureVisible(find.text('Read photos'));
    await tester.tap(find.text('Read photos'));
    await pumpFrames(tester);
    expect(find.text('The reader is busy. Try again.'), findsOneWidget);
    expect(find.text('Photo selected'), findsNWidgets(2));
    await tester.ensureVisible(find.text('Read photos'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    await writeScene(tester, const Scene(name: 'package-photos-retry'));
    await tester.tap(find.text('Read photos'));
    await pumpFrames(tester);
    expect(find.text('New food'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, skip: !renderingGallery);
  testWidgets('front-only partial label review', (tester) async {
    await pumpHearthApp(
      tester,
      labelReader: PackageFixtureReader(partial: true),
      photoPicker: _Photos(frontOnly: true),
    );
    await tester.tap(tabFor('/foods'));
    await pumpFrames(tester);
    await tester.tap(find.text('Add food'));
    await pumpFrames(tester);
    await tester.tap(find.text('Read a label'));
    await pumpFrames(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('LabelSlot.package-camera')),
    );
    await pumpFrames(tester);
    await tester.ensureVisible(find.text('Read photos'));
    await tester.tap(find.text('Read photos'));
    await pumpFrames(tester);
    await openPackageSection(tester);
    expect(find.text('Package servings in use.'), findsNothing);
    await writeScene(tester, const Scene(name: 'package-partial-review'));
  }, skip: !renderingGallery);
}
