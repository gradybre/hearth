import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/providers.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/app/widgets/ink_card.dart';
import 'package:hearth/data/local/food_store.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/planning/day_progress.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/planning/nutrient_coverage.dart';
import 'package:hearth/domain/planning/week.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:hearth/features/plan/day_screen.dart';

import '../../support/app_harness.dart' show pumpFrames;
import '../../support/fixtures.dart';

/// The day's calorie bar must survive logging a meal (spec §5.6).
///
/// Reported from daily use: the brown card reads "1,600 kcal left" with its
/// bar, you add a food, and it drops to a bare "400 kcal" with no bar — which
/// is the layout the card draws when it has **no targets at all**, because
/// `MacroProgress.hasTarget` is false. The figure the screen exists for stops
/// answering the question the screen is opened with.
///
/// Why this harness and not the app one: every other test that touches
/// targets overrides `targetResolutionProvider`, `targetChangesProvider` and
/// `planChangesProvider` away, so the resolution on screen is a fixture and
/// nothing has ever watched a real one survive a write. Here the store, the
/// repository, the resolution and the **live** target-change subscription are
/// all the shipped ones; only the plan-change stream is stubbed, because the
/// log path invalidates the day's entries explicitly anyway and a second live
/// sqlite subscription under fake async is a teardown hang, not a test.
const MacroTargets _targets = MacroTargets(
  kcal: 2000,
  proteinG: 150,
  carbG: 200,
  fatG: 70,
);

const Macros _oats = Macros(kcal: 400, proteinG: 20);

Finder _inCard(Finder finder) =>
    find.descendant(of: find.byType(InkCard), matching: finder);

Finder get _bar => _inCard(find.byType(LinearProgressIndicator));

class _FixedDate extends SelectedDate {
  _FixedDate(this._date);
  final DateTime _date;
  @override
  DateTime build() => _date;
}

typedef _Session = ({HearthDatabase db, ProviderContainer container});

Future<_Session> _openDay(
  WidgetTester tester, {
  required DateTime on,
  MacroTargets? targets = _targets,
}) async {
  tester.view.physicalSize = const Size(430, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final HearthDatabase db = HearthDatabase.forTesting(NativeDatabase.memory());
  final Food oats = aFood(
    'Oats',
    id: 'oats',
    servingOptions: <ServingOption>[
      aServing(amount: 100, unit: Units.gram, macros: _oats),
    ],
  );
  await FoodStore(db).upsert(oats, updatedAt: DateTime(2026));

  final ProviderContainer container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      selectedDateProvider.overrideWith(() => _FixedDate(on)),
      recipeLibraryProvider.overrideWith(
        (Ref ref) => Stream<List<Recipe>>.value(const <Recipe>[]),
      ),
      foodLibraryProvider.overrideWith(
        (Ref ref) => Stream<List<Food>>.value(<Food>[oats]),
      ),
      // The one stub. See the note above.
      planChangesProvider.overrideWith((Ref ref) => const Stream<void>.empty()),
      bootDaySummaryExpandedProvider.overrideWithValue(false),
    ],
  );
  // Disposed before the database, so the live target subscription is
  // cancelled rather than left open over a closed connection.
  addTearDown(() async {
    container.dispose();
    await db.close();
  });

  if (targets != null) {
    await container.read(planRepositoryProvider).setTargets(on, targets);
  }

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: HearthTheme.light(),
        home: const Scaffold(body: DayScreen()),
      ),
    ),
  );
  await pumpFrames(tester, frames: 20);
  return (db: db, container: container);
}

/// What the log sheet does on save: write the entry, then refresh the day.
Future<void> _log(
  WidgetTester tester,
  _Session session, {
  required DateTime on,
}) async {
  await session.container
      .read(planRepositoryProvider)
      .add(
        date: on,
        slot: MealSlot.breakfast,
        refType: PlanRefType.food,
        refId: 'oats',
        servings: 1,
        loggedMacros: _oats,
        loggedCoverage: NutrientCoverage.ofOne(_oats),
        label: 'Oats',
      );
  session.container.invalidate(dayEntriesProvider);
  await pumpFrames(tester, frames: 20);
}

void main() {
  testWidgets('the calorie bar and the remaining figure survive a log', (
    WidgetTester tester,
  ) async {
    final DateTime today = dayKey(DateTime(2026, 12, 2));
    final _Session session = await _openDay(tester, on: today);

    // Before: the card leads with what is left, and draws it.
    expect(find.text('2,000 kcal left'), findsOneWidget);
    expect(_bar, findsOneWidget);

    await _log(tester, session, on: today);

    // After: the same card, counted down — not the bare total the card
    // falls back to when it cannot find a target.
    expect(
      find.text('1,600 kcal left'),
      findsOneWidget,
      reason: 'the headline stopped comparing against the target',
    );
    expect(_bar, findsOneWidget, reason: 'the calorie bar disappeared');
    expect(find.text('400 of 2,000 kcal logged'), findsOneWidget);
    // Scoped to the card: "400 kcal" is also the breakfast row's own figure
    // further down the screen, and an unscoped finder would call that a
    // failure while the headline was perfectly correct.
    expect(
      _inCard(find.text('400 kcal')),
      findsNothing,
      reason: 'this is the no-targets headline, and there are targets',
    );
  });

  testWidgets('a day with no targets says so instead of a bare figure', (
    WidgetTester tester,
  ) async {
    // The card without targets is the card with them minus two things: no
    // "left", no bar. Nothing said why, and on an ordinary phone the
    // collapsed card hid the way to set them as well — which is how a
    // household can lose its targets and only be able to report that "the
    // bar disappeared".
    final DateTime today = dayKey(DateTime(2026, 12, 2));
    final _Session session = await _openDay(tester, on: today, targets: null);
    await _log(tester, session, on: today);

    expect(_bar, findsNothing);
    expect(_inCard(find.text('400 kcal')), findsOneWidget);
    expect(
      _inCard(find.text('Set targets')),
      findsOneWidget,
      reason: 'the card gave no way to set the targets it has not got',
    );
  });

  testWidgets('and so do they on a day that is not today', (
    WidgetTester tester,
  ) async {
    // Logging somewhere other than today is ordinary — a backdated meal, or
    // tomorrow's plan — and it is the case where the day on screen and the
    // week the targets were resolved for can most easily come apart.
    final DateTime other = dayKey(DateTime(2026, 12, 5));
    final _Session session = await _openDay(tester, on: other);

    expect(_bar, findsOneWidget);

    await _log(tester, session, on: other);

    expect(find.text('1,600 kcal left'), findsOneWidget);
    expect(_bar, findsOneWidget);
  });
}
