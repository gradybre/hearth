import 'package:flutter/material.dart';

import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../domain/planning/day_format.dart';
import '../../domain/planning/week.dart';

/// The planner's title, its date stepper and its actions (spec §5.6, and the
/// November 2026 templates).
///
/// Two rows, not one. The title row carries the day in words and the Day /
/// Week control beside it; the row under it is the stepper — previous at the
/// left edge, next at the right, and the date centred between them. The
/// control used to be fixed chrome above the whole screen, owned by
/// [PlanScreen], which is why the templates' first row did not exist: the
/// title and the control were never in the same widget.
///
/// **The stepper balances rather than centring by arithmetic.** Two buttons
/// on the left, two on the right, so an `Expanded` between them puts the date
/// in the middle of the row and not in the middle of what is left over. The
/// templates draw only the two arrows; Hearth has "go to today" and, on the
/// day, a copy — neither is something the templates thought about, and
/// neither is given up to match a picture.
///
/// Keep this inside the screen's scroll view. The compact layout gives the
/// date its own line and spends no space repeating the selected Day view.
/// Callers own date changes, copying, and saved-week actions.
class PlanDateHeader extends StatelessWidget {
  const PlanDateHeader.day({
    required DateTime date,
    required this.onPrevious,
    required this.onToday,
    required this.onNext,
    required VoidCallback onCopy,
    this.today,
    this.viewControl,
    super.key,
  }) : _firstDay = date,
       _lastDay = null,
       _onCopy = onCopy,
       _trailingAction = null;

  const PlanDateHeader.week({
    required DateTime firstDay,
    required DateTime lastDay,
    required this.onPrevious,
    required this.onToday,
    required this.onNext,
    required Widget trailingAction,
    this.today,
    this.viewControl,
    super.key,
  }) : _firstDay = firstDay,
       _lastDay = lastDay,
       _onCopy = null,
       _trailingAction = trailingAction;

  final DateTime _firstDay;
  final DateTime? _lastDay;
  final VoidCallback? _onCopy;
  final Widget? _trailingAction;
  final VoidCallback onPrevious;
  final VoidCallback onToday;
  final VoidCallback onNext;

  /// A calendar reference for relative headings and visible years.
  final DateTime? today;

  /// The Day / Week control, drawn on the title row beside the heading.
  ///
  /// Passed in rather than built here: this widget knows about a date, not
  /// about which of the planner's two views is showing, and the week's
  /// control carries a second level of choice the day's does not.
  final Widget? viewControl;

  bool get _isWeek => _lastDay != null;

  static String _month(DateTime day) => monthName(day).substring(0, 3);

  static String _fullDate(DateTime day) =>
      '${weekdayName(day)}, ${monthName(day)} ${day.day}, ${day.year}';

  String _dateLabel(DateTime currentDay) {
    final DateTime from = _firstDay;
    final DateTime? to = _lastDay;
    if (to == null) {
      final String year = from.year == currentDay.year ? '' : ', ${from.year}';
      return '${shortWeekdayName(from)}, ${_month(from)} ${from.day}$year';
    }
    if (from.year != to.year) {
      return '${_month(from)} ${from.day}, ${from.year} – '
          '${_month(to)} ${to.day}, ${to.year}';
    }
    final String year = from.year == currentDay.year ? '' : ', ${from.year}';
    if (from.month == to.month) {
      return '${_month(from)} ${from.day}–${to.day}$year';
    }
    return '${_month(from)} ${from.day} – ${_month(to)} ${to.day}$year';
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (BuildContext context, BoxConstraints constraints) {
      final bool compact =
          constraints.maxWidth < 340 ||
          MediaQuery.textScalerOf(context).scale(16) > 20;
      final DateTime currentDay = today ?? DateTime.now();
      final String semantics = _isWeek
          ? '${_fullDate(_firstDay)} through ${_fullDate(_lastDay!)}'
          : _fullDate(_firstDay);

      // The date itself, wherever it ends up: centred between the arrows on
      // an ordinary screen, on its own line above them when the words have
      // grown too big for a row.
      final Widget date = Semantics(
        // A node of its own. With `container: false` the annotation is
        // merged into whatever encloses it — and inside the stepper's Row
        // that is a layout box with no semantics of its own, so the label
        // was dropped and the date announced itself as "Wed, Sep 30" or not
        // at all. It only worked while this wrapped the header's whole
        // left-hand column.
        container: true,
        header: true,
        label: semantics,
        excludeSemantics: true,
        child: Text(
          _dateLabel(currentDay),
          key: const ValueKey<String>('plan-date-label'),
          textAlign: compact ? TextAlign.start : TextAlign.center,
          // One role everywhere it appears, up from the muted metadata the
          // day used to draw and down from the serif heading the week did.
          // Alone in the middle of its own row it is no longer a caption
          // under a heading — it is the thing the row is about.
          //
          // The week took the heading role because it was the week's only
          // name, and in the stepper that cost more than it bought: the two
          // buttons on each side take a fixed 192 points, so on a 390pt
          // phone the date has about 166 to live in, and "Dec 28, 2026 –
          // Jan 3, 2027" at twenty points of serif is two lines of it at
          // the ordinary text size.
          style: context.text.label,
        ),
      );

      // What the screen is called. "Today" or the weekday on the day;
      // "Week plan" on the week, which board C2 gives a name of its own
      // rather than leaving the date range to be both the title and the
      // stepper's label.
      //
      // Dropped when the words have grown too big for a row: at three
      // times the text the title and the view control together are more
      // than a 320-point phone has, and the stepper below says which
      // dates these are either way.
      final String? titleText = compact
          ? null
          : _isWeek
          ? 'Week plan'
          : relativeDay(_firstDay, today: currentDay) ?? weekdayName(_firstDay);

      // Every word this title could be, not merely today's.
      //
      // The role below is chosen against the *widest* of them, because the
      // alternative is a header that changes shape as you scroll: "Tuesday"
      // is 180 points at the title size and "Wednesday" is 246, so deciding
      // per day gives two days of the same week two different headings on
      // the same phone, one swipe apart.
      final List<String> titleCandidates = _isWeek
          ? const <String>['Week plan']
          : <String>[
              'Today',
              'Yesterday',
              'Tomorrow',
              for (final DateTime day in weekOf(_firstDay)) weekdayName(day),
            ];

      final Widget? titleRow = titleText == null
          // Nothing to push against, so the control keeps the place it has
          // always had on a header with no heading.
          ? viewControl
          : Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                // The control takes the width it needs and the heading takes
                // what is left — which is the whole of the fix. In a `Wrap`
                // the pair reflowed when they would not fit, and
                // `spaceBetween` puts a lone child in a run at the *start*:
                // on a 390pt phone "Wednesday" sent the control down a line
                // and across to the left, while Tuesday kept it top right.
                Expanded(
                  child: LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints slot) {
                      final TextStyle? style = _titleStyleThatFits(
                        context,
                        titleCandidates,
                        slot.maxWidth,
                      );
                      // No role fits, so no heading — the rule this header
                      // already applies when the words outgrow the row. The
                      // stepper underneath names the date either way.
                      if (style == null) return const SizedBox.shrink();
                      return Text(
                        titleText,
                        style: style,
                        maxLines: 1,
                        softWrap: false,
                        // Belt and braces: the measurement above has already
                        // said this fits, and an ellipsis is a better failure
                        // than a painted overflow if a font ever disagrees.
                        overflow: TextOverflow.ellipsis,
                      );
                    },
                  ),
                ),
                if (viewControl case final Widget control) ...<Widget>[
                  const SizedBox(width: HearthSpacing.sm),
                  control,
                ],
              ],
            );

      final Widget previous = _button(
        tooltip: _isWeek ? 'Previous week' : 'Previous day',
        icon: Icons.chevron_left,
        onPressed: onPrevious,
      );
      final Widget toToday = _button(
        tooltip: _isWeek ? 'Go to this week' : 'Go to today',
        icon: Icons.today_outlined,
        onPressed: onToday,
      );
      final Widget next = _button(
        tooltip: _isWeek ? 'Next week' : 'Next day',
        icon: Icons.chevron_right,
        onPressed: onNext,
      );
      final Widget? extra = _onCopy == null
          ? _trailingAction == null
                ? null
                : ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: HearthTouch.androidTarget,
                      minHeight: HearthTouch.androidTarget,
                    ),
                    child: _trailingAction,
                  )
          : _button(
              tooltip: 'Copy this day to other days',
              icon: Icons.copy_all,
              onPressed: _onCopy,
            );

      if (compact) {
        // No stepper here: at three times the text one arrow and the date
        // are already wider than a small phone, and a row that cannot hold
        // its middle puts the date off the side of the screen. The date
        // takes the full width and the controls follow it, which is what
        // this layout has always done (spec §6.3).
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (titleRow case final Widget row) ...<Widget>[
              row,
              const SizedBox(height: HearthSpacing.xs),
            ],
            date,
            const SizedBox(height: HearthSpacing.xs),
            Wrap(
              key: const ValueKey<String>('plan-date-navigation'),
              spacing: HearthSpacing.xs,
              runSpacing: HearthSpacing.xs,
              children: <Widget>[previous, toToday, next, ?extra],
            ),
          ],
        );
      }

      // Board A2 draws this row as an arrow, the date, an arrow — and
      // nothing else. "Go to today" and "Copy this day to…" were two
      // more glyphs on it; the handoff authorises moving secondary
      // controls into the date's own menu, so that is where they are.
      // The date says it has one, and a long press is not the only way
      // in: it is a button and it opens on a tap.
      final Widget middle = _isWeek
          ? Center(child: date)
          // Centred by the Row around it, not by a Center inside it: a
          // Center given loose constraints takes the whole width, which
          // left the date in the middle and its chevron against the
          // right-hand edge with the arrow, reading as a third control
          // rather than as part of the date.
          : Center(
              child: _DateMenu(
                onToday: onToday,
                onCopy: _onCopy,
                spoken: semantics,
                child: date,
              ),
            );

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ?titleRow,
          Row(
            key: const ValueKey<String>('plan-date-navigation'),
            children: <Widget>[
              previous,
              if (_isWeek) toToday,
              // Centred in the row, not in what is left of it: the
              // widths on each side match, so the middle of this
              // Expanded is the middle of the header.
              Expanded(child: middle),
              if (_isWeek) ?extra,
              next,
            ],
          ),
        ],
      );
    },
  );

  /// The largest title role whose widest word fits in [available], or null
  /// when none of them does.
  ///
  /// A step between roles and never a scaled-down one: §6.3 asks for dynamic
  /// type *honoured*, so both candidates grow with the setting and the answer
  /// when neither fits is to drop the heading rather than to shrink it under
  /// the size somebody chose. That last case is what three times the text
  /// lands on, and it is the rule this header already followed by width.
  static TextStyle? _titleStyleThatFits(
    BuildContext context,
    Iterable<String> candidates,
    double available,
  ) {
    if (available <= 0 || !available.isFinite) return null;
    final TextScaler scaler = MediaQuery.textScalerOf(context);
    final TextDirection direction = Directionality.of(context);
    // Measure the style the `Text` will actually paint with, not the bare
    // token (review N10).
    //
    // This is where "Week pl…" came from. `_serifHeader` sets a family, a
    // size and its variations, and no `letterSpacing`; the painted Text
    // resolves that token *merged with the ambient DefaultTextStyle*,
    // which contributes 0.25. Nine characters of "Week plan" is 2.25
    // points of tracking the measurement never counted, so it measured
    // 221 against a 222-point slot, chose the 45pt role, and handed the
    // Text something 223.2 wide. The ellipsis then did its job silently:
    // `maxLines: 1` with `softWrap: false` paints no overflow stripe and
    // throws nothing, so the only evidence was the missing "an".
    //
    // Any hand-measurement that compares a bare token against a painted
    // Text is wrong by whatever the ambient style contributes. There is
    // one of those in this file; the test beside it covers two phone
    // widths and four text scales rather than the one that happened to
    // be looked at.
    final TextStyle ambient = DefaultTextStyle.of(context).style;
    for (final TextStyle style in <TextStyle>[
      context.text.screenTitle,
      context.text.screenSection,
    ]) {
      bool fits = true;
      for (final String word in candidates) {
        final TextPainter painter = TextPainter(
          text: TextSpan(text: word, style: ambient.merge(style)),
          textDirection: direction,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        // Ceil, because the slot is a whole number of points and a
        // fractional overhang still clips.
        final double width = painter.width.ceilToDouble();
        painter.dispose();
        if (width > available) {
          fits = false;
          break;
        }
      }
      if (fits) return style;
    }
    return null;
  }

  static Widget _button({
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
  }) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    constraints: const BoxConstraints(
      minWidth: HearthTouch.androidTarget,
      minHeight: HearthTouch.androidTarget,
    ),
    icon: Icon(icon),
  );
}

/// The date, and the two things you can do to the day behind it.
///
/// Board A2's date row is an arrow, the date and an arrow. "Go to today"
/// and "Copy this day to…" used to be glyphs on that row; the handoff
/// authorises moving secondary controls into the date's own menu, and
/// they are both about *this day*, which is what the date names.
///
/// A button, not a long press. A gesture nobody can see is not a way in,
/// and the chevron beside the date is what says there is more here.
class _DateMenu extends StatelessWidget {
  const _DateMenu({
    required this.onToday,
    required this.onCopy,
    required this.spoken,
    required this.child,
  });

  /// The date in full, for the one node this control exposes.
  final String spoken;

  final VoidCallback onToday;
  final VoidCallback? onCopy;
  final Widget child;

  static const double _chevron = 18;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    builder: (BuildContext context, MenuController controller, Widget? built) =>
        // Merged, not excluded. The date inside carries its own label
        // and the rest of the app looks this control up by it; what
        // this wrapper adds is that the thing is a button and what
        // pressing it does. Excluding the child instead would have
        // taken the date's name off the node, and leaving the InkWell
        // to speak for itself put a second, unlabelled tappable node
        // beside it — which is the thing the §6.3 sweep exists to
        // catch, and it caught it.
        MergeSemantics(
          child: Semantics(
            button: true,
            hint: "Opens the day's options",
            onTap: controller.open,
            child: InkWell(
              excludeFromSemantics: true,
              onTap: () =>
                  controller.isOpen ? controller.close() : controller.open(),
              borderRadius: BorderRadius.circular(HearthRadius.md),
              // A floor on the height, like every other control on this
              // row. The date is about twenty points of type and its
              // padding took it to twenty-eight, under the forty-four
              // this app holds every target to (spec §6.3) — and it had
              // never been a target before today.
              //
              // Forty-eight, not forty-four: the §6.3 sweep checks Apple's
              // floor and Android's, and this is hand-built so Material
              // does not pad it. It read 111 by 44 and failed the Android
              // guideline for as long as nothing landed on this screen to
              // check it — which the shell did not, until the diary became
              // what Nutrition opens on (review N09).
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: HearthTouch.androidTarget,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: HearthSpacing.xs,
                    vertical: HearthSpacing.xs,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      // The chevron's width again, on the other side.
                      // Without it the date and its mark are centred as a
                      // pair, which leaves the date itself nine points left
                      // of the middle — and the date is the thing board A2
                      // centres between the arrows.
                      const SizedBox(width: _chevron),
                      Flexible(child: child),
                      Icon(
                        Icons.keyboard_arrow_down,
                        size: _chevron,
                        color: context.colors.textMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
    menuChildren: <Widget>[
      MenuItemButton(
        leadingIcon: const Icon(Icons.today_outlined),
        onPressed: onToday,
        child: const Text('Go to today'),
      ),
      if (onCopy case final VoidCallback copy)
        MenuItemButton(
          leadingIcon: const Icon(Icons.copy_all),
          onPressed: copy,
          child: const Text('Copy this day to other days'),
        ),
    ],
  );
}
