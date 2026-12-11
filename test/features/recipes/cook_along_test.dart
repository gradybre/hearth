import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/providers.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/data/local/cook_session_store.dart';
import 'package:hearth/domain/cooking/cook_session.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:hearth/features/recipes/cook_along_screen.dart';

import '../../support/app_harness.dart';
import '../../support/fake_kitchen.dart';
import '../../support/fixtures.dart';

/// Two steps that each carry a timer, for the cases about several at once.
Recipe twoTimerRecipe() => aRecipe(
  steps: <RecipeStep>[
    aStep('Boil the rice', stepNumber: 1, timerSeconds: 120),
    aStep('Braise the beef', stepNumber: 2, timerSeconds: 600),
  ],
);

Recipe aCookableRecipe() => aRecipe(
  title: 'Braised short ribs',
  ingredients: <RecipeIngredient>[
    anIngredient('olive oil', amount: 2, unit: Units.tbsp),
  ],
  steps: <RecipeStep>[
    aStep('Season the ribs generously', stepNumber: 1),
    aStep('Sear until browned', stepNumber: 2, timerSeconds: 600),
    aStep('Serve over polenta', stepNumber: 3),
  ],
);

late FakeCookSessionStore sessions;

Future<(FakeScreenKeeper, FakeTimerAlerts)> pumpCookAlong(
  WidgetTester tester, {
  Recipe? recipe,
  List<CookTimer> timers = const <CookTimer>[],
  bool showAllSteps = false,
  StoredCookProgress? saved,
  Size? size,
  double textScale = 1,
}) async {
  if (size != null) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }
  final FakeScreenKeeper keeper = FakeScreenKeeper();
  final FakeTimerAlerts alerts = FakeTimerAlerts();
  sessions = FakeCookSessionStore(saved);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        screenKeeperProvider.overrideWithValue(keeper),
        timerAlertsProvider.overrideWithValue(alerts),
        cookTimersProvider.overrideWith(() => FakeCookTimers(timers)),
        cookSessionStoreProvider.overrideWithValue(sessions),
        cookShowAllStepsProvider.overrideWith(
          () => FakeCookStepView(showAllSteps),
        ),
      ],
      // **Above MaterialApp**, not around `home`. A modal sheet is a route,
      // built from the Navigator's context, so a MediaQuery inside `home`
      // never reaches it: the first version of this scaled the screen and
      // left every sheet at 1x, and the test that wanted a sheet overflow
      // passed without ever seeing one. `fromView` keeps the size
      // `tester.view` was just given.
      child: MediaQuery(
        data: MediaQueryData.fromView(tester.view)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: MaterialApp(
          theme: HearthTheme.light(),
          home: CookAlongScreen(recipe: recipe ?? aCookableRecipe()),
        ),
      ),
    ),
  );
  await tester.pump();
  return (keeper, alerts);
}

/// Opens the cooking actions menu (review N18).
///
/// Start over, the view toggle and — on a narrow bar — Ingredients moved
/// out of the icon row and into a menu whose entries carry their words.
Future<void> openCookMenu(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey<String>('cook-more')));
  await pumpFrames(tester, frames: 12);
}

/// Opens the ingredient checklist the way the width in play offers it.
///
/// A wide bar has Ingredients as a labelled button; a narrow one has it in
/// the menu. Never both at once — and never via the menu when the button is
/// there, because an open menu's barrier covers the bar and would swallow
/// the tap.
Future<void> openCookIngredients(WidgetTester tester) async {
  final Finder button = find.byKey(const ValueKey<String>('cook-ingredients'));
  if (button.evaluate().isNotEmpty) {
    await tester.tap(button);
  } else {
    await openCookMenu(tester);
    await tester.tap(find.text('Ingredients'));
  }
  await pumpFrames(tester, frames: 12);
}

void main() {
  group('the screen stays awake (spec §5.2)', () {
    testWidgets('cook mode asks for it on the way in', (
      WidgetTester tester,
    ) async {
      final (FakeScreenKeeper keeper, _) = await pumpCookAlong(tester);
      expect(keeper.awake, 1);
      expect(keeper.released, 0);
    });

    testWidgets('and hands it back however the screen closes', (
      WidgetTester tester,
    ) async {
      // Including a back gesture: a phone left awake in a pocket is a flat
      // battery by evening.
      final (FakeScreenKeeper keeper, _) = await pumpCookAlong(tester);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(keeper.released, 1);
    });

    testWidgets('but leaving cook mode does not cancel the timers', (
      WidgetTester tester,
    ) async {
      // The braise keeps cooking whether or not you are looking at the recipe.
      // Cancelling on the way out was the bug: back out to check the planner
      // and an hour of cooking silently stopped being tracked.
      final (_, FakeTimerAlerts alerts) = await pumpCookAlong(tester);
      await tester.tap(find.text('Season the ribs generously'));
      await tester.pump();
      await tester.tap(find.text('Start 10 min timer'));
      await tester.pump();

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(alerts.cancelAlls, 0);
      expect(alerts.cancelled, isEmpty);
      expect(
        alerts.scheduled,
        hasLength(1),
        reason: 'the scheduled alert must still be standing',
      );
    });
  });

  group('steps', () {
    testWidgets('opens on the first step, one in focus', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);

      expect(find.text('Step 1 of 3'), findsOneWidget);
      expect(find.text('Season the ribs generously'), findsOneWidget);
      expect(find.text('Sear until browned'), findsNothing);
    });

    testWidgets('tapping the card anywhere advances', (
      WidgetTester tester,
    ) async {
      // Messy hands should not have to aim at a button.
      await pumpCookAlong(tester);

      await tester.tap(find.text('Season the ribs generously'));
      await tester.pump();

      expect(find.text('Step 2 of 3'), findsOneWidget);
    });

    testWidgets('marking done ticks the step and moves on', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);

      await tester.tap(find.text('Mark done'));
      await tester.pump();

      expect(find.text('Step 2 of 3'), findsOneWidget);
      expect(find.text('1 done'), findsOneWidget);
    });

    testWidgets('Back is unavailable on the first step', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);

      final Finder back = find.widgetWithText(OutlinedButton, 'Back');
      expect(tester.widget<OutlinedButton>(back).onPressed, isNull);
    });
  });

  group('timers', () {
    testWidgets('a step with a timer offers to start it', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);
      expect(find.textContaining('Start'), findsNothing);

      await tester.tap(find.text('Season the ribs generously'));
      await tester.pump();

      expect(find.text('Start 10 min timer'), findsOneWidget);
    });

    testWidgets('starting one schedules an alert that outlives the app', (
      WidgetTester tester,
    ) async {
      // The phone goes face down on the counter and the cook walks away — an
      // in-app countdown cannot reach them there.
      final (_, FakeTimerAlerts alerts) = await pumpCookAlong(tester);
      await tester.tap(find.text('Season the ribs generously'));
      await tester.pump();

      await tester.tap(find.text('Start 10 min timer'));
      await tester.pump();

      expect(alerts.scheduled, hasLength(1));
      expect(alerts.permissionRequests, 1);
      expect(
        alerts.firesAt.single.difference(DateTime.now()).inMinutes,
        closeTo(10, 1),
      );
    });

    testWidgets('permission is asked once, at the stove', (
      WidgetTester tester,
    ) async {
      final (_, FakeTimerAlerts alerts) = await pumpCookAlong(
        tester,
        recipe: twoTimerRecipe(),
      );

      await tester.tap(find.text('Start 2 min timer'));
      await tester.pump();
      await tester.tap(find.text('Boil the rice').first);
      await tester.pump();
      await tester.tap(find.text('Start 10 min timer'));
      await tester.pump();

      expect(alerts.scheduled, hasLength(2));
      expect(
        alerts.permissionRequests,
        1,
        reason: 'asked at the first timer, not at every one',
      );
    });

    testWidgets('several run side by side', (WidgetTester tester) async {
      // Sauce and pasta at once — the case the spec calls out by name.
      await pumpCookAlong(tester, recipe: twoTimerRecipe());

      await tester.tap(find.text('Start 2 min timer'));
      await tester.pump();
      await tester.tap(find.text('Boil the rice').first);
      await tester.pump();
      await tester.tap(find.text('Start 10 min timer'));
      await tester.pump();

      expect(find.byTooltip('Pause timer'), findsNWidgets(2));
    });

    testWidgets('pausing rewrites the scheduled alert rather than leaving it', (
      WidgetTester tester,
    ) async {
      // A paused timer that still goes off is worse than no timer at all.
      final (_, FakeTimerAlerts alerts) = await pumpCookAlong(tester);
      await tester.tap(find.text('Season the ribs generously'));
      await tester.pump();
      await tester.tap(find.text('Start 10 min timer'));
      await tester.pump();

      await tester.tap(find.byTooltip('Pause timer'));
      await tester.pump();

      expect(alerts.cancelled, hasLength(1));
      expect(
        alerts.scheduled,
        hasLength(1),
        reason: 'a paused timer has nothing to schedule',
      );
      expect(find.byTooltip('Resume timer'), findsOneWidget);
    });

    testWidgets('stopping one cancels its alert and leaves the rest', (
      WidgetTester tester,
    ) async {
      final (_, FakeTimerAlerts alerts) = await pumpCookAlong(
        tester,
        recipe: twoTimerRecipe(),
      );
      await tester.tap(find.text('Start 2 min timer'));
      await tester.pump();
      await tester.tap(find.text('Boil the rice').first);
      await tester.pump();
      await tester.tap(find.text('Start 10 min timer'));
      await tester.pump();

      await tester.tap(find.byTooltip('Stop timer').first);
      await tester.pump();

      expect(alerts.cancelled, hasLength(1));
      expect(find.byTooltip('Pause timer'), findsOneWidget);
    });
  });

  group('ingredients stay reachable', () {
    testWidgets('without leaving the step you are on', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);

      await openCookIngredients(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('olive oil'), findsOneWidget);

      await tester.tap(find.text('Back to cooking'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Step 1 of 3'), findsOneWidget);
    });
  });

  group('a recipe with no steps', () {
    testWidgets('says so rather than showing an empty card', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester, recipe: aRecipe(title: 'Just a note'));
      expect(
        find.text('This recipe has no steps to cook along with.'),
        findsOneWidget,
      );
    });
  });

  group('a kitchen reads hours as hours', () {
    testWidgets('a three-hour braise is not offered as "180 min"', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(
        tester,
        recipe: aRecipe(
          steps: <RecipeStep>[
            aStep('Cover and cook', stepNumber: 1, timerSeconds: 10800),
          ],
        ),
      );

      expect(find.text('Start 3 hr timer'), findsOneWidget);
    });

    testWidgets('and its countdown breaks the hours out', (
      WidgetTester tester,
    ) async {
      // "179:57" is not a number anyone reads as most of three hours.
      await pumpCookAlong(
        tester,
        recipe: aRecipe(
          steps: <RecipeStep>[
            aStep('Cover and cook', stepNumber: 1, timerSeconds: 10800),
          ],
        ),
      );

      await tester.tap(find.text('Start 3 hr timer'));
      await tester.pump();

      expect(find.textContaining(RegExp(r'^2:59:\d\d$')), findsOneWidget);
    });

    testWidgets('the timer label keeps the part that matters', (
      WidgetTester tester,
    ) async {
      // Splitting on punctuation turned "Cover and cook for approx. 3 hr."
      // into "Cover and cook for approx".
      await pumpCookAlong(
        tester,
        recipe: aRecipe(
          steps: <RecipeStep>[
            aStep(
              'Cover and cook for approx. 3 hr.',
              stepNumber: 1,
              timerSeconds: 10800,
            ),
          ],
        ),
      );

      await tester.tap(find.text('Start 3 hr timer'));
      await tester.pump();

      // Twice: once on the step card, once on the timer in the tray. The
      // point is that neither reads "Cover and cook for approx".
      expect(find.text('Cover and cook for approx. 3 hr.'), findsNWidgets(2));
      expect(find.text('Cover and cook for approx'), findsNothing);
    });
  });

  group('a finished timer', () {
    testWidgets('cannot be paused — only stopped', (WidgetTester tester) async {
      // Seeded already overdue rather than pumped forward: the screen reads
      // the real wall clock, which a widget test cannot move.
      await pumpCookAlong(
        tester,
        timers: <CookTimer>[
          CookTimer(
            id: 'blanch',
            label: 'Blanch',
            duration: const Duration(seconds: 10),
            startedAt: DateTime.now().subtract(const Duration(minutes: 1)),
          ),
        ],
      );
      await tester.pump();

      final IconButton pause = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.pause),
          matching: find.byType(IconButton),
        ),
      );
      expect(pause.onPressed, isNull);
      expect(find.byTooltip('Stop timer'), findsOneWidget);
    });
  });

  group('the step in focus', () {
    testWidgets('starts beneath the progress label for predictable reading', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);
      final Rect progress = tester.getRect(find.text('Step 1 of 3'));
      final Rect instruction = tester.getRect(
        find.text('Season the ribs generously'),
      );
      expect(instruction.left, closeTo(progress.left, 1));
      expect(instruction.top - progress.bottom, inInclusiveRange(12, 24));
    });

    testWidgets('a long step scrolls rather than overflowing', (
      WidgetTester tester,
    ) async {
      // Centring is exactly where this breaks: a centred child that cannot
      // shrink overflows at both ends instead of scrolling.
      await pumpCookAlong(
        tester,
        recipe: aRecipe(
          steps: <RecipeStep>[
            aStep(
              'Season the ribs generously on every side, then leave them '
              'uncovered in the fridge for at least an hour so the surface '
              'dries out, which is what lets them take on a proper crust '
              'when they hit the pan rather than steaming in their own '
              'moisture and going grey.',
              stepNumber: 1,
            ),
          ],
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(SingleChildScrollView), findsWidgets);
    });
  });

  group('all-steps view', () {
    Future<void> showList(WidgetTester tester) async {
      await openCookMenu(tester);
      await tester.tap(find.text('All steps'));
      // A popup menu dismisses over several frames; one pump leaves it on
      // screen and over whatever the test looks for next.
      await pumpFrames(tester, frames: 12);
    }

    testWidgets('shows every step at once, not just the one in focus', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);
      expect(find.textContaining('Sear until browned'), findsNothing);

      await showList(tester);

      expect(find.textContaining('Season the ribs generously'), findsOneWidget);
      expect(find.textContaining('Sear until browned'), findsOneWidget);
      expect(find.textContaining('Serve over polenta'), findsOneWidget);
    });

    testWidgets('drops Back and Next, which mean nothing here', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);
      expect(find.widgetWithText(OutlinedButton, 'Next'), findsOneWidget);

      await showList(tester);

      expect(find.widgetWithText(OutlinedButton, 'Next'), findsNothing);
      expect(find.widgetWithText(OutlinedButton, 'Back'), findsNothing);
    });

    testWidgets('tapping anywhere on a row ticks that step off', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);
      await showList(tester);

      await tester.tap(find.textContaining('Serve over polenta'));
      await tester.pump();

      expect(find.text('Step 1 of 3'), findsOneWidget);
      expect(find.text('1 done'), findsOneWidget);
    });

    testWidgets('and tapping it again un-ticks it', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);
      await showList(tester);

      await tester.tap(find.textContaining('Serve over polenta'));
      await tester.pump();
      await tester.tap(find.textContaining('Serve over polenta'));
      await tester.pump();

      expect(find.text('Step 1 of 3'), findsOneWidget);
    });

    testWidgets('a row never navigates — the toggle is the only way across', (
      WidgetTester tester,
    ) async {
      // A tap used to mean "check" on the circle and "go there" on the rest of
      // the row, so what it did depended on where it landed.
      await pumpCookAlong(tester);
      await showList(tester);

      await tester.tap(find.textContaining('Serve over polenta'));
      await tester.pump();

      expect(
        find.textContaining('Sear until browned'),
        findsOneWidget,
        reason:
            'still in the list — every step is showing. The view toggle '
            'now lives in a labelled menu (review N18), so its label is '
            'not on screen to assert against.',
      );
      expect(
        find.text('Step 1 of 3'), // and '1 done' beside it
        findsOneWidget,
        reason: 'and still on the step it was on',
      );
    });

    testWidgets('a timer can be started without leaving the list', (
      WidgetTester tester,
    ) async {
      final (_, FakeTimerAlerts alerts) = await pumpCookAlong(tester);
      await showList(tester);

      await tester.tap(find.text('Start 10 min timer'));
      await tester.pump();

      expect(alerts.scheduled, hasLength(1));
    });

    testWidgets('the step you are on is marked, and not by colour alone', (
      WidgetTester tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await pumpCookAlong(tester);
      await showList(tester);

      expect(
        tester.getSemantics(
          find.bySemanticsLabel(RegExp('Step 1. Season the ribs')),
        ),
        matchesSemantics(
          isSelected: true,
          hasSelectedState: true,
          hasCheckedState: true,
          isChecked: false,
          hasTapAction: true,
          label: 'Step 1. Season the ribs generously. Current step.',
        ),
      );
      handle.dispose();
    });
  });

  group('the progress header', () {
    testWidgets('is centred over the all-steps list', (
      WidgetTester tester,
    ) async {
      // The all-steps header, which `_Progress` documents as the centred
      // one. This test used to pump the focused view and pass because a
      // full-width `Text` with `TextAlign.left` reports its *box* centre as
      // the screen centre whatever the glyphs do — so it was measuring the
      // layout rather than the look. The header is a `Wrap` now (review
      // N18 took the centred dot out of it), which shrink-wraps, and the
      // artefact went with it.
      await pumpCookAlong(tester, showAllSteps: true);

      final double headerCentre = tester.getCenter(find.text('Step 1 of 3')).dx;
      final double screenCentre =
          tester.getSize(find.byType(Scaffold)).width / 2;

      expect((headerCentre - screenCentre).abs(), lessThan(2));
    });

    testWidgets('and left-aligned on the step card, where the step is', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);

      final double headerCentre = tester.getCenter(find.text('Step 1 of 3')).dx;
      final double screenCentre =
          tester.getSize(find.byType(Scaffold)).width / 2;

      expect(
        headerCentre,
        lessThan(screenCentre),
        reason: '`_Progress` documents the focused variant as left-aligned.',
      );
    });

    testWidgets('carries the done count on the same line', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);
      expect(find.text('Step 1 of 3'), findsOneWidget);

      await tester.tap(find.text('Mark done'));
      await tester.pump();

      expect(find.text('Step 2 of 3'), findsOneWidget);
      expect(find.text('1 done'), findsOneWidget);
    });
  });

  group('the view choice is remembered', () {
    testWidgets('cook-along opens in whichever view was last used', (
      WidgetTester tester,
    ) async {
      // A cook who wants the whole list should not have to say so every time
      // they open a recipe.
      await pumpCookAlong(tester, showAllSteps: true);

      expect(find.textContaining('Sear until browned'), findsOneWidget);
      await openCookMenu(tester);
      expect(
        find.text('One step at a time'),
        findsOneWidget,
        reason: 'the way back to one step, spelled out (review N18)',
      );
    });
  });

  group('a cook keeps its place', () {
    testWidgets('reopens on the step it was left on, still ticked', (
      WidgetTester tester,
    ) async {
      // The ticked list records what has already happened at the stove. It
      // cannot be reconstructed, so losing it to a back gesture means guessing
      // at what you had already done.
      final Recipe recipe = aCookableRecipe();
      await pumpCookAlong(
        tester,
        recipe: recipe,
        saved: StoredCookProgress(
          currentStep: 1,
          checkedStepIds: <String>{recipe.allSteps.first.id},
        ),
      );
      await pumpFrames(tester);

      expect(find.text('Step 2 of 3'), findsOneWidget);
      expect(find.text('1 done'), findsOneWidget);
    });

    testWidgets('ticking a step writes it through at once', (
      WidgetTester tester,
    ) async {
      // The moment worth saving is the one just before the phone is put down.
      await pumpCookAlong(tester);
      expect(sessions.saves, 0);

      await tester.tap(find.text('Mark done'));
      await tester.pump();

      expect(sessions.saves, greaterThan(0));
    });

    testWidgets('a tick for a step that no longer exists is dropped', (
      WidgetTester tester,
    ) async {
      // The recipe may have been edited since. A tick with no step to belong
      // to would count towards "done" invisibly.
      await pumpCookAlong(
        tester,
        saved: const StoredCookProgress(
          currentStep: 0,
          checkedStepIds: <String>{'a-step-that-was-deleted'},
        ),
      );
      await pumpFrames(tester);

      expect(find.text('Step 1 of 3'), findsOneWidget);
    });

    testWidgets('a step index past the end of an edited recipe is clamped', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(
        tester,
        saved: const StoredCookProgress(
          currentStep: 99,
          checkedStepIds: <String>{},
        ),
      );
      await pumpFrames(tester);

      expect(find.text('Step 3 of 3'), findsOneWidget);
    });
  });

  group('starting over', () {
    testWidgets('is offered only once there is something to undo', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);

      // A labelled menu entry now (review N18), so its enabled state is
      // read off the entry rather than off an icon button.
      Future<bool> startOverEnabled() async {
        await openCookMenu(tester);
        // By predicate, not by type: the entry's value is a private enum,
        // so `byType` cannot name `PopupMenuItem<_CookAction>`.
        final PopupMenuItem<Object?> item =
            tester
                    .widgetList<Widget>(
                      find.byWidgetPredicate((Widget w) {
                        final Widget? child = w is PopupMenuItem<Object?>
                            ? w.child
                            : null;
                        return child is Text && child.data == 'Start over';
                      }),
                    )
                    .first
                as PopupMenuItem<Object?>;
        final bool enabled = item.enabled;
        // Escape rather than a tap in the corner: a tap outside a popup
        // menu lands on whatever is under it.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pumpFrames(tester, frames: 12);
        return enabled;
      }

      expect(await startOverEnabled(), isFalse);

      await tester.tap(find.text('Mark done'));
      await tester.pump();

      expect(await startOverEnabled(), isTrue);
    });

    testWidgets('asks first, because it stops running timers', (
      WidgetTester tester,
    ) async {
      final (_, FakeTimerAlerts alerts) = await pumpCookAlong(tester);
      await tester.tap(find.text('Mark done'));
      await tester.pump();

      await openCookMenu(tester);
      await tester.tap(find.text('Start over'));
      await pumpFrames(tester, frames: 10);
      expect(find.text('Start this recipe over?'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await pumpFrames(tester, frames: 10);

      expect(find.text('Step 2 of 3'), findsOneWidget);
      expect(find.text('1 done'), findsOneWidget);
      expect(alerts.cancelAlls, 0);
    });

    testWidgets('clears the ticks, the place, and every timer', (
      WidgetTester tester,
    ) async {
      final (_, FakeTimerAlerts alerts) = await pumpCookAlong(tester);
      await tester.tap(find.text('Season the ribs generously'));
      await tester.pump();
      await tester.tap(find.text('Start 10 min timer'));
      await tester.pump();
      await tester.tap(find.text('Mark done'));
      await tester.pump();

      await openCookMenu(tester);
      await tester.tap(find.text('Start over'));
      await pumpFrames(tester, frames: 10);
      // The confirmation's own "Start over", not the menu entry.
      await tester.tap(find.text('Start over').last);
      await pumpFrames(tester, frames: 10);

      expect(find.text('Step 1 of 3'), findsOneWidget);
      expect(alerts.cancelAlls, 1);
      expect(
        sessions.clears,
        1,
        reason: 'the saved place has to go too, or it comes back on reopen',
      );
    });
  });

  group('one timer per step', () {
    testWidgets('tapping start twice does not stack two timers', (
      WidgetTester tester,
    ) async {
      // Three identical timers going off a second apart is noise, and
      // dismissing two of them mid-cook is exactly the fiddling this screen
      // exists to avoid.
      final (_, FakeTimerAlerts alerts) = await pumpCookAlong(tester);
      await tester.tap(find.text('Season the ribs generously'));
      await tester.pump();

      await tester.tap(find.text('Start 10 min timer'));
      await tester.pump();

      expect(alerts.scheduled, hasLength(1));
      expect(
        find.text('Start 10 min timer'),
        findsNothing,
        reason: 'the control that would start a second one should be gone',
      );
    });

    testWidgets('the running countdown replaces the start control', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);
      await tester.tap(find.text('Season the ribs generously'));
      await tester.pump();
      await tester.tap(find.text('Start 10 min timer'));
      await tester.pump();

      expect(find.textContaining('left'), findsWidgets);
    });

    testWidgets('a different step still gets its own timer', (
      WidgetTester tester,
    ) async {
      // Two minutes for the rice and ten for the braise must both be
      // possible; only a second timer on the *same* pot is refused.
      final (_, FakeTimerAlerts alerts) = await pumpCookAlong(
        tester,
        recipe: aRecipe(
          steps: <RecipeStep>[
            aStep('Boil the rice', stepNumber: 1, timerSeconds: 120),
            aStep('Braise the beef', stepNumber: 2, timerSeconds: 600),
          ],
        ),
      );

      await tester.tap(find.text('Start 2 min timer'));
      await tester.pump();
      // `.first` is the step card; the timer tray now shows the same text as
      // its label.
      await tester.tap(find.text('Boil the rice').first);
      await tester.pump();
      await tester.tap(find.text('Start 10 min timer'));
      await tester.pump();

      expect(alerts.scheduled, hasLength(2));
    });

    testWidgets('the list view stops offering a step its second timer', (
      WidgetTester tester,
    ) async {
      final (_, FakeTimerAlerts alerts) = await pumpCookAlong(
        tester,
        showAllSteps: true,
      );

      await tester.tap(find.text('Start 10 min timer'));
      await tester.pump();

      expect(alerts.scheduled, hasLength(1));
      expect(find.text('Start 10 min timer'), findsNothing);
      expect(find.text('Timer running'), findsOneWidget);
    });
  });
  group('review N18 — the controls say what they are', () {
    testWidgets('Finish and Ingredients carry their words', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);

      // A tooltip is not a label: it wants a hover nobody does in a
      // kitchen, or a long press on the control you were trying not to
      // press.
      expect(find.text('Finish'), findsOneWidget);
      expect(find.text('Ingredients'), findsOneWidget);
    });

    testWidgets('and the rest are spelled out in the menu', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);
      await openCookMenu(tester);

      expect(find.text('All steps'), findsOneWidget);
      expect(find.text('Start over'), findsOneWidget);
    });

    testWidgets('a narrow bar keeps only Finish and folds the rest in', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester, size: const Size(320, 568));

      expect(find.text('Finish'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('cook-ingredients')),
        findsNothing,
        reason: 'A clipped action is worse than one spelled out in a menu.',
      );
      await openCookMenu(tester);
      expect(find.text('Ingredients'), findsOneWidget);
    });

    testWidgets('the batch yield is said on the way in', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);

      // A cook-along cooks the whole batch, and the yield is the number
      // every later decision divides by.
      expect(find.text('Makes 4 servings'), findsOneWidget);
    });

    testWidgets('finishing offers a portion rather than assuming one', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);
      await tester.tap(find.text('Finish'));
      await pumpFrames(tester, frames: 16);

      expect(find.text('Finished cooking'), findsOneWidget);
      expect(
        find.textContaining('Nothing has been logged'),
        findsOneWidget,
        reason: 'N18: never mark a planned personal portion eaten.',
      );
      expect(
        find.byKey(const ValueKey<String>('cook-log-not-now')),
        findsOneWidget,
      );
    });

    testWidgets('and declining writes nothing and leaves', (
      WidgetTester tester,
    ) async {
      await pumpCookAlong(tester);
      await tester.tap(find.text('Finish'));
      await pumpFrames(tester, frames: 16);
      await tester.tap(find.byKey(const ValueKey<String>('cook-log-not-now')));
      await pumpFrames(tester, frames: 20);

      expect(find.text('Finished cooking'), findsNothing);
      expect(find.text('Finish'), findsNothing, reason: 'the screen is gone');
    });

    testWidgets('and the offer fits a small phone at 3× text', (
      WidgetTester tester,
    ) async {
      // My own sheet overflowed by 446 pixels here, which put "Not now"
      // off the bottom: a sheet offering a choice has to show both halves
      // of it, and a fixed Column cannot promise that at any text size.
      await pumpCookAlong(tester, size: const Size(320, 568), textScale: 3);
      await tester.tap(find.text('Finish'));
      await pumpFrames(tester, frames: 14);

      expect(tester.takeException(), isNull);
      final Finder notNow = find.byKey(
        const ValueKey<String>('cook-log-not-now'),
      );
      await tester.ensureVisible(notNow);
      await pumpFrames(tester);
      expect(notNow.hitTestable(), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('cook-log-portion')).hitTestable(),
        findsOneWidget,
      );
    });
  });
}
