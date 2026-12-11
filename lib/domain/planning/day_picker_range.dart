import 'week.dart';

/// Why the day picker is open (review N21).
///
/// The sheet asks one question — which days? — for four different jobs, and
/// they do not want the same answer. It used to pin its range to the globally
/// selected date whoever asked, which is right for three of them and wrong
/// for the one where the day being acted on and the day being looked at are
/// not the same.
enum DayPickerIntent {
  /// Copying a whole day onto others.
  ///
  /// The destinations begin the calendar day *after* the source and run
  /// forward: copying forward is what this is for, and the source day is
  /// never one of its own destinations. The range is measured from the day
  /// being copied, not from the day on screen — they are the same only
  /// until somebody navigates.
  copyDay,

  /// Assigning one batch across several days.
  ///
  /// The near future from where you are: "this batch is dinner Mon/Tue/Wed"
  /// is said while looking at the week it is about.
  mealPrep,

  /// Moving one meal, or planning it again.
  ///
  /// Reaches back a week as well as forward. The correction it exists for is
  /// noticing a mis-filed meal a day or two *later*, and a range that starts
  /// today cannot express that at all: open the app on a Monday and
  /// yesterday is in the week before.
  oneMeal,
}

/// How many days [DayPickerIntent.copyDay] offers before asking for a date.
///
/// Two weeks: long enough for "the same again next Tuesday", short enough to
/// read without a calendar. Anything further off is a date somebody has in
/// mind rather than one they are browsing for, and that is what the
/// choose-a-date route is.
const int copyDayHorizon = 14;

/// The days [intent] offers, in calendar order.
///
/// [anchor] is the day on screen; [source] is the day being acted on, which
/// only [DayPickerIntent.copyDay] has and needs. Everything here is calendar
/// arithmetic through [addDays], so a range crossing a daylight-saving change
/// still has one row per date rather than a doubled or missing day.
List<DateTime> dayPickerRange({
  required DayPickerIntent intent,
  required DateTime anchor,
  DateTime? source,
}) {
  switch (intent) {
    case DayPickerIntent.copyDay:
      assert(
        source != null,
        'Copying needs the day it is copying from: the range begins the day '
        'after it, and the day on screen may be any other day by then.',
      );
      final DateTime from = dayKey(source ?? anchor);
      return <DateTime>[
        for (int i = 1; i <= copyDayHorizon; i++) addDays(from, i),
      ];
    case DayPickerIntent.mealPrep:
      return <DateTime>[...weekOf(anchor), ...weekOf(addDays(anchor, 7))];
    case DayPickerIntent.oneMeal:
      return <DateTime>[
        ...weekOf(addDays(anchor, -7)),
        ...weekOf(anchor),
        ...weekOf(addDays(anchor, 7)),
      ];
  }
}
