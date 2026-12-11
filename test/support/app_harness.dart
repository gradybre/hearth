import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/providers.dart';
import 'package:hearth/app/shell/destinations.dart';
import 'package:hearth/app/shell/launch_target.dart';
import 'package:hearth/app/shell/sections.dart';
import 'package:hearth/app/sync_controller.dart';
import 'package:hearth/data/adapters/archive_file_share.dart';
import 'package:hearth/data/adapters/data_export.dart';
import 'package:hearth/data/adapters/food_data_archive.dart';
import 'package:hearth/data/adapters/label_reader.dart';
import 'package:hearth/data/adapters/menu_reader.dart';
import 'package:hearth/data/adapters/nutrition_lookup.dart';
import 'package:hearth/data/adapters/nutrition_source.dart';
import 'package:hearth/data/adapters/pdf_pages.dart';
import 'package:hearth/data/adapters/photo_picker.dart';
import 'package:hearth/data/adapters/platform_shared_content.dart';
import 'package:hearth/data/adapters/recipe_ai.dart';
import 'package:hearth/data/adapters/recipe_icon.dart';
import 'package:hearth/data/adapters/shared_content.dart';
import 'package:hearth/data/adapters/shopping_assistant.dart';
import 'package:hearth/data/adapters/thermostat.dart';
import 'package:hearth/data/auth/local_auth_gateway.dart';
import 'package:hearth/data/local/collection_store.dart';
import 'package:hearth/data/local/food_store.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/data/local/pending_write_store.dart';
import 'package:hearth/data/local/pinned_food_store.dart';
import 'package:hearth/data/local/plan_store.dart';
import 'package:hearth/data/local/recipe_store.dart';
import 'package:hearth/data/local/shopping_store.dart';
import 'package:hearth/data/repositories/shopping_repository.dart';
import 'package:hearth/domain/cooking/cook_session.dart';
import 'package:hearth/domain/foods/menu_provenance.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/food_profile.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/planning/day_progress.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/planning/recent_log.dart';
import 'package:hearth/domain/planning/target_schedule.dart';
import 'package:hearth/domain/planning/week.dart';
import 'package:hearth/domain/shopping/shopping_line.dart';
import 'package:hearth/main.dart';

import 'fake_auth.dart';
import 'fake_file_share.dart';
import 'fake_food_archive.dart';
import 'fake_kitchen.dart';
import 'swept_surfaces.dart';

/// Pumps the real app for a widget test.
///
/// Two overrides, both load-bearing:
///
///  * [databaseProvider] gets an in-memory database. Without it a widget test
///    would open the on-disk database the app itself uses, so tests would
///    share state with each other and with the developer's own library.
///  * [recipeLibraryProvider] and [foodLibraryProvider] are fed plain streams.
///    Widget tests run under fake async, which cannot drive real sqlite I/O,
///    so a DB-backed stream would never emit — leaving the loading spinner on
///    screen and its animation timer pending at teardown. Feeding the data
///    directly keeps these tests about the UI, deterministic, and fast.
///
/// Repository behaviour is covered against a real database in the data-layer
/// tests, which are the right place for it.
Future<HearthDatabase> pumpHearthApp(
  WidgetTester tester, {
  Size size = const Size(390, 844),

  /// Dynamic type, driven the way the OS drives it (spec §6.3).
  ///
  /// Set on the platform dispatcher rather than wrapped in a MediaQuery,
  /// because HearthApp builds its own MaterialApp — which would rebuild the
  /// MediaQuery and throw an outer one away.
  double textScale = 1.0,

  /// The app is ThemeMode.system, so this is the switch the OS actually flips.
  Brightness brightness = Brightness.light,

  /// What the OS reserves at the edges of the screen — the status bar, the
  /// notch, the home indicator.
  ///
  /// Zero by default, which is what a test view has and what no real device
  /// has. A layout that applies the inset twice looks identical to a correct
  /// one until this is set, which is how a doubled status bar shipped once.
  EdgeInsets viewPadding = EdgeInsets.zero,

  /// Provider overrides for this test, applied ahead of the harness's own.
  ///
  /// Typed as `Object` because riverpod's `Override` is sealed and exported
  /// by neither package — the same reason the list below leaves its own type
  /// to inference. `cast` recovers it from the elements beside it.
  List<Object> extraOverrides = const <Object>[],

  /// What the sync controller reports, for a screen that says so.
  ///
  /// A parameter rather than something `extraOverrides` can supply: Riverpod 3
  /// throws on a provider overridden twice in one container whichever order
  /// they are in, and this harness already overrides both of these to keep
  /// teardown from hanging.
  SyncStatus? syncStatus,
  int pendingWrites = 0,
  List<Recipe> recipes = const <Recipe>[],
  Stream<List<Recipe>>? recipeStream,
  List<Food> foods = const <Food>[],
  Stream<List<Food>>? foodStream,
  List<MealPlanEntry> entries = const <MealPlanEntry>[],

  /// Re-read seeded plan entries after a UI action invalidates the day.
  /// Uses one-shot reads; the harness still suppresses SQLite subscriptions.
  bool readPlanEntriesFromStore = false,
  List<RecentLog> recentLogs = const <RecentLog>[],

  /// Foods this user has pinned (review N13).
  ///
  /// Written to the real table rather than overriding the provider, so the
  /// store, the repository and the user scoping are all under test — a pin is
  /// personal, and an override would be the one thing that cannot prove it.
  List<PinnedFood> pinnedFoods = const <PinnedFood>[],

  /// A whole week, for the screen that compares seven days.
  ///
  /// Separate from [entries], which is one day's worth and feeds the day
  /// view. Without this the week provider was overridden with an empty map in
  /// every test and every gallery render, so the one screen whose entire job
  /// is comparing seven days had never been drawn with anything on it.
  Map<DateTime, List<MealPlanEntry>> weekEntries =
      const <DateTime, List<MealPlanEntry>>{},

  /// Where each restaurant's menu came from, by normalised name (review N08).
  Map<String, MenuProvenance> menuProvenance = const <String, MenuProvenance>{},

  /// The day the planner is standing on.
  ///
  /// Today unless a test says otherwise. A week fixture has to be keyed to
  /// real dates, and a test that builds one around `DateTime.now()` says
  /// nothing about what it does on the last Sunday of a month — so the date
  /// is a fact the test states rather than one it inherits from the clock.
  DateTime? selectedDate,

  /// A shopping list already on the phone (spec §5.7).
  ///
  /// Written through the real repository before the app builds, rather than
  /// handed to the screen as an override, because the screen reads its list
  /// from sqlite through `shoppingListProvider` and takes the dates on the
  /// range card from the saved list's own range. A stubbed provider would
  /// picture a list nothing could tick.
  ///
  /// The only way to arrange a populated list without it is to press "Build
  /// from the plan" — which cannot produce a ticked line, an item added by
  /// hand, or a line tagged with a shop.
  List<ShoppingLine> shoppingLines = const <ShoppingLine>[],
  MacroTargets? targets,
  bool targetsAreOngoing = false,
  Set<String> favorites = const <String>{},
  List<CookTimer> timers = const <CookTimer>[],
  Map<String, String> photos = const <String, String>{},
  List<CollectionSummary> collections = const <CollectionSummary>[],
  bool cameraAvailable = false,
  List<NutritionSource> nutritionSources = const <NutritionSource>[],
  RecipeAiSource? recipeAi,
  LabelReader? labelReader,
  MenuReader? menuReader,
  RecipeIconSource? recipeIcon,
  PdfPages? pdfPages,
  ShoppingAssistant? shoppingAssistant,

  /// The OS share sheet is an external handoff, even in a sweep. Tests keep
  /// the reviewed bytes here instead of opening a native destination picker.
  FileShare? fileShare,
  FoodDataArchive? foodArchive,
  ArchiveFileShare? archiveShare,

  /// The household's thermostat (spec §11).
  ///
  /// Its own named parameter rather than an entry in [extraOverrides], for the
  /// same reason the others have one: Riverpod 3 throws on a provider
  /// overridden twice in one container whichever order they arrive in, and the
  /// harness already overrides this to keep a widget test off the network.
  ///
  /// Null is what a build with no backend honestly has, and the screen says so
  /// rather than drawing a dial that cannot move.
  ThermostatGateway? thermostat,
  PhotoPicker? photoPicker,
  SharedContentSource? sharedContent,
  FoodProfile? foodProfile,

  /// Where the app opens (spec §6.2).
  ///
  /// Nutrition by default, which is *not* the app's own default — the app
  /// opens on the home screen. Almost every test here is about a screen inside
  /// Nutrition, and starting them on the home screen would put a tap on a card
  /// in front of each one, which is setup rather than subject. The tests that
  /// are about the home screen and the launch preference say so explicitly.
  LaunchTarget? launchTarget,

  /// A Nutrition tab to open once the app is up.
  ///
  /// Nutrition lands on the diary since review N09 — a section opens on its
  /// first destination, and that is the day rather than the recipe library.
  /// A test about recipes, shopping or foods says which screen it is about
  /// instead of relying on where the app happens to come up.
  String? startTab,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  // Both, because MediaQuery reads `padding` while a SafeArea consults
  // `viewPadding` to decide what a keyboard has already covered — a view that
  // set only one of them would not be any device.
  final FakeViewPadding fakePadding = FakeViewPadding(
    left: viewPadding.left,
    top: viewPadding.top,
    right: viewPadding.right,
    bottom: viewPadding.bottom,
  );
  tester.view.viewPadding = fakePadding;
  tester.view.padding = fakePadding;
  addTearDown(tester.view.reset);

  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.platformDispatcher.clearAllTestValues);

  final HearthDatabase db = HearthDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);

  // Foods are handed to the UI as a plain stream (see above), but some of what
  // the UI does with them writes to the database — remembering an ingredient
  // match stores a row whose food_id is a foreign key. A food that exists only
  // in the stream would make that write fail on a constraint the real app
  // never hits, so the rows go in as well.
  for (final Food food in foods) {
    await FoodStore(db).upsert(food, updatedAt: DateTime(2026));
  }

  // After the foods, because the pin references one.
  for (final PinnedFood pin in pinnedFoods) {
    await PinnedFoodStore(db).put(
      // The same id the app resolves to in a test, so the repository and the
      // store agree about whose pins these are.
      userId: LocalAuthGateway.account.userId,
      pin: pin,
      at: pin.updatedAt,
    );
  }

  // Same reasoning as foods: the library list reads from the stream override
  // below, but the recipe detail screen resolves a single recipe through
  // recipeByIdProvider, which reads the real database rather than the
  // stream. A recipe that exists only in the stream would show as "no longer
  // exists" the moment a test opens it.
  for (final Recipe recipe in recipes) {
    // The fixture's own timestamp where it has one. A hardcoded date here
    // makes every test about *when* a recipe changed impossible to write,
    // which is not obvious until you try — see the stale-draft test.
    await RecipeStore(db)
        .upsert(recipe, updatedAt: recipe.updatedAt ?? DateTime(2026));
  }

  // Plan entries are handed to the UI through the override below, but acting
  // on one — logging it, removing it — goes through the repository, which
  // reads the real database. An entry that existed only in the override would
  // make every gesture a silent no-op.
  if (entries.isNotEmpty) {
    final PlanStore plans = PlanStore(db);
    final DateTime today = dayKey(DateTime.now());
    await plans.ensureDay(
      userId: LocalAuthGateway.account.userId,
      date: today,
      idFactory: () => entries.first.dayId,
      updatedAt: DateTime(2026),
    );
    for (final MealPlanEntry entry in entries) {
      await plans.upsertEntry(entry, updatedAt: DateTime(2026));
    }
  }

  // Through the repository rather than the store, so the list on screen went
  // in the way the screen's own Save does: display order applied, ids derived
  // from the line keys, and the write queued for sync.
  if (shoppingLines.isNotEmpty) {
    await ShoppingRepository(
      database: db,
      store: ShoppingStore(db),
      queue: PendingWriteStore(db),
      householdId: LocalAuthGateway.account.householdId,
    ).replace(shoppingLines);
  }

  await tester.pumpWidget(
    ProviderScope(
      // Types left to inference: flutter_riverpod 3 does not export the
      // `Override` type name, only the methods that produce one.
      overrides: [
        // The caller's own, first: a test that needs a repository to fail has
        // no other way to arrange it, and a failure path nobody can reach in
        // a test is a failure path nobody has checked.
        //
        // They *add*, they do not win. Riverpod 3 throws on a provider
        // overridden twice in one container whatever the order, so anything
        // this harness overrides below needs a parameter of its own instead —
        // `syncStatus` and `pendingWrites` are here for exactly that reason.
        ...extraOverrides.cast(),
        databaseProvider.overrideWithValue(db),
        // Seeded the way bootstrap seeds it on a device, because the router is
        // built with a starting route and reads this before the first frame.
        bootLaunchTargetProvider.overrideWithValue(
          launchTarget ?? LaunchTarget.section(builtSections.first),
        ),
        // Widget tests have no camera and no platform channels to ask one for.
        // Forcing this off keeps the scan screen on its typed-barcode path,
        // which is the whole flow apart from the detector itself.
        cameraScanningAvailableProvider.overrideWithValue(cameraAvailable),
        nutritionLookupProvider.overrideWithValue(
          NutritionLookup(nutritionSources),
        ),
        // Import and generation reach a paid API through an Edge Function;
        // neither belongs in a widget test, and null is also the honest state
        // of a build with no backend configured.
        recipeAiProvider.overrideWithValue(recipeAi),
        // Reading a label goes through the same Edge Function, and the same
        // reasoning applies: null is the honest state of a build with no
        // backend, and it is what the buttons check before offering
        // themselves.
        labelReaderProvider.overrideWithValue(labelReader),
        // The menu reader, same shape: null is the honest state of a build
        // with no backend, and it is what the read buttons check before
        // offering themselves.
        menuReaderProvider.overrideWithValue(menuReader),
        // Drawing a recipe's icon reaches the same paid API. Null is the
        // honest state of a build with no backend — and unlike the readers
        // above, nothing on screen says so: a recipe simply has no picture,
        // which is what every recipe starts as.
        recipeIconProvider.overrideWithValue(recipeIcon),
        // And the PDF renderer, which would otherwise open a file dialog no
        // widget test can answer.
        pdfPagesProvider.overrideWithValue(pdfPages ?? const _NoPdf()),
        // And the list's chat. Null hides the panel, which is what a build
        // with no backend honestly does.
        shoppingAssistantProvider.overrideWithValue(shoppingAssistant),
        fileShareProvider.overrideWithValue(fileShare ?? FakeFileShare()),
        foodDataArchiveProvider.overrideWithValue(
          foodArchive ?? FakeFoodDataArchive(),
        ),
        archiveFileShareProvider.overrideWithValue(
          archiveShare ?? FakeArchiveFileShare(),
        ),
        // The thermostat lives behind an Edge Function and a Google account,
        // neither of which a widget test has.
        thermostatProvider.overrideWithValue(thermostat),
        // Photos go to a household bucket over the network; a widget test has
        // neither. Null is also what a build with no backend honestly has.
        photoStorageProvider.overrideWithValue(null),
        // Cook-along keeps the screen awake and schedules timer alerts, both
        // of which are platform channels a widget test has none of — the
        // wakelock throws a PlatformException the moment the screen opens.
        // The household screen carries the sync panel, and the real controller
        // registers a lifecycle observer and a 600ms debounce timer. Either
        // one left running means teardown never completes — the test does not
        // fail, it hangs, which is far worse to diagnose.
        syncControllerProvider.overrideWith(
          () => FakeSyncController(syncStatus),
        ),
        // And the queue count it displays, which is a live Drift stream —
        // fake async cannot drive real sqlite, so the subscription is still
        // open at teardown and the run hangs rather than fails.
        pendingWriteCountProvider.overrideWith(
          (Ref ref) => Stream<int>.value(pendingWrites),
        ),
        screenKeeperProvider.overrideWithValue(FakeScreenKeeper()),
        timerAlertsProvider.overrideWithValue(FakeTimerAlerts()),
        // Another sqlite-backed stream, and the same reasoning as the rest:
        // fake async cannot drive real I/O, so a live subscription would
        // never emit and would still be open at teardown.
        foodProfileProvider.overrideWith(
          (Ref ref) => Stream<FoodProfile>.value(
            foodProfile ?? FoodProfile.empty('test-user'),
          ),
        ),
        if (photoPicker != null)
          photoPickerProvider.overrideWithValue(photoPicker),
        // A share sheet cannot be driven from a widget test, and the flow
        // above the seam is the part worth testing anyway.
        sharedContentSourceProvider.overrideWithValue(
          sharedContent ?? const NoSharedContent(),
        ),
        // A stream can be supplied instead of a fixed list, for the tests that
        // need the library to actually change — a deletion, say.
        recipeLibraryProvider.overrideWith(
          (Ref ref) => recipeStream ?? Stream<List<Recipe>>.value(recipes),
        ),
        foodLibraryProvider.overrideWith(
          (Ref ref) => foodStream ?? Stream<List<Food>>.value(foods),
        ),
        // Same reasoning as the libraries: fake async cannot drive sqlite, so
        // the planner's day is fed directly.
        dayEntriesProvider.overrideWith((Ref ref) async {
          if (readPlanEntriesFromStore) {
            return ref
                .watch(planRepositoryProvider)
                .entriesFor(ref.watch(selectedDateProvider));
          }
          return entries;
        }),
        // Same reasoning again: the targets live in sqlite, and a day with
        // none is a different screen entirely — the one that asks you to set
        // some — so a test about the tiles has to be able to say there are.
        dayTargetsProvider.overrideWith((Ref ref) async => targets),
        targetResolutionProvider.overrideWith((Ref ref, DateTime date) async {
          final String userId = ref.watch(currentUserIdProvider);
          return resolveTargetsForWeek(
            userId: userId,
            date: date,
            exactWeeks: <ExactWeekTarget>[
              if (targets != null && !targetsAreOngoing)
                ExactWeekTarget(
                  userId: userId,
                  weekStart: date,
                  targets: targets,
                ),
            ],
            boundaries: <OngoingTargetBoundary>[
              if (targets != null && targetsAreOngoing)
                OngoingTargetBoundary.active(
                  userId: userId,
                  weekStart: date,
                  targets: targets,
                ),
            ],
          );
        }),
        targetChangesProvider.overrideWith(
          (Ref ref) => const Stream<int>.empty(),
        ),
        if (selectedDate case final DateTime day)
          selectedDateProvider.overrideWith(() => _FixedDate(day)),
        planChangesProvider.overrideWith(
          (Ref ref) => const Stream<void>.empty(),
        ),
        // Same reasoning, and it bit before it was written: the shopping list
        // watches sqlite for changes, and a live subscription fake async can
        // never drive is still open at teardown — which hangs the whole run,
        // not just the test. The list itself is read through the real
        // repository, so building and editing are genuinely exercised.
        // A live sqlite stream, and the same reasoning again: fake async
        // cannot drive real I/O, so a subscription left open at teardown
        // hangs the run rather than failing a test. The eat-out screen
        // watches this for the provenance line under each restaurant.
        menuProvenanceProvider.overrideWith(
          (Ref ref) =>
              Stream<Map<String, MenuProvenance>>.value(menuProvenance),
        ),
        shoppingChangesProvider.overrideWith(
          (Ref ref) => const Stream<void>.empty(),
        ),
        recentLogsProvider.overrideWith((Ref ref) async => recentLogs),
        mealRecentLogsProvider.overrideWith(
          (Ref ref, MealSlot slot) async =>
              RecentLogs.prioritize(recentLogs, slot: slot),
        ),
        weekEntriesProvider.overrideWith((Ref ref) async => weekEntries),
        // Favourites and collections are sqlite-backed streams too, so they
        // need the same treatment — without these the library screen sits on
        // its spinner forever and the test times out rather than failing.
        favoriteRecipeIdsProvider.overrideWith(
          (Ref ref) => Stream<Set<String>>.value(favorites),
        ),
        collectionsProvider.overrideWith(
          (Ref ref) => Stream<List<CollectionSummary>>.value(collections),
        ),
        // Pinned foods are a sqlite stream too, and the same treatment —
        // except read from the real store rather than from a captured list,
        // so a pin written by the UI is what the next read sees. The UI
        // invalidates this after a change, which is what makes the re-read
        // happen; a live subscription is what a widget test cannot drive.
        pinnedFoodsProvider.overrideWith(
          (Ref ref) => Stream<List<PinnedFood>>.fromFuture(
            PinnedFoodStore(db).pins(userId: LocalAuthGateway.account.userId),
          ),
        ),
        // The shell's timer bar watches this, and it is DB-backed.
        cookTimersProvider.overrideWith(() => FakeCookTimers(timers)),
        cookShowAllStepsProvider.overrideWith(FakeCookStepView.new),
        // Photos are sqlite- and filesystem-backed, neither of which a widget
        // test can drive under fake async.
        recipePhotoNamesProvider.overrideWith(
          (Ref ref) => Stream<Map<String, String>>.value(photos),
        ),
        recipePhotoDirectoryProvider.overrideWith(
          (Ref ref) async => Directory.systemTemp,
        ),
        recipeCollectionsProvider.overrideWith(
          (Ref ref) =>
              Stream<Map<String, Set<String>>>.value(<String, Set<String>>{
                for (final CollectionSummary collection in collections)
                  for (final String recipeId in collection.recipeIds)
                    recipeId: <String>{
                      for (final CollectionSummary c in collections)
                        if (c.recipeIds.contains(recipeId)) c.id,
                    },
              }),
        ),
      ],
      child: const HearthApp(),
    ),
  );
  await tester.pump();
  if (startTab != null) {
    await pumpFrames(tester, frames: 4);
    await SweepTools(tester).tab(startTab);
  }
  return db;
}

/// Pumps a few frames without settling.
///
/// `pumpAndSettle` cannot be used anywhere in this app: the loading spinners
/// animate forever, so settling waits out the full timeout. A handful of timed
/// pumps is enough for a provider to resolve and the tree to rebuild.
/// The shell's tab for a path — the tab itself, not the word printed on it.
///
/// The bottom bar stands its labels down when they no longer fit the row, so
/// `find.text('Shopping')` reaches the tab at ordinary text and reaches
/// nothing at three times it. A test that navigates by the label therefore
/// stops testing anything at exactly the sizes it was written to cover.
///
/// The desktop sidebar is a different widget with its own key, and the
/// label is the last resort for anything that has neither.
Finder tabFor(String path) {
  final Finder keyed = find.byKey(ValueKey<String>('tab-$path'));
  if (keyed.evaluate().isNotEmpty) return keyed;
  final Finder rail = find.byKey(ValueKey<String>('sidebar-$path'));
  if (rail.evaluate().isNotEmpty) return rail;
  for (final BuiltSection section in builtSections) {
    for (final AppDestination d in section.destinations) {
      if (d.path == path) return find.text(d.label).last;
    }
  }
  return keyed;
}

/// Opens a tab of the shell, at any text size and either layout.
Future<void> tapTab(WidgetTester tester, String path) async {
  await tester.tap(tabFor(path));
  await pumpFrames(tester, frames: 10);
}

Future<void> pumpFrames(WidgetTester tester, {int frames = 5}) async {
  for (int i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// A device with no PDF support, which is what a widget test is unless it
/// says otherwise.
class _NoPdf implements PdfPages {
  const _NoPdf();

  @override
  bool get isSupported => false;

  @override
  Future<PickedPdf?> pick() async => null;

  @override
  Future<RenderedPdf> render(PickedPdf pdf, {required List<int> pages}) async =>
      const RenderedPdf(pages: <RenderedPage>[]);
}

/// A PDF of [pageCount] pages that renders every page but [wontRender]
/// (spec §5.2).
///
/// A document rather than a canned batch, so the batching the screen does is
/// exercised rather than stubbed: asking for pages 7–12 gets pages 7–12 back,
/// and asking for a page that will not render gets it back in `failed` under
/// its own number.
class FakePdf implements PdfPages {
  FakePdf({
    this.pageCount = 18,
    this.name = 'nutrition-guide.pdf',
    this.wontRender = const <int>{},
    this.picks = true,
  });

  final int pageCount;
  final String name;
  final Set<int> wontRender;

  /// False for somebody who opens the dialog and changes their mind.
  final bool picks;

  /// Every batch that has been asked for, in order — so a test can show that
  /// a second read asked for different pages rather than the same six again.
  final List<List<int>> asked = <List<int>>[];

  @override
  bool get isSupported => true;

  @override
  Future<PickedPdf?> pick() async => picks
      ? PickedPdf(
          name: name,
          pageCount: pageCount,
          bytes: Uint8List.fromList(<int>[37]),
        )
      : null;

  @override
  Future<RenderedPdf> render(PickedPdf pdf, {required List<int> pages}) async {
    asked.add(List<int>.unmodifiable(pages));
    return RenderedPdf(
      pages: <RenderedPage>[
        for (final int number in pages)
          if (!wontRender.contains(number))
            RenderedPage(
              number: number,
              bytes: Uint8List.fromList(<int>[number]),
            ),
      ],
      failed: <int>[
        for (final int number in pages)
          if (wontRender.contains(number)) number,
      ],
    );
  }
}

/// Opens the library's Add recipe menu and takes one of the ways in.
///
/// The four ways used to be four buttons stacked in the corner, so tests
/// tapped them directly. They are rows in one sheet now (U05), and going
/// through it is what a person does — a test that reached past it would stop
/// noticing if the sheet broke.
/// Brings the food picker's "Can't find your food?" row into view (S16).
///
/// Scanning, reading a label and entering nutrition by hand moved below the
/// list of foods (review F18). The commonest outcome by far is that the food
/// is already there, and three capture buttons used to sit between the search
/// box and the first result.
Future<void> openPickerCapture(WidgetTester tester) async {
  // The last of the three, so bringing it into view brings the whole row:
  // an empty list makes the "no foods yet" panel tall enough that the header
  // can be on screen while the buttons under it are not.
  final Finder last = find.byKey(const Key('ingredient-picker-manual'));
  if (last.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      last,
      200,
      scrollable: find.byKey(const Key('ingredient-food-picker-scroll')),
    );
  }
  await tester.ensureVisible(last);
  await pumpFrames(tester);
  // ensureVisible stops the moment the target touches the edge, which on a
  // sheet with a bottom inset leaves the row straddling it. A short further
  // drag puts all three buttons inside the viewport.
  await tester.drag(
    find.byKey(const Key('ingredient-food-picker-scroll')),
    const Offset(0, -140),
  );
  await pumpFrames(tester);
}

/// Opens the recipe editor's folded half (S14).
///
/// Everything a recipe works without — the photo, the sketch, the two times,
/// cuisine, tags, the eaten-out switch and the notes — sits behind one
/// disclosure now, so the screen opens on the title, the yield, the
/// ingredients and the directions rather than three screens of decoration
/// (review F14). A test that wants one of those fields has to say so, the
/// same way a person does.
Future<void> openRecipeDetails(WidgetTester tester) async {
  final Finder header = find.text('Timing, notes & recipe details');
  if (header.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      header,
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(header);
  await pumpFrames(tester);
  // Idempotent: tapping an open section shuts it, and a test that opens the
  // details twice in one editor would otherwise close them on the second go
  // and then fail to find a field it had already seen.
  final Finder shut = find.descendant(
    of: find.byKey(const Key('recipe-details')),
    matching: find.byIcon(Icons.expand_more),
  );
  if (shut.evaluate().isEmpty) return;
  await tester.tap(header);
  // The section cross-fades, so the children are laid out a frame or two
  // after the tap rather than during it.
  await pumpFrames(tester, frames: 12);
}

Future<void> addRecipeVia(WidgetTester tester, String way) async {
  // Nutrition lands on the diary, so the library — and its Add — is a tab
  // away rather than the screen a freshly pumped app is showing (N09). Done
  // here rather than in each caller: every one of them wants a recipe, and
  // none of them is about where the app happened to open.
  if (find.text('Add').evaluate().isEmpty) {
    await SweepTools(tester).tab('Recipes');
  }
  await tester.tap(find.text('Add'));
  await pumpFrames(tester, frames: 12);
  // Five rows of prose at three times the text run past a 568-point screen,
  // and a lazy list has not built the last of them at all — so the row has to
  // be reached before it can be tapped.
  final Finder row = find.text(way);
  if (row.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).last,
    );
  }
  await tester.ensureVisible(row);
  await pumpFrames(tester);
  await tester.tap(row);
  await pumpFrames(tester, frames: 16);
}

/// A planner pinned to one day, for [pumpHearthApp]'s `selectedDate`.
class _FixedDate extends SelectedDate {
  _FixedDate(this.day);

  final DateTime day;

  @override
  DateTime build() => dayKey(day);
}

/// Scrolls the screen's list well past the fold, rather than just enough.
///
/// `ensureVisible` does the *minimum* scroll, which parks the widget flush
/// against the bottom edge of the viewport — where, on the section screens,
/// the shell's tab bar is drawn over it. A tap then lands on a tab instead:
/// four of these tests were opening the Foods tab and asserting about a log
/// sheet that had never been asked for, which is the quietest kind of green.
///
/// The day screen grew a primary "Log food" button between the summary and
/// the meals, so the later meals are the ones this matters for. Dragging
/// past the fold leaves the target in the middle of the screen, where a tap
/// is a tap.
Future<void> scrollPastFold(WidgetTester tester, {double by = 300}) async {
  final Finder scroller = find
      .byWidgetPredicate(
        (Widget widget) =>
            widget is Scrollable &&
            widget.restorationId != 'editable' &&
            widget.physics?.allowUserScrolling != false &&
            (widget.axisDirection == AxisDirection.down ||
                widget.axisDirection == AxisDirection.up),
      )
      .last;
  await tester.drag(scroller, Offset(0, -by));
  await pumpFrames(tester, frames: 6);
}

/// Open the recipe reader's nutrition disclosure.
///
/// The reader ends on "Nutrition per serving ›" and opens closed, which
/// is what board B draws — so every test that wants the figures has to
/// say so, the same way a person does. Nothing moved out of the summary;
/// it is one tap further down than it used to be.
///
/// A no-op where the row is not on the screen, so a walk that does not
/// reach the reader can call it without knowing.
Future<void> openNutritionDetails(WidgetTester tester) async {
  final Finder header = find.textContaining(
    RegExp(r'^Nutrition (per serving|for the whole dish)$'),
  );
  // It is the last thing in the reader, so on a phone it is usually
  // below the fold and not built at all — a finder would report it
  // missing and a helper that gave up there would leave every caller
  // hunting for figures that are one scroll away.
  if (header.evaluate().isEmpty) {
    // A vertical one. At three times the text the reader grows
    // horizontally scrolling strips — the scale multipliers, for one —
    // and the first Scrollable in the tree is not always the page.
    final Finder scrollable = find.byWidgetPredicate(
      (Widget widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    );
    if (scrollable.evaluate().isEmpty) return;
    try {
      // The innermost one, which is the reader's own list rather than a
      // page scrolling it — the same choice the large-text helpers in
      // this repository already make.
      await tester.scrollUntilVisible(
        header,
        300,
        scrollable: scrollable.last,
        maxScrolls: 60,
      );
    } on StateError {
      // A recipe with no ingredients has no nutrition to disclose, and
      // scrolling to the end of its reader looking for one is not a
      // failure — it is this helper being called by a walk that does not
      // know whether the row is there. Callers that need the figures
      // assert on the figures.
      return;
    }
    await pumpFrames(tester);
  }
  if (header.evaluate().isEmpty) return;
  await tester.ensureVisible(header.first);
  await pumpFrames(tester);
  await tester.tap(header.first);
  await pumpFrames(tester, frames: 12);
}

/// Open the day summary's nutrition disclosure.
///
/// Board A2 collapsed the card to a headline, a bar, the totals line and
/// a way to the rest — so the macros, the minor nutrients and where the
/// targets came from are one tap down rather than spread under it. Every
/// test that reads those figures opens the card the way a person does.
///
/// A no-op where the row is not on screen: the compact layout, which
/// gives up the headline at small sizes and large text, still shows all
/// of it inline and has no disclosure to open.
Future<void> openDayNutrition(WidgetTester tester) async {
  final Finder header = find.text('Nutrition details');
  if (header.evaluate().isEmpty) return;
  await tester.ensureVisible(header.first);
  await pumpFrames(tester);
  await tester.tap(header.first);
  await pumpFrames(tester, frames: 12);
}

/// Opens a recipe from the library by name, whichever half it is in.
///
/// The library opens on homemade (S22), so a restaurant order is one named
/// tap away rather than in the list already. [eatenOut] says which half to
/// look in; it is asked of the recipe rather than inferred from the screen,
/// because at three times the text an absent title means "below the fold"
/// at least as often as "in the other half", and guessing wrong sends the
/// test to the restaurant list and loses the recipe for good.
///
/// Tests about the scope switch itself drive it directly — see
/// `library_scope_test.dart`.
Future<void> openRecipeNamed(
  WidgetTester tester,
  String title, {
  bool eatenOut = false,
}) async {
  if (eatenOut) {
    final Finder other = find.byKey(
      const Key('recipe-scope-Restaurant orders'),
    );
    if (other.evaluate().isNotEmpty) {
      await tester.tap(other);
      await pumpFrames(tester, frames: 12);
    }
  }
  if (find.text(title).evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      find.text(title),
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(find.text(title).first);
  await pumpFrames(tester);
  await tester.tap(find.text(title).first);
  await pumpFrames(tester, frames: 12);
}

/// Chooses a restaurant and opens the stage that assembles an order (S19).
///
/// The restaurant flow lands on its item stage now — one thing off the menu,
/// logged as itself, which is what most restaurant meals are (S18). The
/// builder is one named tap further in, and every test that assembles a meal
/// takes it the way a person does.
Future<void> openRestaurantBuilder(
  WidgetTester tester,
  String restaurant,
) async {
  await _tapInList(tester, find.text(restaurant));
  await pumpFrames(tester, frames: 12);
  await _tapInList(tester, find.byKey(const Key('restaurant-build-order')));
  await pumpFrames(tester, frames: 12);
}

/// Taps [base] in the screen's own list, scrolling to it if it is past the
/// fold.
///
/// At three times the text a restaurant's name, or the stage's second route
/// out, can sit below the window on its own — and a lazy list has not built
/// what is below the window, so a plain tap reports a widget that "cannot
/// receive pointer events" rather than one that is simply further down.
///
/// [base] is asked without `.last` first, because `.last` on a finder with
/// no matches throws rather than reporting empty — and nothing built yet is
/// the ordinary case here. Once something is built, the *last* match is the
/// one wanted: a restaurant's name can also be a food's brand on a recents
/// row behind the list, and the list is what was pushed on top.
Future<void> _tapInList(WidgetTester tester, Finder base) async {
  if (base.evaluate().isEmpty) {
    await _scrollTo(tester, base);
  }
  final Finder target = base.last;
  if (target.hitTestable().evaluate().isEmpty) {
    await _scrollTo(tester, target);
  }
  await tester.tap(target);
}

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  // The last `ListView` where there is one: its scrollable moves the page,
  // while a text field's own scrollable moves one line inside the field.
  final bool hasList = find.byType(ListView).evaluate().isNotEmpty;
  final int scrollers = find.byType(Scrollable).evaluate().length;
  if (!hasList && scrollers == 0) return;
  await tester.scrollUntilVisible(
    target,
    200,
    scrollable: hasList
        ? find
              .descendant(
                of: find.byType(ListView).last,
                matching: find.byType(Scrollable),
              )
              .first
        : find.byType(Scrollable).at(scrollers - 1),
    maxScrolls: 60,
  );
  await pumpFrames(tester);
}
