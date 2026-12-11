import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../domain/planning/day_format.dart';
import '../../domain/planning/day_picker_range.dart';
import '../../domain/planning/meal_plan.dart';
import '../../domain/planning/week.dart';

/// Where one meal is going: a day and a meal slot (review N02).
@immutable
class MealDestination {
  const MealDestination({required this.date, required this.slot});

  final DateTime date;
  final MealSlot slot;
}

/// Picks several days at once.
///
/// Shared by copy-day and meal-prep assignment because they ask the same
/// question — "which days?" — and answering it twice in two different shapes
/// would be the app's problem leaking into the user's.
Future<List<DateTime>?> showDayPicker(
  BuildContext context, {
  required String title,
  required String actionLabel,
  required DayPickerIntent intent,

  /// The day being copied. Required by [DayPickerIntent.copyDay], whose
  /// range begins the day after it, and which excludes it (review N21).
  DateTime? source,
  String? note,
}) async => await _show(
  context,
  title: title,
  actionLabel: actionLabel,
  intent: intent,
  source: source,
  note: note,
) as List<DateTime>?;

/// Asks for a single day *and* a slot, for moving or repeating one meal.
///
/// The same sheet as [showDayPicker] rather than one beside it: the list of
/// days, the height cap and the footer are the same problem solved once, and
/// two copies of a day list would drift the moment either grew a month view.
/// What changes is that one day is chosen instead of several, and that the
/// slot is part of the answer — "the wrong day" and "the wrong meal" are the
/// same correction, and asking for them on two screens would be two.
Future<MealDestination?> showMealDestination(
  BuildContext context, {
  required String title,
  required String actionLabel,
  required MealSlot slot,
}) async => await _show(
  context,
  title: title,
  actionLabel: actionLabel,
  intent: DayPickerIntent.oneMeal,
  slot: slot,
) as MealDestination?;

Future<Object?> _show(
  BuildContext context, {
  required String title,
  required String actionLabel,
  required DayPickerIntent intent,
  DateTime? source,
  MealSlot? slot,
  String? note,
}) => showModalBottomSheet<Object>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (BuildContext context) => _DayPickerSheet(
    title: title,
    actionLabel: actionLabel,
    intent: intent,
    source: source,
    slot: slot,
    note: note,
  ),
);

class _DayPickerSheet extends ConsumerStatefulWidget {
  const _DayPickerSheet({
    required this.title,
    required this.actionLabel,
    required this.intent,
    this.source,
    this.slot,
    this.note,
  });

  final String title;
  final String actionLabel;

  /// What the sheet is being asked for, which decides which days it offers
  /// (review N21).
  final DayPickerIntent intent;

  /// The day being acted on, for the intent that has one. Captured when the
  /// sheet opens: midnight passing, or the week view moving the selection,
  /// must not redirect a copy that is already being chosen.
  final DateTime? source;

  /// One sentence under the title saying what choosing these days will do.
  final String? note;

  /// The slot to open on, when one meal is being moved or repeated. Null for
  /// the several-days assignment, which has no slot of its own to change.
  final MealSlot? slot;

  /// One day, or several. Set by asking for a slot: a meal is in one place.
  bool get single => slot != null;

  @override
  ConsumerState<_DayPickerSheet> createState() => _DayPickerSheetState();
}

class _DayPickerSheetState extends ConsumerState<_DayPickerSheet> {
  final Set<DateTime> _selected = <DateTime>{};
  late MealSlot _slot = widget.slot ?? MealSlot.breakfast;

  /// Whether the action has been taken once already (review N05).
  ///
  /// The button pops the sheet, and a second press landing in the same frame
  /// pops the screen underneath it. Four surfaces share this sheet — copy
  /// day, meal prep, move meal, plan again — so the guard belongs here
  /// rather than four times over in their callers.
  bool _submitted = false;

  /// The day on screen when the sheet opened.
  ///
  /// Read once rather than watched. The range must not move under somebody
  /// who is half way through choosing — midnight passing, or a week view
  /// behind the sheet changing the selection, would otherwise redirect the
  /// write (review N21).
  late final DateTime _anchor = ref.read(selectedDateProvider);

  /// Days chosen through the calendar, outside the offered range.
  final Set<DateTime> _alsoOffered = <DateTime>{};

  void _confirm(Object result) {
    if (_submitted) return;
    setState(() => _submitted = true);
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final bool scrollMealSlots =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(16) > 20;
    // Which days, and why those: [dayPickerRange] owns the answer, and
    // [DayPickerIntent] is how the caller says which question it is asking
    // (review N21). Copying reads nothing from the day on screen.
    final List<DateTime> days = <DateTime>[
      ...dayPickerRange(
        intent: widget.intent,
        anchor: _anchor,
        source: widget.source,
      ),
      // Days chosen through the calendar, which may be outside the range
      // and may be earlier than it. Kept in calendar order with the rest so
      // the list reads as one list.
      ..._alsoOffered,
    ]..sort((DateTime a, DateTime b) => a.compareTo(b));

    return ConstrainedBox(
      // Without a cap the sheet grows past the top of the screen and its
      // header ends up behind the status bar — two weeks of days is more than
      // fits. Leaving a margin also keeps the dismiss-by-tapping-above
      // gesture available.
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(HearthRadius.xl),
          ),
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  children: <Widget>[
                    // The title can grow with the system text setting. Let it
                    // scroll with the choices, rather than taking their whole
                    // viewport while the footer is pushed below the sheet.
                    Padding(
                      padding: const EdgeInsets.all(HearthSpacing.lg),
                      child: Wrap(
                        spacing: HearthSpacing.md,
                        runSpacing: HearthSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Text(widget.title, style: context.text.sectionHeader),
                        ],
                      ),
                    ),
                    // What choosing these days will do, said before it is
                    // done rather than in the confirmation afterwards
                    // (review N21).
                    if (widget.note case final String note)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          HearthSpacing.lg,
                          0,
                          HearthSpacing.lg,
                          HearthSpacing.md,
                        ),
                        child: Text(
                          note,
                          style: context.text.metadata.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                    for (final DateTime day in days)
                      // A day is never one of its own destinations.
                      if (widget.source == null ||
                          !isSameDay(day, widget.source!))
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: HearthSpacing.lg,
                          ),
                          child: _DayCheck(
                            day: day,
                            label: _label(day),
                            selected: _selected.contains(day),
                            single: widget.single,
                            onChanged: (bool value) => setState(() {
                              // One meal is in one place, so choosing a day
                              // here replaces the choice rather than adding
                              // to it — and cannot un-choose the only answer.
                              if (widget.single) {
                                if (value) {
                                  _selected
                                    ..clear()
                                    ..add(day);
                                }
                                return;
                              }
                              if (value) {
                                _selected.add(day);
                              } else {
                                _selected.remove(day);
                              }
                            }),
                          ),
                        ),
                    // Anything outside the offered run, earlier days
                    // included when that is deliberately what is wanted
                    // (review N21). At the end of the list, where somebody
                    // arrives having not found their date among them.
                    if (!widget.single)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: HearthSpacing.lg,
                          vertical: HearthSpacing.sm,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: _chooseOtherDate,
                            icon: const Icon(Icons.calendar_month, size: 20),
                            label: const Text('Choose other dates'),
                          ),
                        ),
                      ),
                    if (widget.single && scrollMealSlots) _mealSlots(),
                  ],
                ),
              ),
              if (widget.single && !scrollMealSlots) _mealSlots(),
              Padding(
                padding: const EdgeInsets.all(HearthSpacing.lg),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: HearthSpacing.sm,
                  runSpacing: HearthSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    // The count sits beside the action, in the footer that
                    // does not scroll. It used to be in the title, which
                    // scrolls away the moment you reach the days you are
                    // counting — so the number was gone exactly when it was
                    // being changed (review N21). It wraps onto its own line
                    // at large text rather than shrinking.
                    if (!widget.single)
                      Text(
                        _selected.isEmpty
                            ? 'Choose a date to continue'
                            : '${_selected.length} '
                                  '${_selected.length == 1 ? 'day' : 'days'} '
                                  'selected',
                        style: context.text.metadata.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: _selected.isEmpty || _submitted
                          ? null
                          : () => _confirm(
                              widget.single
                                  ? MealDestination(
                                      date: _selected.single,
                                      slot: _slot,
                                    )
                                  : (_selected.toList()..sort(
                                      (DateTime a, DateTime b) =>
                                          a.compareTo(b),
                                    )),
                            ),
                      child: Text(widget.actionLabel),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mealSlots() => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: HearthSpacing.lg,
      vertical: HearthSpacing.sm,
    ),
    child: Wrap(
      spacing: HearthSpacing.sm,
      runSpacing: HearthSpacing.sm,
      children: <Widget>[
        for (final MealSlot slot in MealSlot.values)
          ChoiceChip(
            label: Text(slot.label),
            selected: slot == _slot,
            onSelected: (bool picked) {
              if (picked) setState(() => _slot = slot);
            },
          ),
      ],
    ),
  );

  /// Opens the system calendar for a date outside the offered run.
  ///
  /// Earlier days included: the run is what is likely, not what is allowed.
  Future<void> _chooseOtherDate() async {
    final DateTime start = _anchor;
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: widget.source == null
          ? start
          : addDays(dayKey(widget.source!), 1),
      firstDate: addDays(start, -365),
      lastDate: addDays(start, 365),
      helpText: 'Choose a date',
    );
    if (picked == null || !mounted) return;

    final DateTime day = dayKey(picked);
    // The source day is not a destination, whichever route reaches it.
    if (widget.source != null && isSameDay(day, widget.source!)) return;
    setState(() {
      _alsoOffered.add(day);
      _selected.add(day);
    });
  }

  String _label(DateTime day) {
    // `relativeDay` counts calendar days rather than elapsed hours. This
    // sheet picks the days a meal is moved or copied onto, so "today" naming
    // the wrong one is the same defect as F05 with more consequences.
    final String dated = '${weekdayName(day)} ${shortDate(day)}';
    final String? near = relativeDay(day);
    // The relative word in parentheses rather than after a centred dot
    // (review N10). It is a gloss on the date beside it — "Friday 12/12
    // (tomorrow)" — and parentheses say subordinate in a way a dot, which
    // reads as "and also", does not.
    return near == null ? dated : '$dated (${near.toLowerCase()})';
  }
}

class _DayCheck extends StatelessWidget {
  const _DayCheck({
    required this.day,
    required this.label,
    required this.selected,
    required this.onChanged,
    this.single = false,
  });

  final DateTime day;
  final String label;
  final bool selected;
  final ValueChanged<bool> onChanged;

  /// One of these, or any number. It changes the icon, because a checkbox
  /// promises you can tick a second one.
  final bool single;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: HearthSpacing.sm),
      child: Semantics(
        // A radio announces as a radio. `checked` reads as a tick box, which
        // promises you can tick a second one — and choosing a second day here
        // silently replaces the first (spec §6.3).
        checked: single ? null : selected,
        selected: single ? selected : null,
        inMutuallyExclusiveGroup: single ? true : null,
        label: label,
        // Tapping the chosen one again is not an action: the parent ignores
        // a deselection, so announcing one would offer something that does
        // nothing.
        onTap: single && selected ? null : () => onChanged(!selected),
        excludeSemantics: true,
        child: Material(
          color: selected ? colors.surfaceSunken : colors.surface,
          borderRadius: BorderRadius.circular(HearthRadius.md),
          child: InkWell(
            onTap: single && selected ? null : () => onChanged(!selected),
            borderRadius: BorderRadius.circular(HearthRadius.md),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(HearthRadius.md),
                border: Border.all(
                  color: selected ? colors.outlineStrong : colors.outline,
                ),
              ),
              padding: const EdgeInsets.all(HearthSpacing.md),
              child: Row(
                children: <Widget>[
                  // Selection is carried by an icon as well as the fill, so it
                  // does not rest on colour alone (spec §6.3).
                  Icon(
                    single
                        ? (selected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked)
                        : (selected
                              ? Icons.check_box
                              : Icons.check_box_outline_blank),
                    size: 20,
                    color: selected ? colors.accent : colors.textMuted,
                  ),
                  const SizedBox(width: HearthSpacing.md),
                  Expanded(child: Text(label, style: context.text.ingredient)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
