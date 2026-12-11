import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/planning/day_picker_range.dart';
import 'package:hearth/domain/planning/week.dart';

/// Which days each job offers (review N21).
///
/// The picker pinned its range to the globally selected date whoever asked.
/// Right for three of its four jobs; wrong for copy day, where the day being
/// copied and the day on screen are the same only until somebody navigates.
void main() {
  group('copy day', () {
    test('begins the calendar day after the source', () {
      final List<DateTime> days = dayPickerRange(
        intent: DayPickerIntent.copyDay,
        anchor: DateTime(2026, 8, 31),
        source: DateTime(2026, 8, 31),
      );

      expect(days.first, DateTime(2026, 9, 1));
      expect(days, hasLength(copyDayHorizon));
      expect(days.last, DateTime(2026, 9, 14));
    });

    test('never offers the day being copied', () {
      final DateTime source = DateTime(2026, 8, 31);
      final List<DateTime> days = dayPickerRange(
        intent: DayPickerIntent.copyDay,
        anchor: source,
        source: source,
      );

      expect(
        days.where((DateTime d) => isSameDay(d, source)),
        isEmpty,
        reason: 'a day is not one of its own destinations',
      );
    });

    test('is measured from the source, not from the day on screen', () {
      // The hazard the intent exists for: open the picker from Monday, after
      // the week view has moved the selection elsewhere.
      final List<DateTime> days = dayPickerRange(
        intent: DayPickerIntent.copyDay,
        anchor: DateTime(2026, 10, 20),
        source: DateTime(2026, 8, 31),
      );

      expect(days.first, DateTime(2026, 9, 1));
    });

    test('Thursday leads to Friday', () {
      final List<DateTime> days = dayPickerRange(
        intent: DayPickerIntent.copyDay,
        anchor: DateTime(2026, 9, 3),
        source: DateTime(2026, 9, 3),
      );

      expect(days.first.weekday, DateTime.friday);
      expect(days.first, DateTime(2026, 9, 4));
    });

    test('Sunday leads to Monday, across the week boundary', () {
      // The range is a run of days, not a pair of weeks: a Sunday source
      // would otherwise offer six days that are already past.
      final List<DateTime> days = dayPickerRange(
        intent: DayPickerIntent.copyDay,
        anchor: DateTime(2026, 9, 6),
        source: DateTime(2026, 9, 6),
      );

      expect(days.first.weekday, DateTime.monday);
      expect(days.first, DateTime(2026, 9, 7));
    });

    test('31 December leads to 1 January', () {
      final List<DateTime> days = dayPickerRange(
        intent: DayPickerIntent.copyDay,
        anchor: DateTime(2026, 12, 31),
        source: DateTime(2026, 12, 31),
      );

      expect(days.first, DateTime(2027, 1, 1));
      expect(days.last, DateTime(2027, 1, 14));
    });

    test('a leap day is a day like any other', () {
      final List<DateTime> days = dayPickerRange(
        intent: DayPickerIntent.copyDay,
        anchor: DateTime(2028, 2, 28),
        source: DateTime(2028, 2, 28),
      );

      expect(days.first, DateTime(2028, 2, 29));
      expect(days[1], DateTime(2028, 3, 1));
    });

    test('every day is distinct, and in calendar order', () {
      final List<DateTime> days = dayPickerRange(
        intent: DayPickerIntent.copyDay,
        anchor: DateTime(2026, 8, 31),
        source: DateTime(2026, 8, 31),
      );

      expect(days.toSet(), hasLength(days.length));
      final List<DateTime> sorted = <DateTime>[...days]..sort();
      expect(days, sorted);
    });

    test('and a time of day on the source does not shift the range', () {
      final List<DateTime> days = dayPickerRange(
        intent: DayPickerIntent.copyDay,
        anchor: DateTime(2026, 8, 31),
        source: DateTime(2026, 8, 31, 23, 45),
      );

      expect(days.first, DateTime(2026, 9, 1));
    });
  });

  group('across a daylight-saving change', () {
    // The two nights a year a local day is 23 or 25 hours long. Adding
    // `Duration(days: 1)` lands either side of midnight and belongs to the
    // wrong date; `addDays` is calendar arithmetic and does not.
    for (final ({String name, DateTime source}) change
        in <({String name, DateTime source})>[
          (name: 'spring forward', source: DateTime(2027, 3, 13)),
          (name: 'fall back', source: DateTime(2027, 11, 6)),
        ]) {
      test('${change.name} still gives one row per date', () {
        final List<DateTime> days = dayPickerRange(
          intent: DayPickerIntent.copyDay,
          anchor: change.source,
          source: change.source,
        );

        expect(days, hasLength(copyDayHorizon));
        expect(days.toSet(), hasLength(copyDayHorizon));
        for (int i = 1; i < days.length; i++) {
          expect(
            calendarDaysBetween(days[i - 1], days[i]),
            1,
            reason: 'consecutive dates, whatever the clocks did',
          );
        }
      });
    }
  });

  group('the other three jobs are unchanged', () {
    final DateTime anchor = DateTime(2026, 8, 31); // Monday.

    test('meal prep is this week and the next, from the day on screen', () {
      final List<DateTime> days = dayPickerRange(
        intent: DayPickerIntent.mealPrep,
        anchor: anchor,
      );

      expect(days, hasLength(14));
      expect(days.first, DateTime(2026, 8, 31));
      expect(days.last, DateTime(2026, 9, 13));
      expect(
        days.first.weekday,
        DateTime.monday,
        reason: 'whole weeks, Monday first',
      );
    });

    test('meal prep offers the day on screen itself', () {
      final List<DateTime> days = dayPickerRange(
        intent: DayPickerIntent.mealPrep,
        anchor: anchor,
      );

      expect(
        days.any((DateTime d) => isSameDay(d, anchor)),
        isTrue,
        reason: 'a batch can start today',
      );
    });

    test('moving one meal still reaches back a week', () {
      final List<DateTime> days = dayPickerRange(
        intent: DayPickerIntent.oneMeal,
        anchor: anchor,
      );

      expect(days, hasLength(21));
      expect(days.first, DateTime(2026, 8, 24));
      expect(
        days.first.isBefore(anchor),
        isTrue,
        reason:
            'the correction this exists for is a mis-filed meal noticed a '
            'day or two later — N21 must not take that away',
      );
      expect(days.last, DateTime(2026, 9, 13));
    });

    test('and a Monday still reaches yesterday', () {
      // The case that made the earlier week necessary: open the app on a
      // Monday and yesterday is in the week before.
      final List<DateTime> days = dayPickerRange(
        intent: DayPickerIntent.oneMeal,
        anchor: anchor,
      );

      expect(days, contains(DateTime(2026, 8, 30)));
    });
  });
}
