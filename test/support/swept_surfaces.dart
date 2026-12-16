import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/providers.dart';
import 'package:hearth/app/shell/destinations.dart';
import 'package:hearth/app/shell/sections.dart';
import 'package:hearth/data/local/cook_session_store.dart';
import 'package:hearth/domain/cooking/cook_session.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/models/package_nutrition.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:hearth/features/foods/food_detail_screen.dart';
import 'package:hearth/features/foods/food_draft.dart';
import 'package:hearth/features/recipes/cook_along_screen.dart';
import 'package:hearth/features/recipes/recipe_detail_screen.dart';

import '../features/recipes/restaurant_usual_fixtures.dart';
import 'app_harness.dart';
import 'fake_kitchen.dart';
import 'fixtures.dart';
import 'salad.dart';

/// Everything the app can put in front of you that a sweep has to visit.
///
/// The sweep used to be a hand-written list of journeys, which meant it could
/// only ever cover what somebody had remembered to add. Three times in one
/// package a surface was put behind a tap — the rings behind Details, the log
/// sheet's confirm view, the ways to add a recipe — and each time it left the
/// swept surface silently, because a sweep cannot miss what it was never told
/// about.
///
/// So the list is declared here, and `every_surface_is_swept_test.dart` reads
/// the source of `lib/` and fails when something opens a sheet or a dialog
/// that this list does not mention.
///
/// **What that guard can and cannot see.** It finds sheets and dialogs,
/// because those are a call it can recognise. It cannot find a surface that
/// is a *branch* — the rings behind Details are `if (expanded)` inside a
/// card, and the log sheet's confirm view is the other side of a ternary in
/// a builder. Two of the three misses that prompted this were exactly that
/// shape, and no amount of reading the source would have caught them.
///
/// So the guard closes one door and this list is the other. Anything reached
/// by a tap, a long press, or a toggle belongs here whether or not the guard
/// could have asked for it.
///
/// **And the doors are not the same strength.** Delete a sheet-backed surface
/// from this list and the guard notices, because its file goes unaccounted
/// for. Delete a *branch* surface and nothing fails — the sweep simply runs
/// fewer cases. That happened in the very change that introduced this file:
/// the expanded day summary was covered before it and not after, and only
/// comparing the two lists by hand found it. A shorter list is not a smaller
/// app.
@immutable
class SweptSurface {
  const SweptSurface({
    required this.name,
    required this.opensFrom,
    required this.open,
    required this.arrived,
    this.farEnd,
    this.waypoints = const <Finder>[],
    this.isInline = false,
    this.isRoutedScreen = false,
    this.withOngoingTargets = false,
    this.withLoggedMeal = false,
    this.withLabelReader = false,
    this.createOverrides,
    this.recipes,
    this.foods,
  });

  /// What it is, in the words the test failure will use.
  final String name;

  /// The file in `lib/` that opens or toggles it.
  final String opensFrom;

  /// A view toggled within a page, rather than a sheet or dialog. Its source
  /// must exist, but it cannot account for an unswept overlay in that file.
  final bool isInline;

  /// A whole screen the router owns, which opens nothing itself.
  ///
  /// The staleness guard asks whether a declared source still opens a sheet,
  /// a dialog or a `MaterialPageRoute`, because an entry left behind after
  /// its sheet is gone reads as coverage that does not exist. A screen
  /// reached by `context.push('/some/route')` has no opener of its own — the
  /// router has it — so without this flag, walking one and writing it down
  /// is reported as a stale entry. It is not [isInline]: an inline view also
  /// stops accounting for overlays in its file, and these screens should
  /// still have to account for theirs.
  final bool isRoutedScreen;

  /// Exercises the ongoing editor's distinct scope and stop controls.
  final bool withOngoingTargets;

  /// History surfaces need a saved snapshot, not the plan fixture.
  final bool withLoggedMeal;

  /// Enables the deliberate label-reading path with a synthetic reader.
  final bool withLabelReader;

  /// A fresh synthetic failure for each walk, without sharing mutable fakes.
  final List<Object> Function()? createOverrides;

  /// Synthetic library content needed by this particular journey. Supplied
  /// through the harness so its existing providers are not overridden twice.
  final List<Recipe>? recipes;
  final List<Food>? foods;

  /// How to get there from a freshly opened app.
  final Future<void> Function(WidgetTester tester, SweepTools tools) open;

  /// Something only this surface shows.
  ///
  /// Asserted after [open], because "no exception" is equally true of a
  /// journey that never arrived — which is how three of the first flows in
  /// this sweep reported success from a screen they had never left.
  final Finder arrived;

  /// Something at the bottom of it, when it has a bottom worth reaching.
  ///
  /// A lazy list does not build what is off the screen, and a row that is
  /// never built cannot overflow — so a sweep that only looks at the first
  /// viewport passes on a sheet whose last control is unreachable.
  final Finder? farEnd;

  /// Long reviews are read section by section before reaching the action.
  /// Each waypoint is checked, so large text never silently skips a section.
  final List<Finder> waypoints;
}

/// The scrolling and tapping a sweep needs, shared by every surface.
class SweepTools {
  const SweepTools(this._tester);

  final WidgetTester _tester;

  /// The last vertical scroll view that accepts a person's drag.
  ///
  /// Text fields contain an editable scrollable of their own, vertical for
  /// multiline input, so "the last scrollable" on a sheet full of fields is
  /// a text box and dragging that goes nowhere. The shopping list's store groups
  /// also contain Scrollables, but those have scrolling disabled: the outer
  /// list owns the gesture, and an inner group's center can be off screen.
  static Finder get verticalScroller => find
      .byWidgetPredicate(
        (Widget widget) =>
            widget is Scrollable &&
            widget.restorationId != 'editable' &&
            widget.physics?.allowUserScrolling != false &&
            (widget.axisDirection == AxisDirection.down ||
                widget.axisDirection == AxisDirection.up),
      )
      .last;

  /// Brings [finder] onto the screen, scrolling if it is not built yet.
  ///
  /// Returns the finder narrowed to the *last* match, not the first: with a
  /// sheet open the row behind the modal matches too and comes first, so
  /// acting on `.first` acts on the page underneath.
  /// How many 120px drags it takes to cross the list that is on screen.
  ///
  /// `dragUntilVisible` defaults to 50, which is 6,000 logical pixels, and
  /// that number is a trap: it is not a property of anything, so a list that
  /// grows past it stops being searchable without anything saying so. The
  /// archive export review at 3× measures 6,144 — it tipped over the default
  /// when the app changed typeface, and the failure arrived as
  /// `Bad state: No element` from inside Flutter, naming neither the screen
  /// nor the budget. Ask the list how long it is instead.
  int _dragsToCross() {
    final double extent = _tester
        .state<ScrollableState>(verticalScroller)
        .position
        .maxScrollExtent;
    if (!extent.isFinite || extent <= 0) return 50;
    // Headroom, because a lazy list gets longer as it builds.
    return (extent / 120).ceil() + 20;
  }

  Future<Finder> bring(Finder finder) async {
    if (finder.evaluate().isEmpty) {
      try {
        await _tester.dragUntilVisible(
          // The unfiltered finder: `dragUntilVisible` asks it whether it is
          // empty on every step, and `.first` of nothing throws rather than
          // answering.
          finder,
          verticalScroller,
          const Offset(0, -120),
          maxIteration: _dragsToCross(),
        );
      } on StateError {
        // Nothing below, or nothing the drag could reach. Fall through to
        // the walk, which does not depend on a gesture landing anywhere.
      }
      if (finder.evaluate().isEmpty) await _walk(finder);
      await pumpFrames(_tester, frames: 4);
    }

    final Finder one = finder.last;
    // Present is not the same as on screen: an off-screen widget still
    // matches a finder, which is the trap this whole file exists to point at.
    await _tester.ensureVisible(one);
    await pumpFrames(_tester, frames: 4);
    return one;
  }

  /// Walks the list a viewport at a time, moving the scroll position itself.
  ///
  /// `dragUntilVisible` synthesises a drag at the *centre of the viewport*,
  /// and a drag that begins inside a text field is taken by the field: the
  /// list never moves, and the failure arrives as "not found" rather than as
  /// "could not scroll". The customize screen of a saved restaurant usual is
  /// one — it has a search box, and at 3× that box is what sits in the middle
  /// of a 454lp viewport, so the menu item eight screens down was reported
  /// missing from a list it was in. Moving the position directly cannot be
  /// intercepted by anything.
  ///
  /// A lazy list also gets longer as it builds, so the end is re-read on
  /// every step rather than measured once.
  Future<void> _walk(Finder finder) async {
    final ScrollPosition position = _tester
        .state<ScrollableState>(verticalScroller)
        .position;
    final double step = math.max(1, position.viewportDimension * 0.8);
    double offset = position.minScrollExtent;
    position.jumpTo(offset);
    await pumpFrames(_tester, frames: 4);
    while (finder.evaluate().isEmpty) {
      if (offset >= position.maxScrollExtent) {
        fail(
          'Swept the whole list and never found $finder. '
          'The list is ${position.maxScrollExtent.round()}lp long and '
          'the viewport is ${position.viewportDimension.round()}lp.',
        );
      }
      offset = math.min(offset + step, position.maxScrollExtent);
      position.jumpTo(offset);
      await pumpFrames(_tester, frames: 4);
    }
  }

  /// Brings [finder] on screen and taps it.
  Future<void> reach(Finder finder) async {
    await _tester.tap(await bring(finder));
    await pumpFrames(_tester, frames: 12);
  }

  /// Scrolls until [finder] matches at least [atLeast] widgets.
  ///
  /// `dragUntilVisible` stops at the first match, which is no use when the
  /// thing wanted is the *second* — "Today" is the page's title as well as
  /// the card's heading, and only the card opens the targets sheet.
  Future<void> bringNth(Finder finder, int atLeast) async {
    for (int i = 0; i < 40 && finder.evaluate().length < atLeast; i++) {
      await _tester.drag(verticalScroller, const Offset(0, -120));
      await pumpFrames(_tester, frames: 2);
    }
  }

  /// Opens a tab of the shell by its label.
  ///
  /// By the tab's own key where the bottom bar is drawing, because that bar
  /// stands its labels down when four words no longer fit the row — and a
  /// sweep that reaches a tab by the word printed on it stops reaching it at
  /// exactly the text size the sweep exists to test. The label is still how
  /// a surface names the tab it wants; the lookup is here so no caller has
  /// to know a path.
  ///
  /// Falls back to the text for the desktop sidebar, which is a different
  /// widget and always prints its labels.
  Future<void> tab(String label) async {
    final Iterable<AppDestination> all = builtSections.expand(
      (BuiltSection s) => s.destinations,
    );
    AppDestination? match;
    for (final AppDestination d in all) {
      if (d.label == label) {
        match = d;
        break;
      }
    }
    Finder target = find.text(label).last;
    if (match != null) {
      final Finder keyed = find.byKey(ValueKey<String>('tab-${match.path}'));
      if (keyed.evaluate().isNotEmpty) target = keyed;
    }
    await _tester.tap(target);
    await pumpFrames(_tester, frames: 12);
  }

  /// Selects the real Day/Week control in its direct or compact menu form.
  Future<void> planView(String label) async {
    if (label != 'Day' && label != 'Week') {
      throw ArgumentError.value(label, 'label', 'Expected Day or Week');
    }
    final Finder control = find.byKey(
      const ValueKey<String>('plan-view-control'),
    );
    // Brought into view first: it moved into the day's header in the
    // November 2026 redesign, so it is part of the list now rather than a
    // fixed band above it, and a scrolled-down list has disposed of it.
    await bring(control);
    expect(control, findsOneWidget);
    if (label == 'Week' &&
        find
            .byKey(const ValueKey<String>('week-content-control'))
            .evaluate()
            .isNotEmpty) {
      return;
    }
    if (_tester.widget(control) is PopupMenuButton<Object?>) {
      await reach(control);
      // The menu entry owns the tap; its checked label ignores pointers.
      await reach(
        find.byKey(ValueKey<String>('plan-view-${label.toLowerCase()}')),
      );
    } else {
      await reach(find.descendant(of: control, matching: find.text(label)));
    }
  }

  Future<void> weekContent(String label) async {
    if (label != 'Meals' && label != 'Nutrition') {
      throw ArgumentError.value(label, 'label', 'Expected Meals or Nutrition');
    }
    final Finder control = find.byKey(
      const ValueKey<String>('week-content-control'),
    );
    await bring(control);
    final bool popup =
        _tester.widget(control) is PopupMenuButton<Object?> ||
        find
            .descendant(
              of: control,
              matching: find.byWidgetPredicate(
                (Widget widget) => widget is PopupMenuButton<Object?>,
              ),
            )
            .evaluate()
            .isNotEmpty;
    if (popup) {
      await reach(control);
      await reach(
        find.byKey(ValueKey<String>('week-content-${label.toLowerCase()}')),
      );
    } else {
      await reach(find.descendant(of: control, matching: find.text(label)));
    }
  }
}

/// The surfaces this sweep visits.
///
/// Everything in `lib/` that opens a sheet or a dialog is either named here
/// or listed in [notSweptYet] with a reason. There is no third option: that
/// is the whole point.
Future<void> _openTimerTray(WidgetTester tester, SweepTools tools) async {
  final ProviderContainer container = ProviderScope.containerOf(
    tester.element(find.byType(Scaffold).last),
  );
  await container
      .read(cookTimersProvider.notifier)
      .start(
        CookTimer(
          id: 'sweep-timer',
          label: 'Simmer the beans',
          duration: const Duration(minutes: 10),
          startedAt: DateTime.now(),
        ),
      );
  await pumpFrames(tester, frames: 8);
  await tools.reach(find.text('Simmer the beans'));
}

Finder _weekAction(String prefix, {String? suffix}) => find
    .byWidgetPredicate(
      (Widget widget) =>
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith(prefix) &&
          (suffix == null ||
              (widget.key! as ValueKey<String>).value.endsWith(suffix)),
    )
    .first;

Future<void> _openWeekMeals(WidgetTester tester, SweepTools tools) async {
  await tools.tab('Diary');
  await tools.planView('Week');
  await tools.weekContent('Meals');
}

final List<SweptSurface> sweptSurfaces = <SweptSurface>[
  SweptSurface(
    name: 'adjustable cooking timers',
    opensFrom: 'lib/features/recipes/timer_bar.dart',
    open: _openTimerTray,
    arrived: find.text('Timers'),
    waypoints: <Finder>[
      find.byKey(const ValueKey<String>('timer-add-1-sweep-timer')),
      find.byKey(const ValueKey<String>('timer-add-5-sweep-timer')),
      find.byKey(const ValueKey<String>('timer-set-sweep-timer')),
    ],
    farEnd: find.text('Done'),
  ),
  SweptSurface(
    name: 'setting a timer’s remaining time',
    opensFrom: 'lib/features/recipes/timer_controls.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await _openTimerTray(tester, tools);
      await tools.reach(
        find.byKey(const ValueKey<String>('timer-set-sweep-timer')),
      );
    },
    arrived: find.text('Minutes'),
    waypoints: <Finder>[find.text('Seconds'), find.text('Save time')],
    farEnd: find.text('Cancel'),
  ),
  for (final bool reset in <bool>[false, true])
    SweptSurface(
      name: reset
          ? 'retrying a cooking reset'
          : 'retrying saved cooking progress',
      opensFrom: 'lib/features/recipes/cook_along_screen.dart',
      isInline: true,
      createOverrides: () => <Object>[
        cookSessionStoreProvider.overrideWithValue(
          _InterruptedCookProgress(reset: reset),
        ),
      ],
      open: (WidgetTester tester, SweepTools tools) async {
        await tools.tab('Recipes');
        await tools.reach(find.text('Slow chilli with all the trimmings'));
        await tools.reach(find.text('Start cooking'));
        if (reset) {
          await tools.reach(find.text('Mark done'));
          await openCookActions(tools);
          await tools.reach(find.text('Start over'));
          await tools.reach(find.widgetWithText(FilledButton, 'Start over'));
        }
        await openCookIngredientsFor(tools);
        await tools.bring(
          find.text(reset ? 'Retry Start over' : 'Retry saved progress'),
        );
      },
      arrived: find.text(reset ? 'Retry Start over' : 'Retry saved progress'),
      farEnd: find.text('Reset ingredients'),
    ),
  SweptSurface(
    name: 'the cooking ingredient checklist',
    opensFrom: 'lib/features/recipes/cook_along_screen.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Recipes');
      await tools.reach(find.text('Slow chilli with all the trimmings'));
      await tools.reach(find.text('Start cooking'));
      await openCookIngredientsFor(tools);
      final Finder row = find.byWidgetPredicate(
        (Widget widget) =>
            widget.key is ValueKey<String> &&
            (widget.key! as ValueKey<String>).value.startsWith(
              'cook-ingredient-',
            ) &&
            (widget.key! as ValueKey<String>).value !=
                'cook-ingredient-checklist',
      );
      await tools.reach(row.first);
    },
    arrived: find.text('Prepared / added'),
    farEnd: find.text('Reset ingredients'),
  ),
  SweptSurface(
    name: 'the recipe nutrition calculation receipt',
    opensFrom: 'lib/features/recipes/recipe_nutrition_receipt.dart',
    isInline: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Recipes');
      await tools.reach(find.text('Slow chilli with all the trimmings'));
      await openNutritionDetails(tester);
      await tools.reach(
        find.byKey(const ValueKey<String>('recipe-nutrition-receipt')),
      );
    },
    arrived: find.text('Nutrition details'),
    waypoints: <Finder>[
      find.byKey(const ValueKey<String>('receipt-ingredient-0')),
    ],
    farEnd: find.byKey(const ValueKey<String>('receipt-back')),
  ),
  SweptSurface(
    name: 'starting the whole cook over',
    opensFrom: 'lib/features/recipes/cook_along_screen.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Recipes');
      await tools.reach(find.text('Slow chilli with all the trimmings'));
      await tools.reach(find.text('Start cooking'));
      await tools.reach(find.text('Mark done'));
      await openCookActions(tools);
      await tools.reach(find.text('Start over'));
    },
    arrived: find.text('Start this recipe over?'),
    // The confirmation's own button, which is the last thing on it. The
    // menu entry of the same name is gone by now.
    farEnd: find.widgetWithText(FilledButton, 'Start over'),
  ),
  SweptSurface(
    name: 'the food data export review',
    opensFrom: 'lib/features/account/settings_screen.dart',
    isInline: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.reach(find.byTooltip('Settings').last);
      await tools.reach(find.text('Your data'));
      await tools.reach(find.text('Export food data (JSON)'));
      await pumpFrames(tester, frames: 20);
    },
    arrived: find.text('Review food export'),
    waypoints: <Finder>[
      find.byKey(const Key('export-review-counts')),
      find.byKey(const Key('export-review-exclusions')),
    ],
    farEnd: find.text('Export this device now'),
  ),
  SweptSurface(
    name: 'the readable food archive options',
    opensFrom: 'lib/features/account/settings_screen.dart',
    isInline: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.reach(find.byTooltip('Settings').last);
      await tools.reach(find.text('Your data'));
      await tools.reach(find.text('Readable food archive'));
    },
    arrived: find.text('Readable food archive'),
    waypoints: <Finder>[find.text('Include recipe photos')],
    farEnd: find.text('Prepare archive'),
  ),
  SweptSurface(
    name: 'the readable food archive review with unavailable photos',
    opensFrom: 'lib/features/account/food_archive_screen.dart',
    isInline: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.reach(find.byTooltip('Settings').last);
      await tools.reach(find.text('Your data'));
      await tools.reach(find.text('Readable food archive'));
      await tools.reach(find.text('Include recipe photos'));
      await tools.reach(find.text('Prepare archive'));
    },
    arrived: find.text('Review food archive'),
    waypoints: <Finder>[
      find.text('Inside the ZIP'),
      find.text('1 included · 1 unavailable'),
      find.text('Whose data and what is left out'),
      find.text('This device at capture'),
    ],
    farEnd: find.text('Export reviewed archive'),
  ),
  SweptSurface(
    name: 'the readable food archive receipt',
    opensFrom: 'lib/features/account/food_archive_screen.dart',
    isInline: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.reach(find.byTooltip('Settings').last);
      await tools.reach(find.text('Your data'));
      await tools.reach(find.text('Readable food archive'));
      await tools.reach(find.text('Prepare archive'));
      // The harness replaces both preparation and sharing with synthetic fakes.
      // At 3× the review is several screens long. Read through its sections
      // rather than exhausting the bounded one-drag search for the last button.
      await tools.bring(find.text('Inside the ZIP'));
      await tools.bring(find.text('Whose data and what is left out'));
      await tools.bring(find.text('This device at capture'));
      await tools.reach(find.text('Export reviewed archive'));
    },
    arrived: find.text('Archive export receipt'),
    farEnd: find.text('Done'),
  ),
  SweptSurface(
    name: 'the food data export receipt',
    opensFrom: 'lib/features/account/export_review_screen.dart',
    isInline: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.reach(find.byTooltip('Settings').last);
      await tools.reach(find.text('Your data'));
      await tools.reach(find.text('Export food data (JSON)'));
      await pumpFrames(tester, frames: 20);
      await tools.bring(find.byKey(const Key('export-review-counts')));
      await tools.bring(find.byKey(const Key('export-review-exclusions')));
      // pumpHearthApp always replaces the OS adapter with a fake. The
      // receipt is reached without sending a file outside this test.
      await tools.reach(find.text('Export this device now'));
    },
    arrived: find.text('Export receipt'),
    farEnd: find.text('Done'),
  ),
  SweptSurface(
    name: 'changing the Diary to the week',
    opensFrom: 'lib/features/plan/plan_view_control.dart',
    isInline: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Diary');
      await tools.planView('Week');
    },
    arrived: find.byTooltip('Previous week'),
  ),
  SweptSurface(
    name: 'the weekly nutrition comparison',
    opensFrom: 'lib/features/plan/week_screen.dart',
    isInline: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Diary');
      await tools.planView('Week');
      await tools.weekContent('Nutrition');
    },
    arrived: find.byTooltip('Previous week'),
  ),
  SweptSurface(
    name: 'weekly meals and expanded slots',
    opensFrom: 'lib/features/plan/week_meals_view.dart',
    isInline: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await _openWeekMeals(tester, tools);
      await tools.reach(find.byKey(const ValueKey<String>('week-other-meals')));
    },
    arrived: find.text('Breakfast'),
    waypoints: <Finder>[
      _weekAction('week-meal-open-'),
      // Every slot that is not dinner has a card here, and the list is
      // derived from the enum rather than written out — so a slot added
      // later appears, and this sweep is what notices it did not.
      _weekAction('week-add-', suffix: '-preworkout'),
      _weekAction('week-add-', suffix: '-breakfast'),
      _weekAction('week-add-', suffix: '-lunch'),
    ],
    farEnd: _weekAction('week-add-', suffix: '-snack'),
  ),
  SweptSurface(
    name: 'adding dinner from its week card',
    opensFrom: 'lib/features/plan/week_meals_view.dart',
    isInline: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await _openWeekMeals(tester, tools);
      await tools.reach(_weekAction('week-add-', suffix: '-dinner'));
    },
    arrived: find.text('Log dinner'),
  ),
  SweptSurface(
    name: 'opening a recipe from the week',
    opensFrom: 'lib/features/plan/meal_source_actions.dart',
    isInline: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await _openWeekMeals(tester, tools);
      await tools.reach(find.byKey(const ValueKey<String>('week-other-meals')));
      await tools.reach(_weekAction('week-meal-open-'));
    },
    arrived: find.byType(RecipeDetailScreen),
    farEnd: find.text('Directions'),
  ),
  SweptSurface(
    name: 'cooking directly from the week',
    opensFrom: 'lib/features/plan/meal_source_actions.dart',
    isInline: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await _openWeekMeals(tester, tools);
      await tools.reach(find.byKey(const ValueKey<String>('week-other-meals')));
      await tools.reach(_weekAction('week-meal-cook-'));
    },
    arrived: find.byType(CookAlongScreen),
    farEnd: find.text('Mark done'),
  ),
  SweptSurface(
    name: 'choosing where to copy a day',
    opensFrom: 'lib/features/plan/day_picker_sheet.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Diary');
      // Behind the date's own menu where the row has one. Board A2
      // draws an arrow, the date and an arrow, so the day's two
      // secondary controls moved onto the date — but where the header
      // has given way and stacked them, copy is a button of its own
      // and a menu would be a step backwards.
      final Finder copy = find.byTooltip('Copy this day to other days');
      if (copy.evaluate().isEmpty) {
        await tools.reach(
          find.byKey(const ValueKey<String>('plan-date-label')),
        );
        await tools.reach(find.text('Copy this day to other days'));
      } else {
        await tools.reach(copy);
      }
    },
    arrived: find.text('Copy this day to'),
    farEnd: find.text('Cancel'),
  ),
  SweptSurface(
    name: "the day's targets",
    opensFrom: 'lib/features/plan/macro_targets_sheet.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Diary');
      // Where the targets came from, and how to change them, sit with
      // the figures they explain — behind "Nutrition details" since
      // board A2 collapsed the card to its headline.
      await tools.reach(find.text('Nutrition details'));
      await tools.reach(find.text('Change this week’s targets'));
    },
    arrived: find.text('Daily targets'),
    waypoints: <Finder>[find.text('Use these targets each new week')],
    farEnd: find.text('Save targets'),
  ),
  SweptSurface(
    name: 'ongoing target scope and stop controls',
    opensFrom: 'lib/features/plan/macro_targets_sheet.dart',
    isInline: true,
    withOngoingTargets: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Diary');
      await tools.reach(find.text('Nutrition details'));
      await tools.reach(find.text('Change ongoing targets'));
    },
    arrived: find.text('Daily targets'),
    waypoints: <Finder>[
      find.text('This week only'),
      find.text('From this week onward'),
      find.text('Save targets'),
    ],
    farEnd: find.text('Stop carrying forward after this week'),
  ),
  SweptSurface(
    name: 'the unsaved-work question',
    opensFrom: 'lib/app/widgets/unsaved_work_guard.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Recipes');
      await tools.reach(find.byKey(const Key('recipe-add')));
      await tools.reach(find.text('Write or paste a recipe'));
      // Dirty first: a clean editor leaves without asking, which is the
      // point of it, and would sweep nothing.
      await tester.enterText(find.byType(TextField).first, 'Short ribs');
      await tools.reach(find.text('Cancel'));
    },
    arrived: find.text('Keep editing'),
    farEnd: find.text('Discard'),
  ),
  SweptSurface(
    name: 'what you picked from a menu',
    opensFrom: 'lib/features/recipes/eat_out_screen.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Recipes');
      await tools.reach(find.byKey(const Key('recipe-add')));
      await tools.reach(find.text('Build what you ordered'));
      await tools.reach(find.text('Chopt'));
      await tools.reach(find.byKey(const Key('restaurant-build-order')));
      // Something has to be picked before there is anything to review.
      await tools.reach(find.text('Harvest Bowl'));
      await tools.reach(find.textContaining('item ·'));
    },
    arrived: find.text('What you picked'),
    farEnd: find.byTooltip('Drop Harvest Bowl'),
  ),
  SweptSurface(
    name: 'what to do about a line nothing published covers',
    opensFrom: 'lib/features/recipes/measurement_review_route.dart',
    recipes: <Recipe>[herbSalad()],
    foods: herbSaladFoods(),
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Recipes');
      await tools.reach(find.text('Herb salad'));
      await tools.reach(find.byKey(const Key('recipe-measurement-prompt')));
      await tools.reach(find.byKey(const Key('measurement-row-line-parsley')));
    },
    arrived: find.textContaining('No published measure for'),
    farEnd: find.text('Cancel'),
  ),
  SweptSurface(
    name: 'putting a line on the scale',
    opensFrom: 'lib/features/recipes/measurement_review_route.dart',
    recipes: <Recipe>[herbSalad()],
    foods: herbSaladFoods(),
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Recipes');
      await tools.reach(find.text('Herb salad'));
      await tools.reach(find.byKey(const Key('recipe-measurement-prompt')));
      await tools.reach(find.byKey(const Key('measurement-row-line-parsley')));
      await tools.reach(find.byKey(const Key('measurement-enter-weight')));
    },
    arrived: find.text('What did it weigh?'),
    farEnd: find.text('Cancel'),
  ),
  SweptSurface(
    name: 'choosing which preparation a line meant',
    opensFrom: 'lib/features/recipes/measurement_review_route.dart',
    recipes: <Recipe>[salad()],
    foods: saladFoods().values.toList(),
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Recipes');
      await tools.reach(find.text('Chicken salad'));
      await tools.reach(find.byKey(const Key('recipe-measurement-prompt')));
      await tools.reach(find.byKey(const Key('measurement-row-line-lettuce')));
    },
    arrived: find.text('How was the lettuce?'),
    waypoints: <Finder>[find.text('Remember this for my household')],
    farEnd: find.text('Cancel'),
  ),
  SweptSurface(
    name: 'choosing when a library usual was eaten',
    opensFrom: 'lib/features/recipes/usual_order_destination_sheet.dart',
    recipes: <Recipe>[savedUsual()],
    foods: usualMenuFoods(),
    open: (WidgetTester tester, SweepTools tools) async {
      await _openUsual(tools);
      await tools.reach(find.byKey(const Key('usual-log-saved-usual')));
    },
    arrived: find.text('Which day and meal?'),
    waypoints: <Finder>[find.text('Dinner'), find.text('Review portion')],
    farEnd: find.text('Cancel'),
  ),
  SweptSurface(
    name: 'the saved restaurant order customization receipt',
    opensFrom: 'lib/features/recipes/eat_out_screen.dart',
    isInline: true,
    recipes: <Recipe>[savedUsual()],
    foods: usualMenuFoods(),
    open: (WidgetTester tester, SweepTools tools) async {
      await _openUsual(tools);
      await tools.reach(find.byKey(const Key('usual-customize-saved-usual')));
    },
    // The stage's own title, at the top of it. The receipt's heading names
    // the order being changed, and on a 320pt phone at three times the text
    // that heading is below the fold and not built — which would make
    // "never opened" and "opened and scrolled" the same answer.
    arrived: find.text('Adjust the order'),
    waypoints: <Finder>[
      find.text('Base'),
      find.text('Added'),
      find.text('Removed'),
    ],
    farEnd: find.byKey(const Key('usual-review-variation')),
  ),
  SweptSurface(
    name: 'leaving an unsaved restaurant variation',
    opensFrom: 'lib/features/recipes/eat_out_screen.dart',
    recipes: <Recipe>[savedUsual()],
    foods: usualMenuFoods(),
    open: (WidgetTester tester, SweepTools tools) async {
      await _openUsual(tools);
      await tools.reach(find.byKey(const Key('usual-customize-saved-usual')));
      await tools.reach(find.byTooltip('Back to the menu'));
    },
    arrived: find.text('Leave these choices?'),
    farEnd: find.text('Discard choices'),
  ),
  SweptSurface(
    name: 'reviewing unavailable saved restaurant components',
    // The review, the refusal and the revalidation moved out of the
    // restaurant screen when the library grew a saved-orders half: both
    // screens log a usual, and only one copy of these guards may exist.
    opensFrom: 'lib/features/recipes/log_usual_order.dart',
    recipes: <Recipe>[savedUsual(missing: true)],
    foods: usualMenuFoods(),
    open: (WidgetTester tester, SweepTools tools) async {
      await _openUsual(tools);
      await tools.reach(find.byKey(const Key('usual-log-saved-usual')));
    },
    arrived: find.text('Review saved components'),
    waypoints: <Finder>[find.textContaining('House sauce')],
    farEnd: find.text('Cancel'),
  ),
  SweptSurface(
    name: "the shopping list's setup",
    opensFrom: 'lib/features/shopping/shopping_screen.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Shopping');
      await tools.reach(find.text('More'));
      await tools.reach(find.text('Manage list'));
    },
    arrived: find.text('Include seasonings'),
    // The build's explanation, which is last now that clearing has moved out
    // to the list itself. Still the thing furthest down: a sheet whose bottom
    // nobody has looked at is a sheet that overflows at three times the text
    // without anybody finding out.
    farEnd: find.textContaining('Replaces what the plan put here'),
  ),
  SweptSurface(
    name: 'the shopping list with completed items included',
    opensFrom: 'lib/features/shopping/shopping_screen.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Shopping');
      await tools.reach(find.text('All'));
    },
    arrived: find.text('1 item'),
    farEnd: find.text('At home 0'),
  ),
  SweptSurface(
    name: 'the shopping list options and help',
    opensFrom: 'lib/features/shopping/shopping_screen.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Shopping');
      await tools.reach(find.text('More'));
      await tools.reach(find.text('List help'));
    },
    arrived: find.textContaining('Tap an item when bought.'),
    farEnd: find.text('Clear the list'),
  ),
  SweptSurface(
    name: 'needed, have and buy amounts',
    opensFrom: 'lib/features/shopping/shopping_amount_sheet.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Shopping');
      await tools.reach(find.text('2 lb'));
    },
    arrived: find.text('Total needed'),
    farEnd: find.text('Remove from list'),
  ),
  SweptSurface(
    name: 'the shopping export review',
    opensFrom: 'lib/features/shopping/shopping_export_sheet.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Shopping');
      await tools.reach(find.text('More'));
      await tools.reach(find.text('Share or export'));
    },
    arrived: find.text('Take the list with you'),
    // Read the handoff explanation without copying or opening anything.
    farEnd: find.textContaining('Copy keeps the whole remaining list'),
  ),
  SweptSurface(
    name: 'putting something on the shopping list',
    opensFrom: 'lib/features/shopping/add_to_list_sheet.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Shopping');
      await tools.reach(find.text('Add item'));
    },
    arrived: find.text('What do you need?'),
    // The recipe the sweep fixture carries, which with nothing typed is the
    // last row the sheet offers. Reaching it is the whole question at three
    // times the text: the heading, the explanation and the search field are
    // together taller than the sheet is allowed to be, so the results are
    // off the bottom unless the sheet scrolls as one thing.
    farEnd: find.text('Slow chilli with all the trimmings'),
  ),
  SweptSurface(
    name: 'an optional amount before adding a plain shopping item',
    opensFrom: 'lib/features/shopping/add_to_list_sheet.dart',
    isInline: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Shopping');
      await tools.reach(find.text('Add item'));
      await tester.enterText(
        await tools.bring(find.byKey(const Key('manual-item-name'))),
        'Coffee',
      );
      await pumpFrames(tester, frames: 4);
      await tools.reach(find.byKey(const Key('manual-item-add-amount')));
      await tester.enterText(
        await tools.bring(find.byKey(const Key('manual-item-amount'))),
        '1/2',
      );
      await pumpFrames(tester, frames: 4);
    },
    arrived: find.byKey(const Key('manual-item-amount')),
    waypoints: <Finder>[find.byKey(const Key('manual-item-unit'))],
    farEnd: find.byKey(const Key('manual-item-add')),
  ),
  SweptSurface(
    name: 'pasting shopping items before review',
    opensFrom: 'lib/features/shopping/paste_items_sheet.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Shopping');
      await tools.reach(find.text('Add item'));
      await tools.reach(find.byKey(const Key('paste-items-open')));
      await tester.enterText(
        await tools.bring(find.byKey(const Key('paste-items-input'))),
        'Ground beef\nEggs\nEggs\nCoffee 500g',
      );
      // Read the enabled button after its disabled-to-enabled transition.
      await pumpFrames(tester, frames: 20);
    },
    arrived: find.byKey(const Key('paste-items-input')),
    farEnd: find.byKey(const Key('paste-items-review')),
  ),
  SweptSurface(
    name: 'reviewing pasted shopping items and their amounts',
    opensFrom: 'lib/features/shopping/paste_items_sheet.dart',
    isInline: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Shopping');
      await tools.reach(find.text('Add item'));
      await tools.reach(find.byKey(const Key('paste-items-open')));
      await tester.enterText(
        await tools.bring(find.byKey(const Key('paste-items-input'))),
        'Ground beef\nEggs\nEggs\nCoffee 500g',
      );
      await pumpFrames(tester, frames: 4);
      await tools.reach(find.byKey(const Key('paste-items-review')));
      await tools.bring(find.text('Already on the list · will skip'));
      expect(find.text('Already on the list · will skip'), findsOneWidget);
      await tools.reach(find.byKey(const Key('paste-add-amount-1')));
      await tester.enterText(
        await tools.bring(find.byKey(const Key('paste-1-amount'))),
        '12',
      );
      await pumpFrames(tester, frames: 4);
    },
    arrived: find.byKey(const Key('paste-1-amount')),
    waypoints: <Finder>[
      find.byKey(const Key('paste-1-unit')),
      find.text('Repeated in this paste · will skip'),
      find.byKey(const Key('paste-name-3')),
    ],
    farEnd: find.byKey(const Key('paste-items-save')),
  ),
  SweptSurface(
    name: 'reviewing unresolved recipe ingredient groups',
    withLabelReader: true,
    opensFrom: 'lib/features/recipes/match_review_screen.dart',
    isInline: true,
    open: _openIngredientReview,
    arrived: find.text('Matches'),
    waypoints: <Finder>[
      find.text('2 tbsp olive oil, divided'),
      find.byKey(const Key('match-0-search')),
      find.byKey(const Key('match-0-scan')),
      find.byKey(const Key('match-0-label')),
      find.byKey(const Key('match-0-manual')),
      find.byKey(const Key('match-0-skip')),
      find.text('200 g cottage cheese, well drained'),
    ],
    farEnd: find.byKey(const Key('match-review-apply')),
  ),
  SweptSurface(
    name: 'searching with an authored recipe ingredient',
    withLabelReader: true,
    opensFrom: 'lib/features/foods/food_picker.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await _openIngredientReview(tester, tools);
      await tools.reach(find.byKey(const Key('match-0-search')));
    },
    arrived: find.text('For this ingredient'),
    waypoints: <Finder>[find.byKey(const Key('ingredient-picker-label'))],
    farEnd: find.byKey(const Key('ingredient-picker-manual')),
  ),
  SweptSurface(
    name: 'reading a label for an authored recipe ingredient',
    withLabelReader: true,
    opensFrom: 'lib/features/foods/read_label_sheet.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await _openIngredientReview(tester, tools);
      await tools.reach(find.byKey(const Key('match-0-label')));
    },
    arrived: find.text('Read the label'),
    waypoints: <Finder>[
      find.text('For this ingredient'),
      find.text('Nutrition label (back)'),
      find.text('Package size (front)'),
    ],
    farEnd: find.text('Enter it manually instead'),
  ),
  SweptSurface(
    name: 'entering nutrition for an authored recipe ingredient',
    opensFrom: 'lib/features/foods/ingredient_food_capture.dart',
    isInline: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await _openIngredientReview(tester, tools);
      await tools.reach(find.byKey(const Key('match-0-manual')));
    },
    arrived: find.text('For this ingredient'),
    waypoints: <Finder>[find.text('2 tbsp olive oil, divided')],
    farEnd: find.text('Save'),
  ),
  SweptSurface(
    name: 'choosing something to log',
    opensFrom: 'lib/features/plan/log_sheet.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Diary');
      await tools.reach(find.byTooltip('Add to breakfast'));
    },
    arrived: find.text('Log breakfast'),
  ),
  SweptSurface(
    name: 'the saved daily calorie contributors',
    opensFrom: 'lib/features/plan/nutrient_contributors_flow.dart',
    isInline: true,
    withLoggedMeal: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Diary');
      // The figures are behind "Nutrition details" now: board A2's card
      // is the headline, the bar, the totals line and a way to the rest.
      await tools.reach(find.text('Nutrition details'));
      await tools.reach(find.byKey(const Key('macro-total-calories')));
    },
    arrived: find.text('Calories contributors'),
    waypoints: <Finder>[
      find.text('Logged meals'),
      find.byKey(const Key('contributor-known-open-e1')),
    ],
    farEnd: find.byKey(const Key('contributor-known-improve-e1')),
  ),
  SweptSurface(
    name: 'missing information in a daily nutrient receipt',
    opensFrom: 'lib/features/plan/nutrient_contributors_screen.dart',
    isInline: true,
    withLoggedMeal: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Diary');
      await tools.reach(find.text('Nutrition details'));
      await tools.reach(find.byKey(const Key('minor-total-fiber')));
    },
    arrived: find.text('Fiber contributors'),
    waypoints: <Finder>[
      find.text('Missing information'),
      find.byKey(const Key('contributor-missing-open-e1')),
    ],
    farEnd: find.byKey(const Key('contributor-missing-improve-e1')),
  ),
  SweptSurface(
    name: 'frozen details from a daily nutrient contributor',
    opensFrom: 'lib/features/plan/nutrient_contributors_flow.dart',
    isInline: true,
    withLoggedMeal: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Diary');
      // The figures are behind "Nutrition details" now: board A2's card
      // is the headline, the bar, the totals line and a way to the rest.
      await tools.reach(find.text('Nutrition details'));
      await tools.reach(find.byKey(const Key('macro-total-calories')));
      await tools.reach(find.byKey(const Key('contributor-known-open-e1')));
    },
    arrived: find.text('Logged details'),
    waypoints: <Finder>[
      find.textContaining('Calories:'),
      find.textContaining('Cholesterol:'),
      find.text('Edit portion'),
      find.text('View current recipe'),
    ],
    farEnd: find.text('Close'),
  ),
  SweptSurface(
    name: 'improving the current recipe from a daily nutrient receipt',
    opensFrom: 'lib/features/plan/nutrient_contributors_flow.dart',
    isInline: true,
    withLoggedMeal: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Diary');
      await tools.reach(find.text('Nutrition details'));
      await tools.reach(find.byKey(const Key('minor-total-fiber')));
      await tools.reach(
        find.byKey(const Key('contributor-missing-improve-e1')),
      );
      // The established editor loads the synthetic recipe asynchronously.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await pumpFrames(tester, frames: 20);
    },
    arrived: find.text('Edit recipe'),
    farEnd: find.text('Cancel'),
  ),
  SweptSurface(
    name: 'frozen logged nutrition and its actions',
    opensFrom: 'lib/features/plan/logged_details_sheet.dart',
    withLoggedMeal: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Diary');
      await tools.reach(
        find.byTooltip('Edit Slow chilli with all the trimmings'),
      );
      await tools.reach(find.text('View logged details'));
    },
    arrived: find.text('Logged details'),
    waypoints: <Finder>[
      find.textContaining('Calories:'),
      find.textContaining('Protein:'),
      find.textContaining('Carbohydrate:'),
      find.textContaining('Fat:'),
      find.textContaining('Fiber:'),
      find.textContaining('Sodium:'),
      find.textContaining('Cholesterol:'),
      find.text('Edit portion'),
      find.text('View current recipe'),
    ],
    farEnd: find.text('Close'),
  ),
  SweptSurface(
    name: "a meal's own options",
    opensFrom: 'lib/features/plan/day_screen.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Diary');
      // Long press keeps the options shortcut; tapping now opens the source.
      final Finder meal = await tools.bring(
        find.text('Slow chilli with all the trimmings'),
      );
      await tester.longPress(meal);
      await pumpFrames(tester, frames: 12);
    },
    arrived: find.text('Edit portion'),
  ),
  for (final String state in <String>[
    'current',
    'removed serving',
    'unavailable',
    'lookup error',
  ])
    SweptSurface(
      name: 'read-only food details: $state',
      opensFrom: 'lib/features/foods/food_detail_screen.dart',
      isInline: true,
      createOverrides: state == 'lookup error'
          ? () => <Object>[
              foodByIdProvider('f-yoghurt').overrideWith(
                (ref) async => throw StateError('Synthetic lookup failure'),
              ),
            ]
          : null,
      open: (WidgetTester tester, SweepTools tools) async {
        // The Plan navigation contract has dedicated interaction coverage.
        // Reuse the sweep's food fixture to walk every detail branch itself.
        Navigator.of(tester.element(find.byType(Scaffold).last)).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => FoodDetailScreen(
              foodId: state == 'unavailable' ? 'missing-food' : 'f-yoghurt',
              servingOptionId: state == 'removed serving' ? 'removed' : null,
            ),
          ),
        );
        await pumpFrames(tester, frames: 20);
      },
      arrived: find.text(switch (state) {
        'unavailable' => 'Food unavailable',
        'lookup error' => 'Could not open this food',
        _ => 'Current default serving',
      }),
      waypoints: state == 'current' || state == 'removed serving'
          ? <Finder>[find.text('Calories'), find.text('Cholesterol')]
          : <Finder>[],
      farEnd: find.text('Go back'),
    ),
  SweptSurface(
    name: 'which meal to log food to',
    opensFrom: 'lib/features/plan/log_slot_sheet.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Diary');
      await tools.reach(find.text('Log food'));
    },
    arrived: find.text('Log food to'),
    // Preworkout is the first row and Snacks the last, so the two together
    // say the sheet scrolls end to end at three times the text.
    waypoints: <Finder>[find.text('Preworkout')],
    farEnd: find.text('Snacks'),
  ),
  SweptSurface(
    // Not a sheet: a branch inside the day's summary card. The guard cannot
    // find this one by reading the source, which is exactly why the list is
    // written by hand rather than generated from it.
    name: 'the expanded day summary',
    opensFrom: 'lib/features/plan/day_screen.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Diary');
      await tools.reach(find.text('Nutrition details'));
    },
    arrived: find.text('Less'),
    farEnd: find.text('Cholesterol'),
  ),
  SweptSurface(
    name: 'per-serving recipe nutrition',
    opensFrom: 'lib/features/recipes/recipe_detail_screen.dart',
    isInline: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Recipes');
      await tools.reach(find.text('Slow chilli with all the trimmings'));
      await openNutritionDetails(tester);
      await tools.bring(find.text('Per serving'));
    },
    arrived: find.ancestor(
      of: find.text('Per serving'),
      matching: find.byWidgetPredicate(
        (Widget widget) => widget is ChoiceChip && widget.selected,
      ),
    ),
    farEnd: find.text('Directions'),
  ),
  SweptSurface(
    name: 'whole-dish recipe nutrition',
    opensFrom: 'lib/features/recipes/recipe_detail_screen.dart',
    isInline: true,
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Recipes');
      await tools.reach(find.text('Slow chilli with all the trimmings'));
      await openNutritionDetails(tester);
      await tools.reach(find.text('Whole dish'));
    },
    arrived: find.ancestor(
      of: find.text('Whole dish'),
      matching: find.byWidgetPredicate(
        (Widget widget) => widget is ChoiceChip && widget.selected,
      ),
    ),
    farEnd: find.text('Directions'),
  ),
  SweptSurface(
    name: 'planning the recipe being read',
    opensFrom: 'lib/features/recipes/recipe_plan_sheet.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Recipes');
      await tools.reach(find.text('Slow chilli with all the trimmings'));
      await tools.reach(find.text('Plan'));
    },
    arrived: find.text('My plan'),
    farEnd: find.text('Cancel'),
  ),
  SweptSurface(
    name: 'choosing the recipe plan date',
    opensFrom: 'lib/features/recipes/recipe_plan_sheet.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Recipes');
      await tools.reach(find.text('Slow chilli with all the trimmings'));
      await tools.reach(find.text('Plan'));
      await tools.reach(find.byKey(const ValueKey<String>('recipe-plan-date')));
    },
    arrived: find.text('Plan date'),
    farEnd: find.text('Cancel'),
  ),
  SweptSurface(
    name: 'shopping for the recipe being read',
    opensFrom: 'lib/features/shopping/add_to_list_sheet.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Recipes');
      await tools.reach(find.text('Slow chilli with all the trimmings'));
      await tools.reach(find.text('Shop'));
    },
    // The sheet's own heading, which is at the top of it. This used to be
    // 'How many', the label over one line's stepper — and that sits below
    // the ingredient list, so at 3× on a small phone it is past the fold and
    // a lazy list has not built it yet. Arrival is asserted without
    // scrolling, so an arrival landmark has to be something the sheet shows
    // on its first frame. 'How many' is still walked to, as a waypoint.
    arrived: find.textContaining(
      RegExp(r'^(Add ingredients|What do you need)'),
    ),
    waypoints: <Finder>[find.text('How many')],
    farEnd: find.text('Add to the list'),
  ),
  SweptSurface(
    name: 'the recipe filters',
    opensFrom: 'lib/features/recipes/recipe_filters_sheet.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Recipes');
      await tools.reach(find.textContaining(RegExp(r'^Filters')));
    },
    arrived: find.text('Filter recipes'),
    farEnd: find.text('Done'),
  ),
  SweptSurface(
    name: 'the ways to add a recipe',
    isRoutedScreen: true,
    opensFrom: 'lib/features/recipes/add_recipe_screen.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Recipes');
      await tools.reach(find.byKey(const Key('recipe-add')));
    },
    // The screen's own title, not its first row: at three times the text
    // the heading and its one line of lead fill a 320pt phone, so the rows
    // are below the fold and a lazy list has not built them. `arrived` is
    // checked where the sweep lands; the rows are waypoints, which are
    // scrolled to.
    arrived: find.text('Add a recipe'),
    waypoints: <Finder>[
      find.text('Write or paste a recipe'),
      find.text('Create with AI'),
    ],
    farEnd: find.text('Build what you ordered'),
  ),
  SweptSurface(
    name: 'importing a recipe from a link',
    isRoutedScreen: true,
    opensFrom: 'lib/features/recipes/recipe_import_screen.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Recipes');
      await tools.reach(find.byKey(const Key('recipe-add')));
      await tools.reach(find.text('Import from a link'));
    },
    arrived: find.text('Import a recipe'),
    waypoints: <Finder>[
      find.text('From a link'),
      find.text('Recipe link'),
      find.text("You'll review the result"),
    ],
    farEnd: find.text('Use photos instead'),
  ),
  SweptSurface(
    name: 'importing a recipe from pictures',
    isRoutedScreen: true,
    opensFrom: 'lib/features/recipes/recipe_import_screen.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Recipes');
      await tools.reach(find.byKey(const Key('recipe-add')));
      await tools.reach(find.text('Import photos or screenshots'));
    },
    arrived: find.text('Import photos'),
    waypoints: <Finder>[
      find.text('Choose pictures'),
      find.textContaining('images'),
    ],
    farEnd: find.text('Use a link instead'),
  ),
  SweptSurface(
    name: 'what the household has decided about matching',
    isRoutedScreen: true,
    opensFrom: 'lib/features/foods/matching_preferences_screen.dart',
    foods: <Food>[_preferredBeans()],
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Foods');
      await tools.reach(find.byIcon(Icons.more_vert));
      await tools.reach(find.text('Household preferences'));
    },
    arrived: find.text('Household preferences'),
    waypoints: <Finder>[
      find.text('Two different choices'),
      find.text('Foods you prefer'),
    ],
    farEnd: find.textContaining('Remembered wording wins'),
  ),
  SweptSurface(
    name: 'the ways to add a food',
    opensFrom: 'lib/features/foods/add_food_sheet.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Foods');
      await tools.reach(find.text('Add food'));
    },
    arrived: find.text('Scan a barcode'),
    // The last row, and the one a short screen loses first. The harness has
    // no label reader, so the middle row is not there to reach.
    farEnd: find.text('Enter it by hand'),
  ),
  // The two screens S06 split the food editor into. Both are pushed from
  // `food_editor_screen.dart`, which was written down in `notSweptYet` for
  // its duplicate warning — and that entry was per *file*, so these two
  // would have shipped unwalked behind somebody else's reason, which is the
  // exact failure that entry's own note warned about. The entry is gone now
  // that the file is swept; the fact it carried is kept here, because a
  // guard cannot hold what nobody wrote down:
  //
  // **The duplicate warning is not walked by this sweep.** It is an
  // AlertDialog this same file opens, and it is walked at three times the
  // text by `use_existing_test.dart` instead — reaching it needs two foods
  // that look alike, which the sweep fixture has no reason to have. Task
  // e31da6f0.
  SweptSurface(
    name: 'serving sizes and the package',
    opensFrom: 'lib/features/foods/food_editor_screen.dart',
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Foods');
      // Tapping a food in the library opens the editor itself; there is no
      // detail screen in between.
      await tools.reach(find.text('Greek yoghurt'));
      await tools.reach(find.byKey(const Key('edit-serving-and-package')));
    },
    arrived: find.text('Serving sizes'),
    waypoints: <Finder>[find.text('Package & nutrition')],
    farEnd: find.text('Use these portions'),
  ),
  SweptSurface(
    name: 'the question Save asks about a package',
    opensFrom: 'lib/features/foods/food_editor_screen.dart',
    foods: <Food>[_unreviewedPackage()],
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Foods');
      await tools.reach(find.text('Oat clusters'));
      // A saved `PackageNutrition` is reviewed by definition — rule 4 is why
      // — so the state this screen exists for lives only in the draft, and
      // the only way to reach it is to type it. The food brings its pack
      // size; the count and the serving it counts are what is missing.
      await tools.reach(find.byKey(const Key('edit-serving-and-package')));
      await tester.enterText(
        await tools.bring(
          find.descendant(
            of: find
                .ancestor(
                  of: find.text('Servings per package'),
                  matching: find.byType(Column),
                )
                .first,
            matching: find.byType(TextField),
          ),
        ),
        '3',
      );
      await pumpFrames(tester, frames: 4);
      // By key, not by hint text: the hint renders inside the collapsed
      // field as well as in the opened menu, and the menu's copy sits under
      // an IgnorePointer.
      await tools.reach(
        find.byKey(const ValueKey<String>('package-serving-null')),
      );
      await tester.tap(find.text('1/2 cup').last);
      await pumpFrames(tester, frames: 8);
      await tools.reach(find.text('Use these portions'));
      await tools.reach(find.widgetWithText(FilledButton, 'Save'));
    },
    arrived: find.text('One package'),
    waypoints: <Finder>[find.text('Servings per package')],
    farEnd: find.text('Confirm & save food'),
  ),
  SweptSurface(
    name: 'setting up a multipack',
    opensFrom: 'lib/features/foods/serving_and_package_screen.dart',
    // Reached from a food that already is one, rather than by working the
    // relationship dropdown: at three times the text its five labels are
    // long sentences that wrap inside the closed field as readily as in the
    // open menu, and the sweep would be testing the finder rather than the
    // screen. What this surface is about starts on the other side of that
    // tap, and `multipack_test.dart` walks the tap itself at 1x.
    foods: <Food>[_savedMultipack()],
    open: (WidgetTester tester, SweepTools tools) async {
      await tools.tab('Foods');
      await tools.reach(find.text('Yoghurt pots'));
      await tools.reach(find.byKey(const Key('edit-serving-and-package')));
      await tools.reach(find.byKey(const Key('open-multipack')));
    },
    arrived: find.text('One inner container'),
    waypoints: <Finder>[find.text('One outer package')],
    farEnd: find.textContaining('separate portions'),
  ),
];

/// A food whose package relationship was entered and never confirmed.
///
/// Exactly what S34 exists for: everything valid, and one thing still
/// somebody's to say. Pressing Save on it opens the review.
Food _unreviewedPackage() => aFood(
  'Oat clusters',
  id: 'f-oats-pack',
  packSize: Quantity.of(14, Units.ounce),
  servingOptions: <ServingOption>[
    ServingOption(
      id: 'oat-cup',
      label: '1/2 cup',
      amount: Quantity.of(0.5, Units.cup),
      macros: const Macros(kcal: 210, proteinG: 5, carbG: 36, fatG: 6),
    ),
  ],
);

/// A six-pot multipack, already reviewed (S35).
///
/// Built through the draft rather than by hand, so the record is the one the
/// editor really writes -- a version-2 `multipack` relation, confirmed --
/// rather than a hand-assembled lookalike that could stay valid here while
/// the real one stopped being.
Food _savedMultipack() => const FoodDraft(
  name: 'Yoghurt pots',
  packSize: '6 pieces',
  servingsPerPackage: '6',
  packageServingId: 'pot',
  packageEquivalence: PackageEquivalence.multipack,
  servings: <ServingDraft>[
    ServingDraft(id: 'pot', amount: '170', unitId: 'g', kcal: '100'),
  ],
).confirmPackageNutrition().toFood(idFactory: _yoghurtId);

String _yoghurtId() => 'f-yoghurt-pack';

/// A household preference, so S24 has something in its first list.
///
/// The remembered half is left empty on purpose: it is written by a tap on
/// another screen, and seeding the table from here would be the sweep
/// arranging a state the app never produces.
Food _preferredBeans() => aFood(
  'Black beans',
  id: 'f-preferred-beans',
  brand: 'Everyday Pantry',
  isDefault: true,
  servingOptions: <ServingOption>[
    aServing(amount: 100, unit: Units.gram, macros: const Macros(kcal: 91)),
  ],
);

Future<void> _openUsual(SweepTools tools) async {
  await tools.tab('Recipes');
  await tools.reach(find.text('Add'));
  await tools.reach(find.text('Build what you ordered'));
  await tools.reach(find.text('Corner Kitchen'));
}

class _InterruptedCookProgress extends FakeCookSessionStore {
  _InterruptedCookProgress({required this.reset});

  final bool reset;
  bool _failed = false;

  @override
  Future<StoredCookProgress?> read(String recipeId, {required DateTime now}) {
    if (!reset && !_failed) {
      _failed = true;
      return Future<StoredCookProgress?>.error(
        StateError('Synthetic interrupted cook read'),
      );
    }
    return super.read(recipeId, now: now);
  }

  @override
  Future<void> clear(String recipeId) {
    if (reset && !_failed) {
      _failed = true;
      return Future<void>.error(StateError('Synthetic interrupted cook reset'));
    }
    return super.clear(recipeId);
  }
}

Future<void> _openIngredientReview(
  WidgetTester tester,
  SweepTools tools,
) async {
  await tools.tab('Recipes');
  await tools.reach(find.text('Add'));
  await tools.reach(find.text('Write or paste a recipe'));
  await tester.enterText(
    await tools.bring(find.widgetWithText(TextField, 'Braised short ribs')),
    'Ingredient review supper',
  );
  final Finder ingredients = find.byWidgetPredicate(
    (Widget widget) =>
        widget is TextField &&
        (widget.decoration?.hintText ?? '').startsWith('2 tbsp olive oil'),
  );
  await tester.enterText(
    await tools.bring(ingredients),
    '2 tbsp olive oil, divided\n200 g cottage cheese, well drained',
  );
  await pumpFrames(tester, frames: 12);
  await tools.reach(find.textContaining('Find nutrition for'));
}

/// Surfaces that open a sheet or a dialog and are **not** swept yet.
///
/// Each needs a reason, and the reason is meant to be uncomfortable to write.
/// The list exists so that what is uncovered is *enumerated* rather than
/// unknown — and so that adding a new sheet has to pass through a decision
/// rather than through nobody noticing.
const Map<String, String> notSweptYet = <String, String>{
  'lib/features/house/ha_connect_route.dart': 'The Home Assistant setup screen, pushed from the House tab. Its whole content is a credential form whose states are driven by a live probe against an endpoint and a long-lived token, and the harness has neither. Sweeping it would mean asserting against the one state it can reach, which is the not-connected empty view the House tab already shows.',
  'lib/features/account/settings_screen.dart':
      'Confirmation dialogs for sign-out and delete. Reaching them needs a '
      'signed-in session the widget harness does not have.',
  'lib/features/foods/menu_import_screen.dart':
      'The reimport review, which asks what to do with menu rows the new '
      'document does not mention. Its behaviour is covered by '
      'menu_reimport_screen_test.dart; it is NOT walked at large text by '
      'anything. Reaching it takes two screens and a pasted document, and at '
      'twice the text on a 320-point phone the lazy lists on the way have '
      'not built the controls the walk needs — the attempt spent its time '
      'scrolling rather than saying anything about the dialog. Said plainly '
      'rather than left as a test that looks like coverage. It is an '
      'AlertDialog with `scrollable: true`, the shape that held for the '
      'duplicate warning at three times the text, so the risk is low and '
      'unmeasured rather than unknown.',
  'lib/features/foods/merge_screen.dart':
      'The merge review sheet. Walked at three times the text by '
      'merge_screen_test.dart instead — it needs two foods that look '
      'alike in the library, which the sweep fixture has no reason to '
      'carry, and the flow sweep cannot make one up.',
  'lib/features/foods/read_walmart_link_sheet.dart':
      'Dedicated walmart_link_sheet_test.dart and walmart_link_render_test.dart '
      'exercise picker, read, cancel, miss and retry with synthetic responses, '
      'including 320px at 200% and 300%; the general sweep has no reader.',
  'lib/features/plan/week_template_sheet.dart':
      'Saving and applying a week both need a week with something in it.',
  'lib/features/recipes/collections_sheet.dart':
      'Opened from a recipe that is in the library, on its detail screen.',
  'lib/features/recipes/recipe_editor_screen.dart':
      'The four ways out of an ingredient whose matched food has no serving '
      'in the unit the line is written in (`_showFixOptions`, a sheet). '
      'Several screens into the editor, and it needs a recipe carrying '
      'exactly that mismatch, which the sweep fixture has no reason to. It '
      'opens two surfaces now, not one: `_showFixOptions` and the published-'
      'measure sheet that "Look up what a cup weighs" leads to. Both are '
      'walked elsewhere — the first by ingredient_capture_test.dart, the '
      'second by published_measure_lookup_flow_test.dart, which ends on a '
      '320x568 phone at three times the text for exactly this reason. This '
      'sentence said "it is the only surface this file opens" until the '
      'second one was added, which is the stale-reason failure the paragraph '
      'below warns about, committed by the person who wrote the warning. '
      'The reason here used to read "a '
      'discard-changes dialog, reachable only from a dirty editor", and '
      'there is no dialog in this file at all — that question belongs to '
      'unsaved_work_guard.dart, which this sweep does walk. A per-file guard '
      'is only as good as its reason: excusing a file for a surface it does '
      'not have would have let the one it does have ship unwalked, which is '
      'the exact failure this list exists to prevent.',
};

/// Opens cook-along's labelled actions menu (review N18).
///
/// Start over and the view toggle moved out of the icon row into a menu
/// whose entries carry their words.
Future<void> openCookActions(SweepTools tools) =>
    tools.reach(find.byKey(const ValueKey<String>('cook-more')));

/// Opens the ingredient checklist the way the width in play offers it.
///
/// A wide bar has Ingredients as a labelled button; a narrow one has it in
/// the menu. Never via the menu when the button is there: an open menu's
/// barrier covers the bar and would swallow the tap.
Future<void> openCookIngredientsFor(SweepTools tools) async {
  final Finder button = find.byKey(const ValueKey<String>('cook-ingredients'));
  if (button.evaluate().isNotEmpty) {
    await tools.reach(button);
    return;
  }
  await openCookActions(tools);
  await tools.reach(find.text('Ingredients'));
}
