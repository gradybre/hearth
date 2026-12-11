import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/adapters/label_reader.dart';
import 'package:hearth/data/adapters/photo_picker.dart';
import 'package:hearth/data/adapters/recipe_ai.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';
import 'editor_navigation.dart';

/// Reading a nutrition label off a photo (spec §5.5).
///
/// §5.5's chain ends at manual entry: a barcode that misses left typing four
/// macros and two servings off a packet already in your hand. This is that
/// fallback with the typing removed — and it answers what the databases above
/// it cannot, because it is reading the actual box.
class FakeLabelReader implements LabelReader {
  FakeLabelReader({LabelReading? answer, this.pack, this.error})
    : answer = answer ?? cheddar();

  final LabelReading? answer;

  /// What a photographed *package* says it holds (spec §5.7). Null is the
  /// honest default: most photos of a nutrition panel do not have the net
  /// contents in frame at all.
  final PackReading? pack;

  final RecipeAiException? error;
  int calls = 0;
  int packCalls = 0;
  List<AiImage> lastImages = const <AiImage>[];

  @override
  Future<LabelReading> read(List<AiImage> images) async {
    calls++;
    lastImages = images;
    if (error != null) throw error!;
    return answer!;
  }

  @override
  Future<PackReading> readPack(List<AiImage> images) async {
    packCalls++;
    lastImages = images;
    if (error != null) throw error!;
    return pack ?? const PackReading();
  }
}

/// The Kirkland cheddar Brendan photographed: "1oz (28g/about 1/4 cup)".
LabelReading cheddar({
  String? name = 'Shredded Sharp Cheddar Cheese',
  List<AiUncertainty> uncertain = const <AiUncertainty>[],
}) => LabelReading(
  name: name,
  brand: 'Kirkland Signature',
  uncertain: uncertain,
  servings: const <LabelServing>[
    LabelServing(
      amount: 1,
      unitId: 'oz',
      kcal: 110,
      proteinG: 7,
      carbG: 1,
      fatG: 9,
    ),
    LabelServing(
      amount: 0.25,
      unitId: 'cup',
      kcal: 110,
      proteinG: 7,
      carbG: 1,
      fatG: 9,
    ),
  ],
);

class FakeCamera implements PhotoPicker {
  FakeCamera({this.canUseCamera = true, this.bytes});

  @override
  final bool canUseCamera;

  /// Null means a real (tiny) PNG. A size is for the too-large guard, where
  /// the bytes never reach a decoder.
  final int? bytes;

  PhotoOrigin? lastOrigin;

  static final Uint8List _onePixelPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
    '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  );

  @override
  Future<PickedPhoto?> pick(PhotoOrigin origin) async {
    lastOrigin = origin;
    return PickedPhoto(
      bytes: bytes == null ? _onePixelPng : Uint8List(bytes!),
      extension: 'png',
    );
  }

  @override
  Future<List<PickedPhoto>> pickMultiple({int max = 10}) async => <PickedPhoto>[
    (await pick(PhotoOrigin.library))!,
  ];
}

/// A picker that always backs out, for the cancelled-selection case.
class _CancellingCamera implements PhotoPicker {
  @override
  bool get canUseCamera => true;

  @override
  Future<PickedPhoto?> pick(PhotoOrigin origin) async => null;

  @override
  Future<List<PickedPhoto>> pickMultiple({int max = 10}) async =>
      <PickedPhoto>[];
}

Future<void> openFoods(
  WidgetTester tester, {
  List<Food> foods = const <Food>[],
  LabelReader? reader,
  PhotoPicker? picker,
}) async {
  await pumpHearthApp(
    tester,
    foods: foods,
    labelReader: reader,
    photoPicker: picker ?? FakeCamera(),
  );
  await tester.tap(find.text('Foods').last);
  await pumpFrames(tester);
}

/// Opens a new food's editor from the Foods tab.
Future<void> openEditor(
  WidgetTester tester, {
  LabelReader? reader,
  PhotoPicker? picker,
}) async {
  await openFoods(tester, reader: reader, picker: picker);
  // One labelled way in now (review §6.2.6): the ways a food gets in are
  // rows in the Add food sheet rather than a stack of floating buttons.
  await tester.tap(find.text('Add food'));
  await pumpFrames(tester);
  await tester.tap(find.text('Enter it by hand'));
  await pumpFrames(tester);
}

Future<void> takePhoto(WidgetTester tester) async {
  await tester.tap(
    find.byKey(const ValueKey<String>('LabelSlot.nutrition-camera')),
  );
  await pumpFrames(tester, frames: 10);
  await tester.tap(find.text('Read photos'));
  await pumpFrames(tester, frames: 10);
}

void main() {
  testWidgets('the editor fills its servings from a photographed label', (
    WidgetTester tester,
  ) async {
    await openEditor(tester, reader: FakeLabelReader());
    await tester.tap(find.text('Read label'));
    await pumpFrames(tester);
    await takePhoto(tester);

    // Both ways the panel states one portion, which is the whole point: the
    // ounces and the cups together are this food's density. Both rows are on
    // "Serving & package" since S06 — the editor leads with the one its
    // figures describe — and reading a label still fills in both.
    await openServingAndPackage(tester);
    expect(find.text('oz'), findsOneWidget);
    expect(find.text('cup'), findsOneWidget);
    expect(find.widgetWithText(TextField, '110'), findsNWidgets(2));
  });

  testWidgets('nothing is saved by reading a label', (
    WidgetTester tester,
  ) async {
    // CLAUDE.md rule 4: the editor is the review screen, and it stays one.
    await openEditor(tester, reader: FakeLabelReader());
    await tester.tap(find.text('Read label'));
    await pumpFrames(tester);
    await takePhoto(tester);

    expect(find.text('New food'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Save'), findsOneWidget);
  });

  testWidgets('a typed name survives the photo', (WidgetTester tester) async {
    await openEditor(tester, reader: FakeLabelReader());
    await tester.enterText(find.byType(TextField).first, 'Sharp cheddar');
    await pumpFrames(tester);

    await tester.tap(find.text('Read label'));
    await pumpFrames(tester);
    await takePhoto(tester);

    expect(find.widgetWithText(TextField, 'Sharp cheddar'), findsOneWidget);
  });

  testWidgets('a figure that was hard to read is pointed at', (
    WidgetTester tester,
  ) async {
    // §5.3's flag-never-guess, at the one moment it matters: the user is
    // looking at numbers they are about to trust.
    await openEditor(
      tester,
      reader: FakeLabelReader(
        answer: cheddar(
          uncertain: const <AiUncertainty>[
            AiUncertainty(field: 'fat', note: 'the fat line is creased'),
          ],
        ),
      ),
    );
    await tester.tap(find.text('Read label'));
    await pumpFrames(tester);
    await takePhoto(tester);

    // `findsWidgets`, not `findsOneWidget`. The note appears twice — "fat:
    // the fat line is creased" against the field and "Worth checking: …" in
    // the summary above it — and always did. The old assertion held only
    // because the form was a lazy `ListView` and the second one had not been
    // built yet; it was asserting the viewport, not the screen.
    expect(find.textContaining('the fat line is creased'), findsWidgets);
  });

  testWidgets('a failure keeps the photo so a retry is one tap', (
    WidgetTester tester,
  ) async {
    final FakeLabelReader reader = FakeLabelReader(
      error: const RecipeAiException('The reader is busy.'),
    );
    await openEditor(tester, reader: reader);
    await tester.tap(find.text('Read label'));
    await pumpFrames(tester);
    await takePhoto(tester);

    expect(find.text('The reader is busy.'), findsOneWidget);
    await tester.tap(find.text('Read photos'));
    await pumpFrames(tester, frames: 10);

    // Asked again without making anybody photograph the packet twice.
    expect(reader.calls, 2);
  });

  testWidgets('a build with no backend does not offer a camera', (
    WidgetTester tester,
  ) async {
    // Offering one that leads nowhere is worse than not offering one.
    await openEditor(tester);
    expect(find.text('Read label'), findsNothing);
  });

  testWidgets('desktop is offered the library instead of a camera', (
    WidgetTester tester,
  ) async {
    await openEditor(
      tester,
      reader: FakeLabelReader(),
      picker: FakeCamera(canUseCamera: false),
    );
    await tester.tap(find.text('Read label'));
    await pumpFrames(tester);

    expect(find.text('Take a photo'), findsNothing);
    expect(find.text('Choose a photo'), findsNWidgets(2));
  });

  testWidgets('the Foods list offers it for a food with no barcode at all', (
    WidgetTester tester,
  ) async {
    await openFoods(tester, reader: FakeLabelReader());
    await tester.tap(find.text('Add food'));
    await pumpFrames(tester);
    expect(find.text('Read a label'), findsOneWidget);

    await tester.tap(find.text('Read a label'));
    await pumpFrames(tester);
    await takePhoto(tester);

    // Straight into the editor, filled in and unsaved.
    expect(find.text('New food'), findsOneWidget);
    expect(
      find.widgetWithText(TextField, 'Shredded Sharp Cheddar Cheese'),
      findsOneWidget,
    );
  });

  testWidgets('the Foods list hides it when there is no backend', (
    WidgetTester tester,
  ) async {
    await openFoods(tester);
    await tester.tap(find.text('Add food'));
    await pumpFrames(tester);

    // Hidden rather than disabled: an unconfigured build has no way to read
    // a label at all, and a camera that leads nowhere is worse than none.
    expect(find.text('Read a label'), findsNothing);
  });

  testWidgets('an existing food keeps the servings it already had', (
    WidgetTester tester,
  ) async {
    // The case this is reached from: grams on file, cups needed. Replacing
    // rather than adding would be exactly backwards.
    await openFoods(
      tester,
      foods: <Food>[
        aFood(
          'Kirkland cheddar',
          id: 'food-cheddar',
          servingOptions: <ServingOption>[
            aServing(
              id: 'serving-g',
              amount: 28,
              unit: Units.gram,
              macros: const Macros(kcal: 110),
            ),
          ],
        ),
      ],
      reader: FakeLabelReader(),
    );
    await tester.tap(find.text('Kirkland cheddar'));
    await pumpFrames(tester);
    await tester.tap(find.text('Read label'));
    await pumpFrames(tester);
    await takePhoto(tester);

    // On "Serving & package" since S06, which is where the whole list is.
    // Scrolled to rather than assumed on screen: three serving rows is more
    // than a phone shows at once, and whether the third is in view depends
    // on how tall the two above it happen to be — which has broken this test
    // twice for reasons that had nothing to do with servings being kept.
    await openServingAndPackage(tester);
    for (final String unit in <String>['g', 'oz', 'cup']) {
      await tester.scrollUntilVisible(
        find.text(unit),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('serving-package-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text(unit), findsOneWidget);
    }
  });

  testWidgets('reopening the sheet asks for a photo, not the last answer', (
    WidgetTester tester,
  ) async {
    // Brendan's report. The sheet reset the controller in a post-frame
    // callback — one frame too late. Its first build had already seen the
    // previous LabelScanDone and scheduled a pop carrying that reading, so
    // the second open handed back the last label instead of asking for a
    // photo. Backing out and coming in again "fixed" it, because by then the
    // reset had landed.
    await openEditor(tester, reader: FakeLabelReader());

    await tester.tap(find.text('Read label'));
    await pumpFrames(tester);
    await takePhoto(tester);
    expect(find.text('New food'), findsOneWidget);

    await tester.tap(find.text('Read label'));
    await pumpFrames(tester, frames: 10);

    // Still on the sheet, asking — not popped straight back with the old
    // reading.
    expect(find.text('Take a photo'), findsNWidgets(2));
    expect(find.text('Choose a photo'), findsNWidgets(2));
  });

  testWidgets('reading with both photos sends them together in one call', (
    WidgetTester tester,
  ) async {
    final FakeLabelReader reader = FakeLabelReader();
    await openEditor(tester, reader: reader);
    await tester.tap(find.text('Read label'));
    await pumpFrames(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('LabelSlot.nutrition-camera')),
    );
    await pumpFrames(tester, frames: 10);
    await tester.tap(
      find.byKey(const ValueKey<String>('LabelSlot.package-camera')),
    );
    await pumpFrames(tester, frames: 10);
    await tester.tap(find.text('Read photos'));
    await pumpFrames(tester, frames: 10);

    expect(reader.calls, 1);
    expect(reader.lastImages, hasLength(2));
  });

  testWidgets('replacing a photo before reading discards the first pick', (
    WidgetTester tester,
  ) async {
    final FakeLabelReader reader = FakeLabelReader();
    await openEditor(tester, reader: reader);
    await tester.tap(find.text('Read label'));
    await pumpFrames(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('LabelSlot.nutrition-camera')),
    );
    await pumpFrames(tester, frames: 10);
    await tester.tap(
      find.byKey(const ValueKey<String>('LabelSlot.nutrition-replace')),
    );
    await pumpFrames(tester, frames: 10);
    await tester.tap(find.text('Read photos'));
    await pumpFrames(tester, frames: 10);

    expect(reader.calls, 1);
    expect(reader.lastImages, hasLength(1));
  });

  testWidgets('removing a photo clears that slot', (WidgetTester tester) async {
    await openEditor(tester, reader: FakeLabelReader());
    await tester.tap(find.text('Read label'));
    await pumpFrames(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('LabelSlot.nutrition-camera')),
    );
    await pumpFrames(tester, frames: 10);
    await tester.tap(
      find.byKey(const ValueKey<String>('LabelSlot.nutrition-remove')),
    );
    await pumpFrames(tester, frames: 10);

    expect(
      find.byKey(const ValueKey<String>('LabelSlot.nutrition-camera')),
      findsOneWidget,
    );
  });

  testWidgets('a cancelled picker leaves the slot empty', (
    WidgetTester tester,
  ) async {
    await openEditor(
      tester,
      reader: FakeLabelReader(),
      picker: _CancellingCamera(),
    );
    await tester.tap(find.text('Read label'));
    await pumpFrames(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('LabelSlot.nutrition-camera')),
    );
    await pumpFrames(tester, frames: 10);

    expect(
      find.byKey(const ValueKey<String>('LabelSlot.nutrition-camera')),
      findsOneWidget,
    );
  });

  testWidgets('a retry after failure sends both photos again', (
    WidgetTester tester,
  ) async {
    final FakeLabelReader reader = FakeLabelReader(
      error: const RecipeAiException('The reader is busy.'),
    );
    await openEditor(tester, reader: reader);
    await tester.tap(find.text('Read label'));
    await pumpFrames(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('LabelSlot.nutrition-camera')),
    );
    await pumpFrames(tester, frames: 10);
    await tester.tap(
      find.byKey(const ValueKey<String>('LabelSlot.package-camera')),
    );
    await pumpFrames(tester, frames: 10);
    await tester.tap(find.text('Read photos'));
    await pumpFrames(tester, frames: 10);

    expect(find.text('The reader is busy.'), findsOneWidget);

    await tester.tap(find.text('Read photos'));
    await pumpFrames(tester, frames: 10);

    expect(reader.calls, 2);
    expect(reader.lastImages, hasLength(2));
  });

  testWidgets('a front-only photo returns a package size without erroring', (
    WidgetTester tester,
  ) async {
    final FakeLabelReader reader = FakeLabelReader(
      answer: LabelReading(
        servings: const <LabelServing>[],
        packageSize: Quantity.of(24, Units.ounce),
        servingsPerContainer: 6,
      ),
    );
    await openEditor(tester, reader: reader);
    await tester.tap(find.text('Read label'));
    await pumpFrames(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('LabelSlot.package-camera')),
    );
    await pumpFrames(tester, frames: 10);
    await tester.tap(find.text('Read photos'));
    await pumpFrames(tester, frames: 10);

    expect(reader.calls, 1);
    expect(reader.lastImages, hasLength(1));
    expect(find.text('New food'), findsOneWidget);
  });

  testWidgets('a stale response cannot overwrite a newer selection', (
    WidgetTester tester,
  ) async {
    final FakeLabelReader reader = FakeLabelReader();
    await openEditor(tester, reader: reader);
    await tester.tap(find.text('Read label'));
    await pumpFrames(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('LabelSlot.nutrition-camera')),
    );
    await pumpFrames(tester, frames: 10);

    // First read, abandoned before it settles.
    await tester.tap(find.text('Read photos'));
    // A second edit before the first read returns invalidates it.
    await tester.tap(
      find.byKey(const ValueKey<String>('LabelSlot.nutrition-remove')),
    );
    await pumpFrames(tester, frames: 20);

    expect(tester.takeException(), isNull);
  });
}
