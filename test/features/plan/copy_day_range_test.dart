import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/providers.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/domain/planning/day_format.dart';
import 'package:hearth/domain/planning/day_picker_range.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/planning/week.dart';
import 'package:hearth/features/plan/day_picker_sheet.dart';

/// The sheet keeps the promises the range makes (review N21).
///
/// [dayPickerRange] is unit-tested beside the calendar arithmetic; this is
/// about what reaches the screen: which rows are drawn, what the footer says
/// while nothing is chosen, that the source day is absent however it is
/// reached, and that the three other jobs are untouched.
void main() {
  // A Monday.
  final DateTime anchor = DateTime(2026, 8, 31);

  Future<List<Object?>> open(
    WidgetTester tester,
    Future<Object?> Function(BuildContext context) show, {
    DateTime? selected,
    double textScale = 1,
  }) async {
    final List<Object?> results = <Object?>[];
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          selectedDateProvider.overrideWith(
            () => _FixedDate(selected ?? anchor),
          ),
        ],
        child: MaterialApp(
          theme: HearthTheme.light(),
          home: Builder(
            builder: (BuildContext context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async => results.add(await show(context)),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return results;
  }

  Finder rowFor(DateTime day) =>
      find.textContaining('${weekdayName(day)} ${shortDate(day)}');

  Future<void> openCopy(
    WidgetTester tester, {
    required DateTime source,
    DateTime? selected,
    double textScale = 1,
  }) => open(
    tester,
    (BuildContext context) => showDayPicker(
      context,
      title: 'Copy this day to',
      actionLabel: 'Copy',
      intent: DayPickerIntent.copyDay,
      source: source,
      note: 'Copies arrive planned, not logged.',
    ),
    selected: selected,
    textScale: textScale,
  );

  group('copy day', () {
    testWidgets('the first day offered is the day after the source', (
      WidgetTester tester,
    ) async {
      await openCopy(tester, source: anchor);

      expect(rowFor(DateTime(2026, 9, 1)), findsOneWidget);
      expect(
        rowFor(anchor),
        findsNothing,
        reason: 'a day is not one of its own destinations',
      );
    });

    testWidgets('and it reaches a fortnight out', (WidgetTester tester) async {
      await openCopy(tester, source: anchor);

      final Finder last = rowFor(DateTime(2026, 9, 14));
      await tester.scrollUntilVisible(
        last,
        200,
        scrollable: find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Scrollable),
        ),
      );
      expect(last, findsOneWidget);
    });

    testWidgets('the range follows the source, not the screen', (
      WidgetTester tester,
    ) async {
      // The hazard the explicit intent exists for: the week view moved the
      // selection two months on while this day was the one being copied.
      await openCopy(tester, source: anchor, selected: DateTime(2026, 10, 20));

      expect(rowFor(DateTime(2026, 9, 1)), findsOneWidget);
      expect(rowFor(DateTime(2026, 10, 21)), findsNothing);
    });

    testWidgets('nothing is chosen when it opens', (WidgetTester tester) async {
      await openCopy(tester, source: anchor);

      expect(find.byIcon(Icons.check_box), findsNothing);
      expect(find.text('Choose a date to continue'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Copy'))
            .onPressed,
        isNull,
        reason: 'there is nothing to copy to yet',
      );
    });

    testWidgets('the count is in the footer, beside the action', (
      WidgetTester tester,
    ) async {
      await openCopy(tester, source: anchor);
      await tester.tap(rowFor(DateTime(2026, 9, 1)));
      await tester.pumpAndSettle();

      expect(find.text('1 day selected'), findsOneWidget);
      await tester.tap(rowFor(DateTime(2026, 9, 2)));
      await tester.pumpAndSettle();
      expect(find.text('2 days selected'), findsOneWidget);

      // Beside the action rather than above the list: the title scrolls
      // away exactly when the number is being changed.
      final Rect count = tester.getRect(find.text('2 days selected'));
      final Rect action = tester.getRect(
        find.widgetWithText(FilledButton, 'Copy'),
      );
      expect((count.center.dy - action.center.dy).abs(), lessThan(40));
    });

    testWidgets('the count survives scrolling to the far end', (
      WidgetTester tester,
    ) async {
      await openCopy(tester, source: anchor);
      await tester.tap(rowFor(DateTime(2026, 9, 1)));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        rowFor(DateTime(2026, 9, 14)),
        200,
        scrollable: find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('1 day selected'), findsOneWidget);
    });

    testWidgets('it says what copying will do before it is done', (
      WidgetTester tester,
    ) async {
      await openCopy(tester, source: anchor);
      expect(find.textContaining('planned, not logged'), findsOneWidget);
    });

    testWidgets('and the footer wraps rather than shrinking at 3x', (
      WidgetTester tester,
    ) async {
      await openCopy(tester, source: anchor, textScale: 3);

      final Finder count = find.text('Choose a date to continue');
      expect(count, findsOneWidget);
      final Rect bounds = tester.getRect(count);
      expect(bounds.left, greaterThanOrEqualTo(0));
      expect(bounds.right, lessThanOrEqualTo(390));
    });

    testWidgets('dates come back in calendar order, whatever the order '
        'they were chosen in', (WidgetTester tester) async {
      final List<Object?> results = await open(
        tester,
        (BuildContext context) => showDayPicker(
          context,
          title: 'Copy this day to',
          actionLabel: 'Copy',
          intent: DayPickerIntent.copyDay,
          source: anchor,
        ),
      );

      await tester.tap(rowFor(DateTime(2026, 9, 3)));
      await tester.pumpAndSettle();
      await tester.tap(rowFor(DateTime(2026, 9, 1)));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Copy'));
      await tester.pumpAndSettle();

      expect(results.single, <DateTime>[
        DateTime(2026, 9, 1),
        DateTime(2026, 9, 3),
      ]);
    });

    testWidgets('there is a way to a date outside the run', (
      WidgetTester tester,
    ) async {
      await openCopy(tester, source: anchor);

      final Finder other = find.text('Choose other dates');
      await tester.scrollUntilVisible(
        other,
        200,
        scrollable: find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Scrollable),
        ),
      );
      expect(other, findsOneWidget);
    });
  });

  group('the other jobs are untouched', () {
    testWidgets('moving one meal still offers yesterday', (
      WidgetTester tester,
    ) async {
      await open(
        tester,
        (BuildContext context) => showMealDestination(
          context,
          title: 'Move this meal',
          actionLabel: 'Move it',
          slot: MealSlot.breakfast,
        ),
      );

      // A Monday anchor, so yesterday is in the week before.
      expect(rowFor(addDays(anchor, -1)), findsOneWidget);
      expect(
        rowFor(anchor),
        findsOneWidget,
        reason:
            'moving a meal onto the same day, into another slot, is a '
            'correction people make',
      );
    });

    testWidgets('and it still chooses one day, not several', (
      WidgetTester tester,
    ) async {
      await open(
        tester,
        (BuildContext context) => showMealDestination(
          context,
          title: 'Move this meal',
          actionLabel: 'Move it',
          slot: MealSlot.breakfast,
        ),
      );

      // Two days near the top of a 21-day list, both on screen.
      await tester.tap(rowFor(DateTime(2026, 8, 25)));
      await tester.pumpAndSettle();
      await tester.tap(rowFor(DateTime(2026, 8, 26)));
      await tester.pumpAndSettle();

      expect(
        find.byIcon(Icons.radio_button_checked),
        findsOneWidget,
        reason: 'one meal is in one place',
      );
      expect(find.text('Choose other dates'), findsNothing);
    });

    testWidgets('meal prep starts from the day on screen and takes several', (
      WidgetTester tester,
    ) async {
      await open(
        tester,
        (BuildContext context) => showDayPicker(
          context,
          title: 'Add to which days?',
          actionLabel: 'Add to days',
          intent: DayPickerIntent.mealPrep,
        ),
      );

      expect(rowFor(anchor), findsOneWidget, reason: 'a batch can start today');
      await tester.tap(rowFor(anchor));
      await tester.pumpAndSettle();
      await tester.tap(rowFor(addDays(anchor, 1)));
      await tester.pumpAndSettle();
      expect(find.text('2 days selected'), findsOneWidget);
    });
  });
}

class _FixedDate extends SelectedDate {
  _FixedDate(this._date);

  final DateTime _date;

  @override
  DateTime build() => _date;
}
