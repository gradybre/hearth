import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hearth/app/shell/destinations.dart';
import 'package:hearth/app/shell/launch_target.dart';
import 'package:hearth/app/shell/sections.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/planning/day_progress.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/planning/week.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';
import '../../support/swept_surfaces.dart';

/// Every screen, at every text size, in both themes (spec §6.3).
///
/// The existing scaling test drives a synthetic specimen. This drives the real
/// thing, because the bugs are in the screens: an empty state whose artwork
/// does not shrink, a header whose buttons run out of row, a card built for one
/// line of a title.
///
/// Dynamic type is *honoured*, not capped — so the correct behaviour at 3x is
/// that the layout gives way, never that the text stops growing. A failure here
/// is an overflow, which Flutter reports as an exception rather than as a
/// visibly broken screen.
void main() {
  Recipe chilli() => aRecipe(
    id: 'r-chilli',
    // Long on purpose: a short title fits anywhere and proves nothing.
    title: 'Slow-braised beef chilli with charred poblano and lime crema',
    servings: 4,
    sections: <RecipeSection>[
      aSection(
        id: 's1',
        ingredients: <RecipeIngredient>[
          anIngredient(
            'ground beef',
            amount: 2,
            unit: Units.pound,
            sectionId: 's1',
          ),
          anIngredient('cumin', amount: 2, unit: Units.tsp, sectionId: 's1'),
        ],
        steps: <RecipeStep>[
          aStep(
            'Brown the beef over a high heat until it has taken real colour, '
            'about eight minutes, then set it aside to rest.',
            sectionId: 's1',
          ),
        ],
      ),
    ],
  );

  Food yoghurt() => Food(
    id: 'f-yoghurt',
    householdId: 'household-1',
    name: 'Full-fat Greek yoghurt, strained',
    brand: 'A brand with a fairly long name',
    source: FoodSource.manual,
    servingOptions: <ServingOption>[
      ServingOption(
        id: 'o1',
        label: '170 g pot',
        amount: Quantity.of(170, Units.gram),
        macros: const Macros(kcal: 160, proteinG: 15, carbG: 8, fatG: 8),
      ),
    ],
  );

  MealPlanEntry tonight() => const MealPlanEntry(
    id: 'e1',
    dayId: 'day-1',
    slot: MealSlot.dinner,
    refType: PlanRefType.recipe,
    refId: 'r-chilli',
    servings: 4,
  );

  /// The four tabs, by the label the shell shows.
  const List<String> tabs = <String>['Diary', 'Recipes', 'Shopping', 'Foods'];

  /// The tab itself, rather than the word printed on it.
  ///
  /// `find.text` was reaching these, which meant the walk quietly stopped
  /// testing anything the moment the bar had no room to print four words —
  /// and a tab you cannot reach at three times the text is exactly the bug
  /// this sweep is for. The key is on the tab whether or not it is labelled.
  Finder tabAt(String path) => find.byKey(ValueKey<String>('tab-$path'));

  /// Default, the reflow threshold, the stack threshold, and the largest iOS
  /// accessibility size.
  const List<double> scales = <double>[1.0, 1.4, 2.0, 3.0];

  /// A phone, a small phone, and a desk. The shell swaps layouts on width, so
  /// a sweep that only ever pumps one phone leaves the sidebar — a fixed-width
  /// rail full of text — untested at every size that matters.
  ///
  /// 320 points is an iPhone SE, and it is still a size people use. Nothing
  /// tested it until three separate overflows at large text turned up in one
  /// afternoon, every one of them on a screen this sweep already visits at
  /// 390 and passes.
  const Size phone = Size(390, 844);
  const Size smallPhone = Size(320, 568);
  const Size desktop = Size(900, 500);

  Future<void> open(
    WidgetTester tester, {
    required double scale,
    required Brightness brightness,
    Size size = phone,
    LaunchTarget? launchTarget,
    Map<DateTime, List<MealPlanEntry>> week =
        const <DateTime, List<MealPlanEntry>>{},
  }) => pumpHearthApp(
    tester,
    size: size,
    recipes: <Recipe>[chilli()],
    foods: <Food>[yoghurt()],
    entries: <MealPlanEntry>[tonight()],
    weekEntries: week,
    targets: const MacroTargets(
      kcal: 2200,
      proteinG: 170,
      carbG: 200,
      fatG: 70,
    ),
    textScale: scale,
    brightness: brightness,
    launchTarget: launchTarget,
  );

  for (final Brightness brightness in Brightness.values) {
    final String theme = brightness == Brightness.light ? 'light' : 'dark';

    for (final double scale in scales) {
      testWidgets('every tab survives ${scale}x text in $theme', (
        WidgetTester tester,
      ) async {
        await open(tester, scale: scale, brightness: brightness);
        await pumpFrames(tester);

        for (final AppDestination tab in foodDestinations) {
          final Finder target = tabAt(tab.path);
          expect(
            target,
            findsOneWidget,
            reason: '${tab.label} is not reachable at ${scale}x text in $theme',
          );
          await tester.tap(target);
          await pumpFrames(tester, frames: 10);
          expect(
            tester.takeException(),
            isNull,
            reason: '${tab.label} overflowed at ${scale}x text in $theme',
          );
        }
      });
    }
  }

  group('the rooms that are walkable but not furnished', () {
    // Fitness, Health and House have their tabs and nothing behind them
    // (spec §11). A screen whose whole content is two centred sentences is
    // exactly the shape that stops being centred at three times the text.
    //
    // Driven by the router rather than by tapping through the shell: at three
    // times the text the navigation bar has not built the labels a walk would
    // need, and this is a test about the screens, not about reaching them.
    for (final Size size in <Size>[phone, smallPhone]) {
      for (final double scale in scales) {
        testWidgets('survive ${scale}x text at ${size.width}', (
          WidgetTester tester,
        ) async {
          await open(
            tester,
            scale: scale,
            brightness: Brightness.light,
            size: size,
          );
          await pumpFrames(tester);

          final GoRouter router = GoRouter.of(
            tester.element(find.byType(Scaffold).first),
          );
          for (final BuiltSection section in builtSections) {
            if (section.id == 'nutrition') continue;
            for (final AppDestination tab in section.destinations) {
              router.go(tab.path);
              await pumpFrames(tester, frames: 10);
              expect(
                find.text(tab.label),
                findsWidgets,
                reason: '${tab.path} did not open ${tab.label}',
              );
              expect(
                tester.takeException(),
                isNull,
                reason:
                    '${section.label} / ${tab.label} overflowed at ${scale}x '
                    'on a ${size.width} phone',
              );
            }
          }
        });
      }
    }
  });

  group('the repair queue', () {
    // Three sections of rows, each carrying a recipe or food name, a reason
    // and a list of ingredient names — long strings in a narrow column, which
    // is the shape that breaks at large text (review N04).
    for (final Size size in <Size>[phone, smallPhone]) {
      for (final double scale in scales) {
        testWidgets('survives ${scale}x text at ${size.width}', (
          WidgetTester tester,
        ) async {
          await open(
            tester,
            scale: scale,
            brightness: Brightness.light,
            size: size,
          );
          await pumpFrames(tester);
          await tester.tap(tabAt('/recipes'));
          await pumpFrames(tester, frames: 10);
          await tester.tap(find.byIcon(Icons.more_vert));
          await pumpFrames(tester, frames: 10);
          await tester.tap(find.text('Nutrition repair'));
          await pumpFrames(tester, frames: 10);

          expect(
            tester.takeException(),
            isNull,
            reason: 'the repair queue overflowed at ${scale}x',
          );
        });
      }
    }
  });

  group('the week, and a day opened on it', () {
    // Seven rows of four figures each, which is the shape that breaks first
    // at large text — a fixed-width day column wrapped every row to three
    // lines before it was made a floor instead (review §7.2).
    for (final Size size in <Size>[phone, smallPhone]) {
      for (final double scale in scales) {
        testWidgets('survives ${scale}x text at ${size.width}', (
          WidgetTester tester,
        ) async {
          await open(
            tester,
            scale: scale,
            brightness: Brightness.light,
            size: size,
            launchTarget: LaunchTarget.today,
            // A week with something in it. An empty one draws a header and
            // seven rows of nothing, which is not the screen anybody has to
            // read at three times the text (§9.1 says the same about the
            // gallery: a picture of an empty state judges the wrong screen).
            week: <DateTime, List<MealPlanEntry>>{
              for (final DateTime day in weekOf(dayKey(DateTime.now())))
                day: <MealPlanEntry>[tonight()],
            },
          );
          await pumpFrames(tester);
          await SweepTools(tester).planView('Week');
          await SweepTools(tester).weekContent('Nutrition');
          await pumpFrames(tester, frames: 10);
          expect(
            tester.takeException(),
            isNull,
            reason: 'the week overflowed at ${scale}x on a ${size.width} phone',
          );

          // And with a row opened, which is where the rings and the three
          // minor-nutrient bars come back.
          //
          // Whichever row is in front of us, not today's. Today's is only
          // there when the real date lands where the fixture expects and the
          // row happens to be built at this text size — and this is a test
          // about a day laying out at three times the text, which any day
          // proves. It began failing when the date rolled over.
          // Whichever row is there, reached by dragging rather than by
          // `scrollUntilVisible`, which evaluates its target eagerly and so
          // throws before it can scroll anything into being.
          //
          // Two things were wrong with tapping the row labelled "today". It
          // assumed the real date lands where the fixture expects, so it
          // started failing when the date rolled over. And at three times the
          // text on a 320-point phone the header fills the viewport, so no
          // row is built until the list moves — which it happened to have
          // done on any day when today's row was far enough down to scroll
          // to. This is a test about a day laying out at large text, and any
          // day proves that.
          final Finder anyDay = find.bySemanticsLabel(RegExp(r'day \d+/\d+'));
          final Finder list = find.byType(Scrollable).last;
          for (int i = 0; i < 8 && anyDay.evaluate().isEmpty; i++) {
            await tester.drag(list, const Offset(0, -200));
            await pumpFrames(tester);
          }
          expect(
            anyDay,
            findsWidgets,
            reason:
                'the week showed no day at all at ${scale}x on '
                '${size.width} — there is nothing to open',
          );
          await tester.tap(anyDay.first);
          await pumpFrames(tester, frames: 10);
          expect(
            tester.takeException(),
            isNull,
            reason: 'an opened day overflowed at ${scale}x',
          );
        });
      }
    }
  });

  group('settings, and the six pages behind it', () {
    // Seven screens rather than one since the index landed (review §7.8), and
    // the rows are the shape that breaks first: a label and a value on one
    // line, which is exactly the arrangement that came out 504 points tall
    // before it was allowed to wrap.
    const List<String> pages = <String>[
      'Account',
      'Cook together',
      'Appearance',
      'Opens on',
      'Syncing',
      'Your data',
    ];

    for (final Size size in <Size>[phone, smallPhone]) {
      for (final double scale in scales) {
        testWidgets('every page survives ${scale}x text at ${size.width}', (
          WidgetTester tester,
        ) async {
          await open(
            tester,
            scale: scale,
            brightness: Brightness.light,
            size: size,
          );
          await pumpFrames(tester);
          await tester.tap(find.byTooltip('Settings').last);
          await pumpFrames(tester, frames: 10);
          expect(
            tester.takeException(),
            isNull,
            reason: 'the settings index overflowed at ${scale}x',
          );

          for (final String page in pages) {
            await tester.ensureVisible(find.text(page));
            await pumpFrames(tester);
            await tester.tap(find.text(page));
            await pumpFrames(tester, frames: 10);
            expect(
              tester.takeException(),
              isNull,
              reason: '$page overflowed at ${scale}x on a ${size.width} phone',
            );
            await tester.pageBack();
            await pumpFrames(tester, frames: 10);
          }
        });
      }
    }
  });

  group('the same four tabs on a small phone', () {
    // 320 points, which is an iPhone SE. Everything here is a screen the
    // sweep above already visits at 390 and passes — the width is the whole
    // difference.
    for (final double scale in scales) {
      testWidgets('every tab survives ${scale}x text', (
        WidgetTester tester,
      ) async {
        await open(
          tester,
          scale: scale,
          brightness: Brightness.light,
          size: smallPhone,
        );
        await pumpFrames(tester);
        expect(
          tester.takeException(),
          isNull,
          reason: 'the shell overflowed at ${scale}x text on a small phone',
        );

        for (final AppDestination tab in foodDestinations) {
          final Finder target = tabAt(tab.path);
          expect(
            target,
            findsOneWidget,
            reason:
                '${tab.label} is not reachable at ${scale}x text on a '
                'small phone',
          );
          await tester.tap(target);
          await pumpFrames(tester, frames: 10);
          expect(
            tester.takeException(),
            isNull,
            reason:
                '${tab.label} overflowed at ${scale}x text on a small phone',
          );
        }
      });
    }
  });

  group('the same four tabs on a desk, where the sidebar is', () {
    // The sidebar is a fixed 208pt rail with a way home, a section heading and
    // four labelled rows in it, and none of that was ever pumped at a size
    // larger than 1x. A short window is the honest case: half a laptop screen.
    for (final double scale in scales) {
      testWidgets('the sidebar survives ${scale}x text', (
        WidgetTester tester,
      ) async {
        await open(
          tester,
          scale: scale,
          brightness: Brightness.light,
          size: desktop,
        );
        await pumpFrames(tester);
        expect(
          tester.takeException(),
          isNull,
          reason: 'the sidebar overflowed at ${scale}x text',
        );

        for (final String tab in tabs) {
          await tester.tap(find.text(tab).last);
          await pumpFrames(tester, frames: 10);
          expect(
            tester.takeException(),
            isNull,
            reason: '$tab overflowed at ${scale}x text on a desktop window',
          );
        }
      });
    }

    testWidgets('and so does a window short enough to be a palette', (
      WidgetTester tester,
    ) async {
      // 400 tall at 3x is where the rail ran out of room by 106 points.
      await open(
        tester,
        scale: 3.0,
        brightness: Brightness.light,
        size: const Size(900, 400),
      );
      await pumpFrames(tester);

      expect(tester.takeException(), isNull);
    });
  });

  group('the home screen, which is above the shell (spec §6.2)', () {
    // Neither sweep passed a launch target, so both always started inside
    // Nutrition and the front door of the app was swept by nobody.
    for (final double scale in scales) {
      for (final Brightness brightness in Brightness.values) {
        final String theme = brightness == Brightness.light ? 'light' : 'dark';
        testWidgets('survives ${scale}x text in $theme', (
          WidgetTester tester,
        ) async {
          await open(
            tester,
            scale: scale,
            brightness: brightness,
            launchTarget: LaunchTarget.home,
          );
          await pumpFrames(tester);

          expect(find.text('Hearth'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('and survives it on a desk, where the column is centred', (
      WidgetTester tester,
    ) async {
      await open(
        tester,
        scale: 3.0,
        brightness: Brightness.light,
        size: desktop,
        launchTarget: LaunchTarget.home,
      );
      await pumpFrames(tester);

      expect(tester.takeException(), isNull);
    });
  });

  group('the screens behind the tabs', () {
    testWidgets('a recipe reads at 3x text', (WidgetTester tester) async {
      await open(tester, scale: 3.0, brightness: Brightness.light);
      await pumpFrames(tester);

      // Scrolled to first. At 3x the library's chrome — the search box and
      // four filter controls, each wrapped onto a line of its own — is taller
      // than the screen, so the first card is not built until the list is
      // dragged (review P6).
      await SweepTools(tester)
          .reach(find.textContaining('Slow-braised beef chilli'));

      expect(tester.takeException(), isNull);
    });

    testWidgets('and so does the week view', (WidgetTester tester) async {
      await open(tester, scale: 3.0, brightness: Brightness.light);
      await tester.tap(tabAt('/plan'));
      await pumpFrames(tester);

      await SweepTools(tester).planView('Week');
      await pumpFrames(tester, frames: 10);

      expect(tester.takeException(), isNull);
    });

    testWidgets('the settings screen too', (WidgetTester tester) async {
      await open(tester, scale: 3.0, brightness: Brightness.light);
      await pumpFrames(tester);

      // Settings is the shell's own button now, not a "Household" icon in
      // the recipe library's corner (review §6.2.6, N04's menu).
      await tester.tap(find.byTooltip('Settings').last);
      await pumpFrames(tester, frames: 10);

      expect(tester.takeException(), isNull);
    });
  });

  group('an empty app, which is what a first run looks like', () {
    for (final double scale in scales) {
      testWidgets('every empty state survives ${scale}x text', (
        WidgetTester tester,
      ) async {
        await pumpHearthApp(
          tester,
          textScale: scale,
          brightness: Brightness.light,
        );
        await pumpFrames(tester);

        for (final AppDestination tab in foodDestinations) {
          await tester.tap(tabAt(tab.path));
          await pumpFrames(tester, frames: 10);
          expect(
            tester.takeException(),
            isNull,
            reason: 'the empty ${tab.label} state overflowed at ${scale}x text',
          );
        }
      });
    }
  });

  group('the sheets, where a fixed height is easiest to write', () {
    // Bottom sheets are the likeliest place to clip: they are sized to their
    // content, often with a max-height fraction, and the content is text.
    Future<void> at3x(WidgetTester tester) async {
      await open(tester, scale: 3.0, brightness: Brightness.light);
      await pumpFrames(tester);
    }

    testWidgets('the log sheet', (WidgetTester tester) async {
      await at3x(tester);
      await tester.tap(tabAt('/plan'));
      await pumpFrames(tester);

      // At 3x the slot sections are below the fold, and a ListView does not
      // build what it is not showing — so the button has to be scrolled to
      // before it can be tapped.
      await tester.scrollUntilVisible(
        find.byTooltip('Add to dinner'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byTooltip('Add to dinner'));
      await pumpFrames(tester, frames: 15);

      expect(tester.takeException(), isNull);
    });

    testWidgets('the macro targets sheet', (WidgetTester tester) async {
      await at3x(tester);
      await tester.tap(tabAt('/plan'));
      await pumpFrames(tester);
      await SweepTools(tester).planView('Week');
      await pumpFrames(tester, frames: 10);

      expect(tester.takeException(), isNull);
    });

    testWidgets('the shopping export sheet', (WidgetTester tester) async {
      await at3x(tester);
      await tester.tap(tabAt('/shopping'));
      await pumpFrames(tester);
      // Two taps since §5.7 was amended: the empty card opens the sheet that
      // carries the days the build covers, and the sheet commits it.
      await tester.tap(find.text('Build from the plan'));
      await pumpFrames(tester, frames: 12);
      await tester.tap(find.text('Build from the plan').last);
      await pumpFrames(tester, frames: 24);

      await tester.scrollUntilVisible(
        find.text('More'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('More'));
      await pumpFrames(tester, frames: 12);
      await tester.ensureVisible(find.text('Share or export'));
      await tester.tap(find.text('Share or export'));
      await pumpFrames(tester, frames: 10);

      expect(tester.takeException(), isNull);
    });

    testWidgets('the recipe editor', (WidgetTester tester) async {
      await at3x(tester);
      await pumpFrames(tester);

      await addRecipeVia(tester, 'Write or paste a recipe');
      await pumpFrames(tester, frames: 15);

      expect(tester.takeException(), isNull);
    });

    testWidgets('cook-along, which is read at arm\'s length', (
      WidgetTester tester,
    ) async {
      // The one screen where big text is the point, not an edge case.
      await at3x(tester);
      // Tapped near its top-left, not its centre. At 3x this title is 648px
      // tall on an 844px screen, so its centre sits under the navigation bar —
      // tester.tap ignores occlusion and would hit the bar instead. A person
      // taps a part of the title they can see.
      // Brought on screen first: at 3x the library's chrome — the search box
      // and four filter controls, each wrapped onto a line of its own — is
      // taller than the screen, so the first card is not built until the list
      // is dragged (review P6).
      final Finder title = await SweepTools(tester)
          .bring(find.textContaining('Slow-braised beef chilli'));
      await tester.tapAt(tester.getTopLeft(title) + const Offset(20, 20));
      await pumpFrames(tester, frames: 10);

      // At large text, the recipe actions scroll below its title.
      await SweepTools(tester)
          .reach(find.widgetWithText(FilledButton, 'Start cooking'));
      await pumpFrames(tester, frames: 15);

      expect(tester.takeException(), isNull);
    });
  });
}
