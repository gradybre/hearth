/// The populated fixtures and surfaces the screen gallery renders
/// (review §9.1).
///
/// Its own file so a scene can be added without touching the test that draws
/// them, and so the fixture data is readable on its own: a gallery rendered
/// from empty state is the thing §9.1 explicitly rules out, and the easiest
/// mistake to make by accident.
///
/// **These are fixtures, not production data.** Nothing here is read from a
/// real household, and no number in a rendered image is evidence about
/// anybody's actual nutrition.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/providers.dart';
import 'package:hearth/app/shell/launch_target.dart';
import 'package:hearth/app/widgets/recipe_art.dart';
import 'package:hearth/data/adapters/thermostat.dart';
import 'package:hearth/domain/house/thermostat.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/planning/day_progress.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/planning/week.dart';
import 'package:hearth/domain/shopping/shopping_line.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

import '../support/fixtures.dart';
import '../support/swept_surfaces.dart';

/// Whether the gallery is being drawn at all.
///
/// Opt-in by environment, the same way the live suite is: these are design
/// deliverables rather than correctness gates, they are slow, and a golden
/// rendered on macOS does not match one rendered on CI's Linux — so running
/// them by default would either fail every CI run or teach everybody to
/// ignore a red light.
bool get renderingGallery => Platform.environment['HEARTH_RENDER'] == '1';

/// Where the images are written. Gitignored by default, so drawing the
/// gallery to look at it never dirties the tree; point it somewhere under
/// `docs/` when the images are the deliverable.
String get galleryDirectory =>
    Platform.environment['HEARTH_RENDER_DIR'] ?? 'build/gallery';

/// Captures the current frame and writes it as a PNG.
///
/// Straight to a file rather than through `matchesGoldenFile`, because these
/// are artefacts rather than assertions — see the note in `gallery_test.dart`.
/// `runAsync` is required: encoding an image needs the real event loop, which
/// a widget test's fake async does not provide.
Future<void> writeScene(WidgetTester tester, Scene scene) async {
  final RenderView view = tester.binding.renderViews.first;
  final OffsetLayer layer = view.debugLayer! as OffsetLayer;

  final ByteData? png = await tester.runAsync<ByteData?>(() async {
    final ui.Image image = await layer.toImage(Offset.zero & view.size);
    try {
      return await image.toByteData(format: ui.ImageByteFormat.png);
    } finally {
      image.dispose();
    }
  });
  if (png == null) throw StateError('${scene.name} produced no image');

  final Directory dir = Directory(galleryDirectory);
  if (!dir.existsSync()) dir.createSync(recursive: true);
  File('${dir.path}/${scene.name}.png')
      .writeAsBytesSync(png.buffer.asUint8List());
}

/// Loads the Material icon font.
///
/// `flutter_test_config.dart` loads Hearth's own two faces for every test,
/// which is what the correctness suite needs. It does not load the icon font,
/// and without it every icon draws as an empty box — fine for a finder, and
/// useless for a picture somebody is meant to judge a layout from.
///
/// Loaded here rather than globally because it is only the gallery that cares
/// what an icon *looks* like, and widening a shared hook to suit one directory
/// is how shared hooks stop being predictable.
/// Decodes every drawing that ships, so a scene can photograph one.
///
/// A widget test paints an asset image as nothing at all until its bytes
/// have been read *and decoded*, and both are asynchronous — so without
/// this a library row's artwork is a blank square in every picture the
/// gallery takes, and nothing fails. The first scene drawn after the
/// artwork landed showed three recipes with three empty slots and passed
/// every assertion in it.
///
/// Per scene rather than once, because the binding empties the image cache
/// between tests. Resolved rather than `precacheImage`d so that no
/// `BuildContext` is needed and it can run before anything is pumped.
Future<void> loadArtwork(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (final String id in kArtworkShipped) {
      final ImageStream stream = AssetImage(RecipeArt.assetFor(id))
          .resolve(ImageConfiguration.empty);
      final Completer<void> done = Completer<void>();
      late final ImageStreamListener listener;
      void finish() {
        stream.removeListener(listener);
        if (!done.isCompleted) done.complete();
      }

      listener = ImageStreamListener(
        (ImageInfo _, bool _) => finish(),
        onError: (Object _, StackTrace? _) => finish(),
      );
      stream.addListener(listener);
      await done.future;
    }
  });
}

Future<void> loadIconFont() async {
  final String? root =
      Platform.environment['FLUTTER_ROOT'] ?? _flutterRootFromExecutable();
  if (root == null) {
    throw StateError(
      'Cannot find the Flutter SDK to load MaterialIcons from. Set '
      'FLUTTER_ROOT, or run the gallery from a shell where `flutter` is on '
      'the path.',
    );
  }

  final File file = File(
    '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (!file.existsSync()) {
    throw StateError('MaterialIcons-Regular.otf is not at ${file.path}');
  }

  final FontLoader loader = FontLoader('MaterialIcons')
    ..addFont(
      file.readAsBytes().then(
        (List<int> bytes) => ByteData.view(Uint8List.fromList(bytes).buffer),
      ),
    );
  await loader.load();
}

/// The SDK root, derived from wherever `flutter` resolves to.
String? _flutterRootFromExecutable() {
  final ProcessResult which = Process.runSync('which', <String>['flutter']);
  if (which.exitCode != 0) return null;
  final String path = (which.stdout as String).trim();
  if (path.isEmpty) return null;
  final File link = File(path);
  final String resolved = link.resolveSymbolicLinksSync();
  // …/bin/flutter → …
  return Directory(resolved).parent.parent.path;
}

/// The planner, opened on a day that is not today.
///
/// Subclassed rather than overridden with a fixed value because the real
/// notifier is what the screen's own arrows and "Go to today" button drive; a
/// scene that replaced it with a constant would picture a day screen whose
/// controls do nothing, which is not the screen that ships.
class GalleryDate extends SelectedDate {
  GalleryDate(this.offset);

  /// Days from today. Negative is the past.
  final int offset;

  @override
  DateTime build() => addDays(super.build(), offset);
}

/// The food library a scene is pumped with.
///
/// Everything gets [galleryFoods]; only a scene that asks for it also gets
/// [choptMenu]. Kept apart rather than appended to the shared list because a
/// forty-four-row menu in the library would take the Foods tab and the two
/// logging-sheet scenes with it — three pictures of a chain's toppings, and
/// none of them the screen anybody wanted to look at.
List<Food> galleryFoodsFor(Scene scene) => <Food>[
  if (!scene.firstUse) ...galleryFoods(),
  if (scene.longMenu) ...<Food>[...choptMenu(), ...otherRestaurants()],
];

/// The shopping list a scene is pumped with.
///
/// Empty for every scene but the shopping ones, for the same reason
/// [galleryFoodsFor] keeps the long menu to itself: a list already on the
/// phone is exactly what the `shopping` scene is a picture of *not* having,
/// and the two states have to be able to stand beside each other.
List<ShoppingLine> galleryShoppingLinesFor(Scene scene) {
  if (scene.shoppingResolved) {
    return <ShoppingLine>[
      _line(
        'Milk',
        order: 0,
        planned: <Quantity>[Quantity.of(1, Units.litre)],
        checked: true,
      ),
      _line(
        'Rice',
        order: 1,
        planned: <Quantity>[Quantity.of(500, Units.gram)],
        onHand: Quantity.of(500, Units.gram),
      ),
      _line(
        'Coffee',
        order: 2,
        planned: <Quantity>[Quantity.of(1, Units.package)],
        wanted: Quantity.of(0, Units.package),
      ),
    ];
  }
  return scene.shoppingList ? galleryShoppingLines() : const <ShoppingLine>[];
}

/// The provider overrides a scene needs, in the untyped shape `pumpHearthApp`
/// takes — riverpod 3 exports the methods that make an `Override` and not the
/// type itself, which is why the harness types them as `Object` too.
List<Object> galleryOverrides(Scene scene) => <Object>[
  if (scene.dayOffset != 0)
    selectedDateProvider.overrideWith(() => GalleryDate(scene.dayOffset)),
];

/// Presses one of [Scene.taps].
///
/// Visible text first, tooltip second: a tab is a word on screen, while "add
/// to breakfast" is a bare `+` whose only name is its tooltip. `.last` because
/// a label on screen is often also a label behind the sheet on top of it, and
/// the thing to press is the one in front.
///
/// Scrolled to first when nothing on screen carries the label. The picker
/// half of the logging sheet lists the whole library, and a `ListView` builds
/// only what is near the viewport — so a food below the fold is not merely
/// off-screen, it is absent from the tree and no finder can see it.
Future<void> pressLabel(WidgetTester tester, String label) async {
  if ((label == 'Meals' || label == 'Nutrition') &&
      find
          .byKey(const ValueKey<String>('week-content-control'))
          .evaluate()
          .isNotEmpty &&
      find.byType(AlertDialog).evaluate().isEmpty &&
      find.byType(BottomSheet).evaluate().isEmpty) {
    await SweepTools(tester).weekContent(label);
    return;
  }
  if ((label == 'Day' || label == 'Week') &&
      find
          .byKey(const ValueKey<String>('plan-view-control'))
          .evaluate()
          .isNotEmpty &&
      find.byType(AlertDialog).evaluate().isEmpty &&
      find.byType(BottomSheet).evaluate().isEmpty) {
    await SweepTools(tester).planView(label);
    return;
  }
  Finder inFront(Finder finder) {
    // A label in the day behind a modal is not a choice in that modal. At
    // large text the actual choice may not even be built until we scroll.
    final Finder dialogs = find.byType(AlertDialog);
    if (dialogs.evaluate().isNotEmpty) {
      return find.descendant(of: dialogs.last, matching: finder);
    }
    final Finder sheets = find.byType(BottomSheet);
    return sheets.evaluate().isEmpty
        ? finder
        : find.descendant(of: sheets.last, matching: finder);
  }

  Finder? onScreen() {
    final Finder byText = inFront(find.text(label));
    if (byText.evaluate().isNotEmpty) return byText.last;
    final Finder byTooltip = inFront(find.byTooltip(label));
    if (byTooltip.evaluate().isNotEmpty) return byTooltip.last;
    return null;
  }

  for (int attempt = 0; onScreen() == null && attempt < 40; attempt++) {
    final Finder scrollables = inFront(
      find.byWidgetPredicate(
        (Widget widget) =>
            widget is Scrollable &&
            widget.physics?.allowUserScrolling != false &&
            widget.axisDirection == AxisDirection.down,
      ),
    );
    if (scrollables.evaluate().isEmpty) {
      throw StateError('Nothing on screen is labelled "$label" to press.');
    }
    // The innermost list, for the same reason `.last` is used above: the one
    // in front is the one being read.
    // Recheck text and tooltip after each drag. scrollUntilVisible with only
    // find.text could never reach an off-screen icon such as Add to breakfast.
    await tester.drag(scrollables.last, const Offset(0, -120));
    await tester.pumpAndSettle();
  }

  final Finder? target = onScreen();
  if (target == null) {
    throw StateError('Nothing on screen is labelled "$label" to press.');
  }
  if (target.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(target);
  }
  // `ensureVisible` starts the scroll and pumps once; a scroll animation is
  // not one frame long. Without settling it, the card is still where it was
  // and the tap lands outside the window — which is how the launcher's last
  // card became untappable at three times the text on a small phone, and
  // nothing before that scene had a label below the fold to press.
  await tester.pumpAndSettle();
  expect(
    target.hitTestable(),
    findsOneWidget,
    reason: 'The gallery could not reach "$label" on the active surface.',
  );
  await tester.tap(target);
}

/// A house with two thermostats on it.
///
/// Two, because one is the case that cannot go wrong: the screen stacks them,
/// and a picture of a single one says nothing about what the second does to
/// the layout. Downstairs is cooling and holds a range; Upstairs is heating
/// and has a fan, so between them every control this screen has appears.
///
/// **Invented.** No number here came off anybody's wall.
ThermostatGateway galleryThermostat() => _GalleryThermostat();

class _GalleryThermostat implements ThermostatGateway {
  @override
  String get displayName => 'Google Nest';

  @override
  Future<Uri> consentUrl() async => Uri.parse('https://example.test');

  @override
  Future<ThermostatLink> status() async => ThermostatLink.linked(
    linkedByYou: true,
    linkedAt: DateTime(2026, 9, 13),
    devices: <ThermostatState>[
      ThermostatState(
        id: 'enterprises/gallery/devices/down',
        label: 'Downstairs',
        ambientC: Temp.fToC(73),
        humidityPercent: 55,
        mode: ThermostatMode.heatCool,
        availableModes: const <ThermostatMode>{
          ThermostatMode.off,
          ThermostatMode.heat,
          ThermostatMode.cool,
          ThermostatMode.heatCool,
        },
        hvac: HvacStatus.cooling,
        heatC: Temp.fToC(70),
        coolC: Temp.fToC(73),
        eco: EcoMode.off,
      ),
      ThermostatState(
        id: 'enterprises/gallery/devices/up',
        label: 'Upstairs',
        ambientC: Temp.fToC(68),
        humidityPercent: 51,
        mode: ThermostatMode.heat,
        availableModes: const <ThermostatMode>{
          ThermostatMode.off,
          ThermostatMode.heat,
        },
        hvac: HvacStatus.heating,
        heatC: Temp.fToC(69),
        eco: EcoMode.off,
        fan: const FanState(isOn: false),
      ),
    ],
  );

  @override
  Future<void> send(
    ThermostatCommand command, {
    required String deviceId,
  }) async {}

  @override
  Future<void> unlink() async {}
}

/// Weekly targets, so the day screen shows progress rather than a setup
/// prompt. A gallery of the un-set-up state judges the wrong screen.
const MacroTargets galleryTargets = MacroTargets(
  kcal: 2200,
  proteinG: 150,
  carbG: 250,
  fatG: 70,
  fiberG: 28,
  sodiumMg: 2300,
  cholesterolMg: 300,
);

/// One surface, at one size, in one theme, at one text size.
@immutable
class Scene {
  const Scene({
    required this.name,
    this.target,
    this.size = const Size(390, 844),
    this.brightness = Brightness.light,
    this.textScale = 1.0,
    this.dayOffset = 0,
    this.taps = const <String>[],
    this.longMenu = false,
    this.shoppingList = false,
    this.shoppingResolved = false,
    this.thermostats = false,
    this.withTargets = true,
    this.loggingShortcuts = false,
    this.firstUse = false,
  });

  /// The file name, without extension. Also the caption in the index.
  final String name;

  /// Where the app opens, which is how a scene reaches its screen without a
  /// tap sequence that would break every time navigation is rearranged.
  ///
  /// Null means the harness default — the Nutrition shell, which is where the
  /// tabbed surfaces live. `LaunchTarget.home` opens the launcher, which has
  /// no tabs at all.
  final LaunchTarget? target;

  /// Things to press after launch, in order, for surfaces no launch target
  /// reaches: a tab in the shell, and — two presses deeper — the logging
  /// sheet, which exists only as a modal over the day screen.
  ///
  /// Matched as visible text first and as a tooltip second, because half of
  /// what has to be pressed here is an icon button whose only name is its
  /// tooltip. Labels rather than keys or types, so a scene reads as the thing
  /// a person would do; a rearranged screen breaks the scene loudly, which is
  /// the right failure for a picture that would otherwise be silently of the
  /// wrong screen.
  final List<String> taps;

  /// Whether the house has thermostats on it.
  ///
  /// Off by default, so every other scene keeps the null gateway that stands
  /// for a build with no backend — which is what the rest of the gallery is
  /// drawn against.
  final bool thermostats;

  /// How far from today the planner opens, in days. Negative is the past.
  ///
  /// An offset rather than a date, because the day screen resolves "today"
  /// from the wall clock: a fixed date would be three days ago this week and
  /// last March by the spring, and what these scenes are about is the
  /// relationship between the two, never a particular Tuesday.
  final int dayOffset;

  /// Whether this scene is pumped with [choptMenu] as well as the ordinary
  /// fixtures.
  ///
  /// Only the eat-out scenes want it: the point of that menu is its length,
  /// and length is the one thing that would ruin every other scene it appeared
  /// in.
  final bool longMenu;

  /// Whether this scene is pumped with [galleryShoppingLines].
  ///
  /// Only the shopping scenes want it, and the `shopping` scene wants the
  /// opposite: it is the empty state, and a list seeded into every scene would
  /// quietly delete that picture.
  final bool shoppingList;

  /// A nonempty list with nothing left: bought, at home and not needed are
  /// three different reasons, and none should look like a new empty list.
  final bool shoppingResolved;

  /// Intake is useful before somebody chooses goals as well as afterwards.
  final bool withTargets;

  /// An empty library and no plan: the state the getting-started card is
  /// for (review N19), and the one the gallery had no picture of. Every
  /// other scene is a household months in, which is exactly the state the
  /// card hides itself in — so without this there was nothing to look at.
  final bool firstUse;

  /// Favorites and a remembered breakfast make the picker a returning-user
  /// screen rather than an empty shortcut list.
  final bool loggingShortcuts;

  final Size size;
  final Brightness brightness;
  final double textScale;
}

/// A household with enough in it to judge a layout.
///
/// Deliberately awkward: a long restaurant name, a recipe title that wraps, a
/// food with unknown minor nutrients, and a partial day. A gallery of tidy
/// short strings shows nothing about the layout that will actually ship.
List<Recipe> galleryRecipes() => <Recipe>[
  aRecipe(
    id: 'r-lasagne',
    title: 'Easy classic lasagne with béchamel',
    servings: 6,
    tags: <String>['Italian', 'Batch'],
    ingredients: <RecipeIngredient>[
      anIngredient('ground beef', amount: 500, unit: Units.gram),
      anIngredient('lasagne sheets', amount: 12),
      anIngredient('whole milk', amount: 600, unit: Units.millilitre),
    ],
  ),
  // Matched to foods, unlike the two either side of it. The library row
  // shows what a serving costs, and the only way a picture of that row can
  // be trusted is if one recipe in the gallery actually resolves — the
  // fallback to "Serves 1" is honest and looks identical, so a gallery
  // where nothing resolves cannot tell the two apart.
  aRecipe(
    id: 'r-oats',
    title: 'Blueberry overnight oats',
    servings: 1,
    ingredients: <RecipeIngredient>[
      anIngredient(
        'rolled oats',
        amount: 80,
        unit: Units.gram,
        foodId: 'f-oats',
      ),
      anIngredient(
        'greek yogurt',
        amount: 170,
        unit: Units.gram,
        foodId: 'f-yog',
      ),
    ],
  ),
  aRecipe(
    id: 'r-chilli',
    title: 'Weeknight chilli',
    servings: 4,
    tags: <String>['Batch'],
    ingredients: <RecipeIngredient>[
      // One matched and one not, on purpose: this is the row that
      // pictures a total with a hole in it, which says "partial" rather
      // than going quiet.
      anIngredient(
        'ground beef',
        amount: 450,
        unit: Units.gram,
        foodId: 'f-beef',
      ),
      anIngredient('kidney beans', amount: 2),
    ],
  ),
];

List<Food> galleryFoods() => <Food>[
  // The two the logging sheet scenes pick, first in the list on purpose. The
  // picker is a lazy list, so reaching a food further down means scrolling —
  // and scrolling a draggable sheet drags it open on the way, which pictures
  // the sheet at a height nobody chose.
  //
  // One serving, and it is a weight. The sheet has two arrangements for the
  // row above the stepper and this is the one nothing else in the gallery
  // reaches: a single serving still has to say what it is, because "1" on its
  // own could be a fillet or 170 g.
  aFood(
    'Chicken breast, roasted',
    id: 'f-chicken',
    servingOptions: <ServingOption>[
      aServing(
        amount: 170,
        unit: Units.gram,
        label: '170 g',
        macros: const Macros(kcal: 281, proteinG: 53, carbG: 0, fatG: 6),
      ),
    ],
  ),
  // And the other arrangement: several servings of the same kind, which is
  // the only case the sheet offers a picker for. All weights deliberately —
  // the sheet drops any option it cannot express as a multiple of the default
  // one, so a spoon measured by volume would silently not appear.
  aFood(
    'Peanut butter, smooth',
    id: 'f-pb',
    brand: 'Whole Earth',
    servingOptions: <ServingOption>[
      aServing(
        amount: 32,
        unit: Units.gram,
        label: '2 tbsp (32 g)',
        macros: const Macros(kcal: 191, proteinG: 8, carbG: 6, fatG: 16),
      ),
      aServing(
        amount: 100,
        unit: Units.gram,
        label: '100 g',
        macros: const Macros(kcal: 597, proteinG: 25, carbG: 20, fatG: 51),
      ),
      aServing(
        amount: 340,
        unit: Units.gram,
        label: '1 jar (340 g)',
        macros: const Macros(kcal: 2030, proteinG: 85, carbG: 68, fatG: 173),
      ),
    ],
  ),
  aFoodPer100g(
    'Greek yogurt, 0%',
    kcal: 59,
    protein: 10,
    carbs: 4,
    id: 'f-yog',
  ),
  aFoodPer100g(
    'Rolled oats',
    kcal: 379,
    protein: 13,
    carbs: 68,
    fat: 7,
    id: 'f-oats',
  ),
  aFoodPer100g(
    'Ground beef, 80/20',
    kcal: 254,
    protein: 17,
    carbs: 0,
    fat: 20,
    id: 'f-beef',
  ),
  aFood(
    'Burrito bowl · chicken, brown rice, black beans',
    id: 'f-bowl',
    brand: 'Chipotle Mexican Grill',
    source: FoodSource.restaurant,
    menuGroup: 'Burrito bowls',
    servingOptions: <ServingOption>[
      aServing(
        amount: 1,
        unit: Units.item,
        label: '1 bowl',
        macros: const Macros(kcal: 630, proteinG: 44, carbG: 66, fatG: 20),
      ),
    ],
  ),
];

/// One row off a pasted nutrition sheet.
///
/// [order] is the position on that sheet, which is what
/// `RestaurantMenu.itemsFor` sorts by — so the fixture is laid out here in the
/// order the builder will draw it, and moving an item down the list is a
/// matter of moving its number.
Food _menuItem(
  String name, {
  required int order,
  required String section,
  required double kcal,
  double proteinG = 0,
  double carbG = 0,
  double fatG = 0,
  num amount = 4,
  Unit? unit,
}) => aFood(
  name,
  id: 'f-chopt-$order',
  brand: 'Chopt Creative Salad Co.',
  source: FoodSource.restaurant,
  menuGroup: section,
  menuOrder: order,
  servingOptions: <ServingOption>[
    aServing(
      amount: amount,
      unit: unit ?? Units.ounce,
      macros: Macros(kcal: kcal, proteinG: proteinG, carbG: carbG, fatG: fatG),
    ),
  ],
);

/// A whole chain menu — forty-four rows in six sections.
///
/// Long on purpose. Every other restaurant fixture in the suite is three or
/// four items, which is a size at which no menu screen can be wrong: the
/// review's complaint is that finding the guacamole means travelling past
/// everything else, and a four-row menu is a picture of that complaint being
/// false. Guacamole is deliberately the forty-third row of forty-four, under
/// Toppings, where a real sheet would put it.
///
/// **Invented.** The chain is real; these numbers are not, and nothing here
/// was read off a published nutrition sheet. It is a fixture for judging a
/// layout, and no figure in it is evidence about anybody's lunch.
List<Food> choptMenu() => <Food>[
  _menuItem(
    'Harvest Bowl',
    order: 1,
    section: 'Warm bowls',
    kcal: 690,
    proteinG: 27,
    carbG: 74,
    fatG: 32,
    amount: 1,
    unit: Units.item,
  ),
  _menuItem(
    'Spicy Chicken Tinga Bowl',
    order: 2,
    section: 'Warm bowls',
    kcal: 640,
    proteinG: 38,
    carbG: 58,
    fatG: 27,
    amount: 1,
    unit: Units.item,
  ),
  _menuItem(
    'Miso Ginger Salmon Bowl',
    order: 3,
    section: 'Warm bowls',
    kcal: 720,
    proteinG: 36,
    carbG: 61,
    fatG: 38,
    amount: 1,
    unit: Units.item,
  ),
  _menuItem(
    'Buffalo Chicken Warm Bowl',
    order: 4,
    section: 'Warm bowls',
    kcal: 760,
    proteinG: 41,
    carbG: 55,
    fatG: 42,
    amount: 1,
    unit: Units.item,
  ),
  _menuItem(
    'Chimichurri Steak Bowl',
    order: 5,
    section: 'Warm bowls',
    kcal: 810,
    proteinG: 44,
    carbG: 59,
    fatG: 45,
    amount: 1,
    unit: Units.item,
  ),
  _menuItem(
    'Sweet Potato & Farro Bowl',
    order: 6,
    section: 'Warm bowls',
    kcal: 580,
    proteinG: 16,
    carbG: 82,
    fatG: 21,
    amount: 1,
    unit: Units.item,
  ),
  _menuItem(
    'Kale Caesar',
    order: 7,
    section: 'Chopped salads',
    kcal: 520,
    proteinG: 21,
    carbG: 24,
    fatG: 38,
    amount: 1,
    unit: Units.item,
  ),
  _menuItem(
    'Mexican Caesar',
    order: 8,
    section: 'Chopped salads',
    kcal: 610,
    proteinG: 26,
    carbG: 31,
    fatG: 43,
    amount: 1,
    unit: Units.item,
  ),
  _menuItem(
    'Santa Fe Chopped',
    order: 9,
    section: 'Chopped salads',
    kcal: 660,
    proteinG: 34,
    carbG: 44,
    fatG: 37,
    amount: 1,
    unit: Units.item,
  ),
  _menuItem(
    'Palm Beach Chopped',
    order: 10,
    section: 'Chopped salads',
    kcal: 540,
    proteinG: 29,
    carbG: 36,
    fatG: 28,
    amount: 1,
    unit: Units.item,
  ),
  _menuItem(
    'Cobb, no blue cheese',
    order: 11,
    section: 'Chopped salads',
    kcal: 590,
    proteinG: 38,
    carbG: 18,
    fatG: 41,
    amount: 1,
    unit: Units.item,
  ),
  _menuItem(
    'Falafel & Feta Chopped',
    order: 12,
    section: 'Chopped salads',
    kcal: 630,
    proteinG: 22,
    carbG: 52,
    fatG: 36,
    amount: 1,
    unit: Units.item,
  ),
  _menuItem(
    'Thai Crunch',
    order: 13,
    section: 'Chopped salads',
    kcal: 570,
    proteinG: 24,
    carbG: 47,
    fatG: 31,
    amount: 1,
    unit: Units.item,
  ),
  _menuItem(
    'Build your own chopped salad',
    order: 14,
    section: 'Chopped salads',
    kcal: 180,
    proteinG: 6,
    carbG: 22,
    fatG: 7,
    amount: 1,
    unit: Units.item,
  ),
  _menuItem(
    'Romaine',
    order: 15,
    section: 'Greens & grains',
    kcal: 15,
    proteinG: 1,
    carbG: 3,
  ),
  _menuItem(
    'Baby kale',
    order: 16,
    section: 'Greens & grains',
    kcal: 25,
    proteinG: 2,
    carbG: 4,
  ),
  _menuItem(
    'Spinach & arugula',
    order: 17,
    section: 'Greens & grains',
    kcal: 20,
    proteinG: 2,
    carbG: 3,
  ),
  _menuItem(
    'Warm wild rice',
    order: 18,
    section: 'Greens & grains',
    kcal: 190,
    proteinG: 5,
    carbG: 40,
    fatG: 2,
  ),
  _menuItem(
    'Cilantro-lime brown rice',
    order: 19,
    section: 'Greens & grains',
    kcal: 210,
    proteinG: 4,
    carbG: 44,
    fatG: 3,
  ),
  _menuItem(
    'Farro',
    order: 20,
    section: 'Greens & grains',
    kcal: 230,
    proteinG: 8,
    carbG: 47,
    fatG: 2,
  ),
  _menuItem(
    'Grilled chicken',
    order: 21,
    section: 'Proteins',
    kcal: 180,
    proteinG: 32,
    fatG: 6,
  ),
  _menuItem(
    'Spicy chicken tinga',
    order: 22,
    section: 'Proteins',
    kcal: 220,
    proteinG: 29,
    carbG: 4,
    fatG: 10,
  ),
  _menuItem(
    'Falafel',
    order: 23,
    section: 'Proteins',
    kcal: 260,
    proteinG: 9,
    carbG: 26,
    fatG: 14,
  ),
  _menuItem(
    'Miso ginger salmon',
    order: 24,
    section: 'Proteins',
    kcal: 290,
    proteinG: 28,
    carbG: 6,
    fatG: 17,
  ),
  _menuItem(
    'Chimichurri steak',
    order: 25,
    section: 'Proteins',
    kcal: 310,
    proteinG: 34,
    carbG: 2,
    fatG: 19,
  ),
  _menuItem(
    'Braised beef',
    order: 26,
    section: 'Proteins',
    kcal: 340,
    proteinG: 31,
    carbG: 3,
    fatG: 23,
  ),
  _menuItem(
    'Crispy tofu',
    order: 27,
    section: 'Proteins',
    kcal: 200,
    proteinG: 14,
    carbG: 9,
    fatG: 13,
  ),
  _menuItem(
    'Mexican Caesar dressing',
    order: 28,
    section: 'Dressings',
    kcal: 190,
    proteinG: 2,
    carbG: 3,
    fatG: 19,
    amount: 2,
  ),
  _menuItem(
    'Spicy chipotle ranch',
    order: 29,
    section: 'Dressings',
    kcal: 210,
    proteinG: 1,
    carbG: 4,
    fatG: 22,
    amount: 2,
  ),
  _menuItem(
    'Sesame ginger vinaigrette',
    order: 30,
    section: 'Dressings',
    kcal: 160,
    carbG: 9,
    fatG: 14,
    amount: 2,
  ),
  _menuItem(
    'Lemon tahini',
    order: 31,
    section: 'Dressings',
    kcal: 180,
    proteinG: 3,
    carbG: 6,
    fatG: 16,
    amount: 2,
  ),
  _menuItem(
    'Red wine vinaigrette',
    order: 32,
    section: 'Dressings',
    kcal: 120,
    carbG: 3,
    fatG: 12,
    amount: 2,
  ),
  _menuItem(
    'Avocado green goddess',
    order: 33,
    section: 'Dressings',
    kcal: 170,
    proteinG: 2,
    carbG: 5,
    fatG: 16,
    amount: 2,
  ),
  _menuItem(
    'Balsamic, on the side',
    order: 34,
    section: 'Dressings',
    kcal: 110,
    carbG: 6,
    fatG: 10,
    amount: 2,
  ),
  _menuItem(
    'Roasted sweet potato',
    order: 35,
    section: 'Toppings',
    kcal: 120,
    proteinG: 2,
    carbG: 27,
  ),
  _menuItem(
    'Sweet corn & tomato salsa',
    order: 36,
    section: 'Toppings',
    kcal: 70,
    proteinG: 2,
    carbG: 15,
    fatG: 1,
  ),
  _menuItem(
    'Pickled red onion',
    order: 37,
    section: 'Toppings',
    kcal: 20,
    carbG: 5,
    amount: 1,
  ),
  _menuItem(
    'Cotija cheese',
    order: 38,
    section: 'Toppings',
    kcal: 110,
    proteinG: 7,
    carbG: 1,
    fatG: 9,
    amount: 1,
  ),
  _menuItem(
    'Spicy broccoli',
    order: 39,
    section: 'Toppings',
    kcal: 90,
    proteinG: 4,
    carbG: 10,
    fatG: 4,
  ),
  _menuItem(
    'Crispy shallots',
    order: 40,
    section: 'Toppings',
    kcal: 130,
    proteinG: 1,
    carbG: 9,
    fatG: 10,
    amount: 1,
  ),
  _menuItem(
    'Toasted almonds',
    order: 41,
    section: 'Toppings',
    kcal: 170,
    proteinG: 6,
    carbG: 6,
    fatG: 15,
    amount: 1,
  ),
  _menuItem(
    'Feta',
    order: 42,
    section: 'Toppings',
    kcal: 100,
    proteinG: 6,
    carbG: 2,
    fatG: 8,
    amount: 1,
  ),
  // The one everybody is looking for: the forty-third row of forty-four, at
  // the bottom of the last section. Its position is the point of the fixture.
  _menuItem(
    'Guacamole',
    order: 43,
    section: 'Toppings',
    kcal: 150,
    proteinG: 2,
    carbG: 8,
    fatG: 13,
    amount: 2,
  ),
  _menuItem(
    'Tortilla chips',
    order: 44,
    section: 'Toppings',
    kcal: 140,
    proteinG: 2,
    carbG: 18,
    fatG: 7,
    amount: 1,
  ),
];

/// Two more chains, a couple of rows each.
///
/// Nothing on these menus is picked by any scene; they exist so the first
/// stage of the builder is a *list* rather than a pair. A household that has
/// pasted one menu is a first-run state, and the screen already has a scene
/// for that in its own right — what nobody had a picture of is the ordinary
/// case, four places you eat, and whether choosing between them reads.
///
/// Invented, like [choptMenu], and for the same reason.
List<Food> otherRestaurants() => <Food>[
  aFood(
    'Guacamole & Chips',
    id: 'f-sg-1',
    brand: 'Sweetgreen',
    source: FoodSource.restaurant,
    menuGroup: 'Sides',
    menuOrder: 1,
    servingOptions: <ServingOption>[
      aServing(
        amount: 1,
        unit: Units.item,
        label: '1 side',
        macros: const Macros(kcal: 340, proteinG: 4, carbG: 30, fatG: 24),
      ),
    ],
  ),
  aFood(
    'Harvest Bowl',
    id: 'f-sg-2',
    brand: 'Sweetgreen',
    source: FoodSource.restaurant,
    menuGroup: 'Warm bowls',
    menuOrder: 2,
    servingOptions: <ServingOption>[
      aServing(
        amount: 1,
        unit: Units.item,
        label: '1 bowl',
        macros: const Macros(kcal: 705, proteinG: 30, carbG: 66, fatG: 36),
      ),
    ],
  ),
  aFood(
    'Charred Chicken & Sweet Potato',
    id: 'f-dig-1',
    brand: 'Dig — the one on Fulton St',
    source: FoodSource.restaurant,
    menuGroup: 'Bowls',
    menuOrder: 1,
    servingOptions: <ServingOption>[
      aServing(
        amount: 1,
        unit: Units.item,
        label: '1 bowl',
        macros: const Macros(kcal: 620, proteinG: 41, carbG: 58, fatG: 22),
      ),
    ],
  ),
];

/// A day with one meal eaten and one still planned, which is the state the
/// day screen is actually looked at in.
List<MealPlanEntry> galleryEntries(DateTime day) => <MealPlanEntry>[
  // First on the day, and here so that the section is reviewed with
  // something in it rather than only in its empty state.
  const MealPlanEntry(
    id: 'e-preworkout',
    dayId: 'day-1',
    slot: MealSlot.preworkout,
    refType: PlanRefType.food,
    refId: 'f-yog',
    servings: 0.5,
  ),
  MealPlanEntry(
    id: 'e-breakfast',
    dayId: 'day-1',
    slot: MealSlot.breakfast,
    refType: PlanRefType.food,
    refId: 'f-yog',
    servings: 1.7,
    isPlanned: false,
    isLogged: true,
    loggedAt: day,
    macroSnapshot: MacroSnapshot(
      macros: const Macros(kcal: 100, proteinG: 17, carbG: 6, fatG: 0),
      servings: 1.7,
      capturedAt: day,
      // The name the food had when it was logged, which is what a
      // snapshot label is. It held '170 g' — a portion — and every
      // render of the day drew a weight where the dish should be.
      label: 'Greek yogurt, 0%',
    ),
  ),
  const MealPlanEntry(
    id: 'e-lunch',
    dayId: 'day-1',
    slot: MealSlot.lunch,
    refType: PlanRefType.recipe,
    refId: 'r-oats',
    servings: 1,
  ),
];

/// A week with seven days that differ from each other (review §7.2).
///
/// The point of the week screen is comparison, and until this existed there
/// was nothing to compare: `weekEntriesProvider` was overridden with an empty
/// map in every test and every render, so the screen had only ever been drawn
/// with nothing on it. Every state §7.2 asks the week to tell apart is here,
/// keyed to [days] (Monday first):
///
/// * **Mon, Tue, Wed, Thu** — logged, and to different totals, so a row can
///   be over on one day and under on another.
/// * **Fri** — planned but nothing logged yet. A projection, not a result.
/// * **Sat** — a day with entries deliberately logged as nothing, which is not
///   the same fact as a day nobody touched.
/// * **Sun** — untouched. In a week whose Thursday is today, it is also in the
///   future, and §7.2 is explicit that a future day is not a failure.
Map<DateTime, List<MealPlanEntry>> galleryWeek(DateTime today) {
  final List<DateTime> days = weekOf(today);

  MealPlanEntry logged(
    DateTime day,
    MealSlot slot,
    String id,
    Macros macros, {
    double servings = 1,
    String label = '1 serving',
  }) => MealPlanEntry(
    id: '$id-${day.day}',
    dayId: 'day-${day.day}',
    slot: slot,
    refType: PlanRefType.food,
    refId: 'f-yog',
    servings: servings,
    isPlanned: false,
    isLogged: true,
    loggedAt: day,
    macroSnapshot: MacroSnapshot(
      macros: macros,
      servings: servings,
      capturedAt: day,
      label: label,
    ),
  );

  /// A day's worth: breakfast, lunch and dinner scaled from one shape, so the
  /// seven days differ by amount rather than by being seven unrelated lists.
  List<MealPlanEntry> aDay(DateTime day, double of) => <MealPlanEntry>[
    logged(
      day,
      MealSlot.breakfast,
      'e-b',
      Macros(kcal: 420 * of, proteinG: 32 * of, carbG: 44 * of, fatG: 12 * of),
      label: 'Greek yogurt, 0%',
    ),
    logged(
      day,
      MealSlot.lunch,
      'e-l',
      Macros(kcal: 640 * of, proteinG: 46 * of, carbG: 58 * of, fatG: 22 * of),
    ),
    logged(
      day,
      MealSlot.dinner,
      'e-d',
      Macros(kcal: 780 * of, proteinG: 58 * of, carbG: 62 * of, fatG: 30 * of),
    ),
  ];

  return <DateTime, List<MealPlanEntry>>{
    days[0]: aDay(days[0], 1.0),
    days[1]: aDay(days[1], 1.18),
    days[2]: aDay(days[2], 0.74),
    days[3]: aDay(days[3], 0.55),
    // Planned, not logged: tomorrow's dinner is on the plan and has cost
    // nothing yet.
    days[4]: <MealPlanEntry>[
      MealPlanEntry(
        id: 'e-planned-${days[4].day}',
        dayId: 'day-${days[4].day}',
        slot: MealSlot.dinner,
        refType: PlanRefType.recipe,
        refId: 'r-chilli',
        servings: 1,
      ),
    ],
    // Logged as nothing, which is a statement. An untouched day is not.
    days[5]: <MealPlanEntry>[
      logged(days[5], MealSlot.breakfast, 'e-zero', Macros.zero, label: 'none'),
    ],
    days[6]: const <MealPlanEntry>[],
  };
}

/// One line of the shopping fixture.
///
/// [store] is the shop the line is tagged with, which is the only thing the
/// screen groups by — it has no notion of an aisle. Empty means untagged, and
/// those sort to the bottom under "Anywhere".
ShoppingLine _line(
  String name, {
  required int order,
  String store = '',
  List<Quantity> planned = const <Quantity>[],
  Quantity? wanted,
  Quantity? onHand,
  bool checked = false,
  bool manual = false,
  bool unquantified = false,
  List<String> from = const <String>[],
}) => ShoppingLine(
  key: name.toLowerCase().replaceAll(' ', '-'),
  name: name,
  planned: planned,
  wanted: wanted,
  onHand: onHand,
  checked: checked,
  storeTag: store.isEmpty ? null : store,
  isManual: manual,
  hasUnquantified: unquantified,
  sortOrder: order,
  sourceRecipeIds: from,
);

/// A shop's worth of list: sixteen lines, three groups, four already ticked.
///
/// Sized and shaped like the list the complaint is about rather than like a
/// test's two rows. It carries every arrangement a line has — an amount
/// changed by hand, a cupboard amount subtracted, two units that cannot be
/// reconciled, a line with no amount at all, and two items no recipe asked
/// for — so a redesign is judged against all of them at once instead of
/// against the easy one.
///
/// **Invented**, like the rest of this file. Nothing here was on anybody's
/// actual list.
List<ShoppingLine> galleryShoppingLines() => <ShoppingLine>[
  // Costco: the bulk half of the shop.
  _line(
    'Ground beef',
    order: 0,
    store: 'Costco',
    planned: <Quantity>[Quantity.of(1.5, Units.pound)],
    // Bought in packets, so the number to buy is not the number the recipes
    // add up to — the case the edit pencil exists for.
    wanted: Quantity.of(2, Units.pound),
    from: <String>['r-lasagne', 'r-chilli'],
  ),
  _line(
    'Chicken breast',
    order: 1,
    store: 'Costco',
    planned: <Quantity>[Quantity.of(3, Units.pound)],
    checked: true,
  ),
  _line(
    'Rolled oats',
    order: 2,
    store: 'Costco',
    planned: <Quantity>[Quantity.of(1600, Units.gram)],
    from: <String>['r-oats'],
  ),
  _line(
    'Greek yogurt, 0%',
    order: 3,
    store: 'Costco',
    planned: <Quantity>[Quantity.of(1020, Units.gram)],
  ),
  // Trader Joe's: the weekly half.
  _line(
    'Lasagne sheets',
    order: 4,
    store: "Trader Joe's",
    planned: <Quantity>[Quantity.of(12, Units.item)],
    from: <String>['r-lasagne'],
  ),
  _line(
    'Whole milk',
    order: 5,
    store: "Trader Joe's",
    planned: <Quantity>[Quantity.of(1200, Units.millilitre)],
    // Half of it is already in the fridge, so the shop needs the rest.
    onHand: Quantity.of(500, Units.millilitre),
    from: <String>['r-lasagne'],
  ),
  _line(
    'Parmesan, grated',
    order: 6,
    store: "Trader Joe's",
    planned: <Quantity>[Quantity.of(200, Units.gram)],
    checked: true,
  ),
  _line(
    'Baby spinach',
    order: 7,
    store: "Trader Joe's",
    planned: <Quantity>[Quantity.of(2, Units.package)],
  ),
  // Anywhere: everything no shop was named for, which is most of a real list.
  _line(
    'Kidney beans',
    order: 8,
    planned: <Quantity>[Quantity.of(4, Units.can)],
    from: <String>['r-chilli'],
  ),
  _line(
    'Crushed tomatoes',
    order: 9,
    planned: <Quantity>[Quantity.of(2, Units.can)],
    from: <String>['r-chilli'],
  ),
  _line(
    'Yellow onion',
    order: 10,
    planned: <Quantity>[Quantity.of(5, Units.item)],
  ),
  // A recipe called for three cloves and another just said "garlic", so the
  // total understates it and the line has to say so.
  _line(
    'Garlic',
    order: 11,
    planned: <Quantity>[Quantity.of(3, Units.clove)],
    unquantified: true,
  ),
  _line(
    'Blueberries',
    order: 12,
    planned: <Quantity>[Quantity.of(2, Units.container)],
    checked: true,
    from: <String>['r-oats'],
  ),
  // Two units with no density between them, which §5.7 says to show side by
  // side rather than guess at. It has no single amount, so the tick is the
  // only thing that can be said about it.
  _line(
    'Butter',
    order: 13,
    planned: <Quantity>[
      Quantity.of(2, Units.tbsp),
      Quantity.of(50, Units.gram),
    ],
  ),
  // The two nobody planned. A rebuild cannot take them off, and — worth
  // seeing in the picture — nothing on the row says they were added by hand.
  _line('Coffee beans', order: 14, manual: true),
  _line('Paper towels', order: 15, manual: true, checked: true),
];

/// The surfaces §9.1 asks for, plus the two states that catch most layout
/// problems: dark, and a small phone at enlarged text.
///
/// And the two that only exist as a *before* picture: a past day, and the
/// logging sheet. Both are surfaces a redesign has to be judged against and
/// neither was drawn, so the review had nothing to compare its proposals to.
const List<Scene> scenes = <Scene>[
  Scene(name: 'today', target: LaunchTarget.today),
  // First use, which no other scene is: an empty library, below the meals,
  // where the getting-started card lives (review N19).
  Scene(name: 'today-first-use', target: LaunchTarget.today, firstUse: true),
  Scene(
    name: 'today-first-use-dark',
    target: LaunchTarget.today,
    firstUse: true,
    brightness: Brightness.dark,
  ),
  Scene(
    name: 'today-first-use-small-3x',
    target: LaunchTarget.today,
    firstUse: true,
    size: Size(320, 568),
    textScale: 3,
  ),
  Scene(
    name: 'today-without-targets',
    target: LaunchTarget.today,
    withTargets: false,
  ),
  Scene(
    name: 'today-without-targets-dark',
    target: LaunchTarget.today,
    brightness: Brightness.dark,
    withTargets: false,
  ),
  Scene(
    name: 'today-without-targets-large-text',
    target: LaunchTarget.today,
    size: Size(320, 568),
    textScale: 2.0,
    withTargets: false,
  ),
  Scene(
    name: 'today-without-targets-details',
    target: LaunchTarget.today,
    withTargets: false,
    taps: <String>['Nutrition details'],
  ),
  Scene(
    name: 'log-picker-favorites',
    target: LaunchTarget.today,
    loggingShortcuts: true,
    taps: <String>['Add to breakfast'],
  ),
  Scene(
    name: 'log-picker-favorites-large-text',
    target: LaunchTarget.today,
    loggingShortcuts: true,
    size: Size(320, 640),
    textScale: 2.0,
    taps: <String>['Add to breakfast'],
  ),
  Scene(
    name: 'log-sheet-future',
    target: LaunchTarget.today,
    dayOffset: 2,
    taps: <String>['Add to breakfast', 'Greek yogurt, 0%'],
  ),
  // The same screen, three days back. Its own scene because the day view is
  // not one screen: everything on it is supposed to follow the date in the
  // header, and a redesign judged only against today cannot show whether it
  // does.
  //
  // What it shows is the *chrome* following the date, and only that. The
  // meals are the same fixtures as every other scene — `galleryEntries`
  // keys them to `day-1` and the harness hands them to whichever date is
  // asked for — so this is not a picture of a past day's own food, and
  // nothing here has been exercised against a day that is empty or
  // differently full. Said out loud because a design artefact that is partly
  // invented has to say which part.
  Scene(name: 'day-past', target: LaunchTarget.today, dayOffset: -3),
  Scene(
    name: 'today-dark',
    target: LaunchTarget.today,
    brightness: Brightness.dark,
  ),
  Scene(
    name: 'today-large-text',
    target: LaunchTarget.today,
    size: Size(320, 568),
    textScale: 2.0,
  ),
  Scene(name: 'home', target: LaunchTarget.home),
  // The three rooms that are walkable and not furnished (spec §11). Reached
  // by pressing a card on the launcher rather than by a launch target,
  // because `LaunchTarget.section` needs a section from the registry and this
  // list is const.
  //
  // House is the one worth having a picture of: it has a single tab, so
  // it is the only room in the app that draws no tab bar at all.
  Scene(
    name: 'fitness-today',
    target: LaunchTarget.home,
    taps: <String>['Fitness'],
  ),
  Scene(
    name: 'health-numbers',
    target: LaunchTarget.home,
    taps: <String>['Health'],
  ),
  // The thermostat, with a house behind it. Drawn against a fixture rather
  // than against nothing: the tab used to hold a placeholder and now holds a
  // real screen, which without a linked account is two lines saying so — a
  // true picture of an unconfigured build and a useless one of the feature.
  Scene(
    name: 'the-house',
    target: LaunchTarget.home,
    taps: <String>['House'],
    thermostats: true,
  ),
  // And at three times the text on a small phone, where two thermostats'
  // worth of controls is the most this screen ever has to give way on.
  Scene(
    name: 'the-house-large-text',
    target: LaunchTarget.home,
    taps: <String>['House'],
    thermostats: true,
    size: Size(320, 568),
    textScale: 3.0,
  ),
  Scene(name: 'recipes', taps: <String>['Recipes']),
  Scene(
    name: 'recipes-desktop',
    taps: <String>['Recipes'],
    size: Size(1280, 900),
  ),
  // The pane with something in it. The scene above is the state the library
  // opens in — nothing chosen — and a picture of the empty half is not a
  // picture of the layout.
  Scene(
    name: 'recipes-desktop-open',
    taps: <String>['Recipes', 'Weeknight chilli'],
    size: Size(1280, 900),
  ),
  Scene(name: 'foods', taps: <String>['Foods']),
  // The empty list, which since §5.7 was amended is the app asking which of
  // the two ways in you want rather than a date picker and a Build button.
  Scene(name: 'shopping', taps: <String>['Shopping']),
  // And the sheet that is now the primary way a list gets filled. Reached by
  // pressing what a person presses: it is a modal, so no launch target opens
  // it, and it had no picture at all.
  Scene(name: 'shopping-add', taps: <String>['Shopping', 'Add item']),
  // The same tab with a shop's worth of list on it, which is the state the
  // screen is actually used in and the one nothing had a picture of. The
  // empty scene above cannot show the complaint: with no lines, the setup
  // card sitting above them is the only thing there is.
  Scene(name: 'shopping-list', shoppingList: true, taps: <String>['Shopping']),
  Scene(
    name: 'shopping-list-dark',
    shoppingList: true,
    brightness: Brightness.dark,
    taps: <String>['Shopping'],
  ),
  Scene(
    name: 'shopping-list-all',
    shoppingList: true,
    taps: <String>['Shopping', 'All'],
  ),
  // A small phone at double text, where the setup card's cost is at its
  // worst: it grows with the type and the list starts below it either way.
  Scene(
    name: 'shopping-list-large-text',
    shoppingList: true,
    size: Size(320, 640),
    textScale: 2.0,
    taps: <String>['Shopping'],
  ),
  // And a desktop window, where the same card is stretched across 1280pt of
  // width for the sake of a date and a switch.
  Scene(
    name: 'shopping-list-desktop',
    shoppingList: true,
    size: Size(1280, 900),
    taps: <String>['Shopping'],
  ),
  Scene(
    name: 'shopping-list-3x',
    shoppingList: true,
    size: Size(320, 568),
    textScale: 3,
    taps: <String>['Shopping'],
  ),
  Scene(
    name: 'shopping-more',
    shoppingList: true,
    taps: <String>['Shopping', 'More'],
  ),
  Scene(
    name: 'shopping-more-3x',
    shoppingList: true,
    size: Size(320, 568),
    textScale: 3,
    taps: <String>['Shopping', 'More'],
  ),
  Scene(
    name: 'shopping-help-3x',
    shoppingList: true,
    size: Size(320, 568),
    textScale: 3,
    taps: <String>['Shopping', 'More', 'List help'],
  ),
  Scene(
    name: 'shopping-export',
    shoppingList: true,
    taps: <String>['Shopping', 'More', 'Share or export'],
  ),
  Scene(
    name: 'shopping-export-3x',
    shoppingList: true,
    size: Size(320, 568),
    textScale: 3,
    taps: <String>['Shopping', 'More', 'Share or export'],
  ),
  Scene(
    name: 'shopping-amount',
    shoppingList: true,
    taps: <String>['Shopping', '2 lb'],
  ),
  Scene(
    name: 'shopping-amount-3x',
    shoppingList: true,
    size: Size(320, 568),
    textScale: 3,
    taps: <String>['Shopping', '2 lb'],
  ),
  Scene(
    name: 'shopping-resolved',
    shoppingResolved: true,
    taps: <String>['Shopping'],
  ),
  Scene(
    name: 'shopping-resolved-3x',
    shoppingResolved: true,
    size: Size(320, 568),
    textScale: 3,
    taps: <String>['Shopping'],
  ),
  Scene(
    name: 'shopping-resolved-all',
    shoppingResolved: true,
    taps: <String>['Shopping', 'All'],
  ),
  // The sheet every logged meal goes through, in both of its arrangements.
  // Reached by pressing what a person presses, because it is a modal over the
  // day screen and no launch target can open it.
  Scene(
    name: 'log-sheet-mass',
    target: LaunchTarget.today,
    taps: <String>['Add to breakfast', 'Chicken breast, roasted'],
  ),
  Scene(
    name: 'log-sheet-servings',
    target: LaunchTarget.today,
    taps: <String>['Add to lunch', 'Peanut butter, smooth'],
  ),
  // The restaurant flow, in the four states the redesign had to answer for.
  // All four carry [choptMenu], because the complaint the redesign is about
  // is a property of a long menu and invisible on a short one — and these
  // keep the same names as the review's baseline PNGs so the pair can be
  // held up side by side.
  //
  // Reached by pressing what a person presses — Recipes, Add, Build what you
  // ordered — because `/recipe/eat-out` is a pushed route and no launch
  // target opens it. The stage names changed with the flow: "Eat out" is now
  // "Build what you ordered", and a chain's items are a stage of their own
  // rather than every chain's items at once (S17/S18).
  Scene(
    name: 'eat-out-restaurants',
    longMenu: true,
    taps: <String>['Recipes', 'Add', 'Build what you ordered'],
  ),
  Scene(
    name: 'eat-out-menu',
    longMenu: true,
    taps: <String>[
      'Recipes',
      'Add',
      'Build what you ordered',
      'Chopt Creative Salad Co.',
    ],
  ),
  // A salad and two things on it, which is what somebody actually orders —
  // and it takes three taps spread over thirty-six rows to say so.
  //
  // The order matters and so does the ending. `pressLabel` aligns whatever it
  // presses to the top of the viewport, so the *last* tap decides where the
  // list is standing when the shutter goes; and a lazy list drops what it has
  // scrolled past, so pressing back up the menu cannot be done at all. Ending
  // on the last two rows is what puts more than one pick in frame: the list
  // is already against its own end, so the scroll clamps and the rows above
  // stay where they are.
  //
  // What no arrangement of this scene can show is the first pick alongside
  // the last two. Thirty-six rows apart, they do not fit on a phone, and that
  // is a property of the screen rather than of the fixture.
  Scene(
    name: 'eat-out-picked',
    longMenu: true,
    taps: <String>[
      'Recipes',
      'Add',
      'Build what you ordered',
      'Chopt Creative Salad Co.',
      // The builder is a deliberate second route off the item stage now,
      // rather than the only thing a chain's menu can do.
      'Build an order with several items',
      'Kale Caesar',
      'Guacamole',
      'Tortilla chips',
    ],
  ),
  // The repair queue, which has no "before" — it is the screen N04 asks for
  // and there was nothing in its place. The gallery recipes carry unmatched
  // lines, which is what makes it worth a picture at all.
  Scene(name: 'repair', taps: <String>['Recipes', 'More', 'Nutrition repair']),
  Scene(
    name: 'repair-large-text',
    size: Size(320, 568),
    textScale: 2.0,
    taps: <String>['Recipes', 'More', 'Nutrition repair'],
  ),
  // Week, which the review calls a day selector rather than a comparison
  // (§7.2): "comparing seven days takes repeated selection and scrolling".
  Scene(
    name: 'week',
    target: LaunchTarget.today,
    taps: <String>['Week', 'Nutrition'],
  ),
  Scene(
    name: 'week-dark',
    target: LaunchTarget.today,
    brightness: Brightness.dark,
    taps: <String>['Week', 'Nutrition'],
  ),
  Scene(
    name: 'week-large-text',
    target: LaunchTarget.today,
    size: Size(320, 568),
    textScale: 2.0,
    taps: <String>['Week', 'Nutrition'],
  ),
  Scene(
    name: 'week-desktop',
    target: LaunchTarget.today,
    size: Size(1280, 900),
    taps: <String>['Week', 'Nutrition'],
  ),
  // Settings, which the review calls "a long expanded page [that] exposes
  // every option at once" (§7.8). One viewport is all a frame can hold, so
  // what these show is the top of it; how far it runs below the fold is a
  // number, and `settings_length_test.dart` measures it.
  Scene(name: 'settings', taps: <String>['Settings']),
  Scene(
    name: 'settings-dark',
    brightness: Brightness.dark,
    taps: <String>['Settings'],
  ),
  Scene(
    name: 'settings-large-text',
    size: Size(320, 568),
    textScale: 2.0,
    taps: <String>['Settings'],
  ),
  Scene(
    name: 'settings-desktop',
    size: Size(1280, 900),
    taps: <String>['Settings'],
  ),
  // A small phone at double text, which is where a list with no way to jump
  // costs the most: the same forty-four rows, four or five of them on screen.
  Scene(
    name: 'eat-out-menu-large-text',
    longMenu: true,
    size: Size(320, 640),
    textScale: 2.0,
    taps: <String>[
      'Recipes',
      'Add',
      'Build what you ordered',
      'Chopt Creative Salad Co.',
    ],
  ),
];
