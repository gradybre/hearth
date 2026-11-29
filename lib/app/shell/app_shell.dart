import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/recipes/timer_bar.dart';
import '../a11y/accessibility.dart';
import '../theme/hearth_colors.dart';
import '../theme/hearth_spacing.dart';
import '../theme/hearth_theme.dart';
import '../widgets/hearth_marks.dart';
import '../widgets/hearth_sketch.dart';
import 'destinations.dart';
import 'sections.dart';

/// The shell one section lives in (spec §6.2).
///
/// Desktop gets a sidebar, phone gets bottom tabs — "phone is capture and log,
/// desktop is plan and manage". The switch is on available width, not on
/// platform, so a narrow macOS window behaves like a phone rather than
/// squeezing a sidebar into nothing.
///
/// The shell shows one section's tabs, not the app's — it is handed a
/// [section] and reads its destinations. Which is why it also owns the way
/// back out: the four screens inside know nothing about there being a home
/// screen, and the way home has to be in the same place whichever one you are
/// looking at. It sits at the top of the sidebar on a wide window and in a
/// slim bar above the content on a narrow one, both of them saying "Home" in
/// words rather than trusting an icon to carry it (spec §6.3).
class AppShell extends StatelessWidget {
  const AppShell({
    required this.section,
    required this.child,
    required this.currentIndex,
    required this.onDestinationSelected,
    required this.onLeaveSection,
    super.key,
  });

  /// Width at or above which the sidebar replaces bottom tabs.
  static const double sidebarBreakpoint = 840;

  /// Which room this is. Supplies the tabs and the name in the chrome — so it
  /// is a built one, which is the only kind with tabs to supply.
  final BuiltSection section;

  final Widget child;
  final int currentIndex;
  final ValueChanged<int> onDestinationSelected;

  /// Back to the home screen.
  final VoidCallback onLeaveSection;

  @override
  Widget build(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= sidebarBreakpoint;
    return PopScope(
      // Entering a section replaces the route rather than pushing onto it (see
      // the router), so there is no home screen underneath to pop back to —
      // and without this, a system back from Recipes would close the app. In a
      // launcher-shaped app that is the wrong answer: back goes up a level,
      // and up a level is home. From home itself, back leaves, which is where
      // this scope no longer exists.
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) onLeaveSection();
      },
      child: Scaffold(
        backgroundColor: context.colors.background,
        body: wide
            ? _wideLayout(context)
            : Column(
                children: <Widget>[
                  _SectionBar(section: section, onLeave: onLeaveSection),
                  // The section bar has already stood clear of the status bar,
                  // and every screen behind these tabs is a Scaffold whose body
                  // is a SafeArea with no app bar above it. Left alone they
                  // would each clear the same 47 points a second time, which
                  // reads as a band of empty paper under the bar. The wide
                  // layout has no bar above the content, so it keeps its inset.
                  Expanded(
                    child: MediaQuery.removePadding(
                      context: context,
                      removeTop: true,
                      child: child,
                    ),
                  ),
                ],
              ),
        // The timer bar sits above the tabs rather than inside a screen: a
        // running timer belongs to the app, not to the recipe you happen to be
        // looking at (spec §5.2). It renders nothing when nothing is on.
        //
        // Carried here rather than once around the whole router, because it is
        // laid out as a Scaffold's bottom bar — which is what keeps it clear of
        // the keyboard and the home indicator. So the screens that can be the
        // whole of what you are looking at each carry one: this, the recipe
        // detail screen, and the home screen.
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const CookTimerBar(),
            // A tab bar for one tab is a row that can only ever say where you
            // already are — and `NavigationBar` refuses fewer than two
            // outright, which is how House's single tab rendered a blank
            // screen rather than a thermostat (spec §11).
            if (!wide && section.destinations.length > 1) _bottomTabs(context),
          ],
        ),
      ),
    );
  }

  Widget _wideLayout(BuildContext context) {
    final HearthColors colors = context.colors;
    return Row(
      // Stretched, so the rail is the height of the window. A Row centres its
      // children on the cross axis unless told otherwise, and the sidebar
      // sizes to its own content — so on a 900pt window it sat in a band down
      // the middle with empty paper above and below, and the way out of the
      // section began a third of the way down the screen (review §6.2.7:
      // "the sidebar floats around the vertical center").
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _Sidebar(
          section: section,
          currentIndex: currentIndex,
          onDestinationSelected: onDestinationSelected,
          onLeave: onLeaveSection,
        ),
        VerticalDivider(width: 1, thickness: 1, color: colors.outline),
        Expanded(child: child),
      ],
    );
  }

  /// The bar board C2 draws, which is not the bar Material ships.
  ///
  /// Built from primitives for the same reason [_Sidebar] is. `NavigationBar`
  /// puts its indicator behind the icon alone and offers no way to make one
  /// enclose the label too, and the board's mark is a single rounded rect
  /// around both. It also clamps its labels to 1.3x text internally, which
  /// is a cap on dynamic type — the opposite of §6.3's rule that the layout
  /// gives way and the text does not stop growing.
  ///
  /// So the cap is gone and the chrome gives way instead: the labels drop
  /// and the icons stay, once the labels no longer fit. Four words that
  /// want more than twice a 390-point row cannot be printed, and the
  /// alternative Material chose is to print them at a size the person did
  /// not ask for. Nothing becomes unreachable — every tab keeps its tap
  /// target, its tooltip and the spoken label it always had, which is the
  /// same trade board C3's title block makes when it stands down entirely.
  Widget _bottomTabs(BuildContext context) {
    final HearthColors colors = context.colors;
    return DecoratedBox(
      // The bar's own name. Tests used to ask for `NavigationBar`, which
      // answered "is the shell showing tabs" only for as long as the tabs
      // happened to be Material's — a widget class standing in for a
      // capability. This is the capability.
      key: const ValueKey<String>('bottom-tabs'),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.outline)),
      ),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final int count = section.destinations.length;
            // Measured, not borrowed from the app's generic reflow
            // threshold, because that threshold does not know how many
            // tabs are in the row. House has two, so each gets half a
            // phone and "Thermostat" still has room to spare at twice the
            // text — where the threshold would have dropped both words
            // with most of the row empty. Nutrition's four happen to run
            // out at about the same place the threshold fires, which is
            // the coincidence that makes the difference easy to miss.
            //
            // One answer for the whole bar: three words and a gap is worse
            // than four gaps.
            final double each = constraints.maxWidth / count;
            // The item's own padding on both sides, and one more of the
            // same to keep two labels from meeting in the middle.
            final double room = each - HearthSpacing.xs * 3;
            final TextStyle style = _tabLabelStyle(context, colors, false);
            final TextScaler scaler = MediaQuery.textScalerOf(context);
            final bool showLabels = section.destinations.every((
              AppDestination d,
            ) {
              final TextPainter painter = TextPainter(
                text: TextSpan(text: d.label, style: style),
                textScaler: scaler,
                maxLines: 1,
                textDirection: Directionality.of(context),
              )..layout();
              final bool fits = painter.width <= room;
              painter.dispose();
              return fits;
            });

            // The same 60 points the bar has always been, which is also
            // what C2 draws: its icon-and-label band measures 49, inside a
            // bar of about 60. Pinned rather than left to the content,
            // because the bar is laid out against the body and four points
            // of extra chrome is four points the shopping list does not
            // have — one fold assertion was already within half a point of
            // its budget, and found this.
            return Row(
              children: <Widget>[
                for (int i = 0; i < count; i++)
                  Expanded(
                    child: _BottomTab(
                      destination: section.destinations[i],
                      selected: i == currentIndex,
                      showLabel: showLabels,
                      onTap: () => onDestinationSelected(i),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The tab label's style, in one place: the bar measures with it before the
/// items draw with it, and a measurement taken against a different style is
/// a measurement of nothing.
///
/// Board C2 draws these at `body`, not at a caption size. Measured off its
/// bar: "Recipes" and "Shopping" carry descenders and give
/// 16.7pt from their ink; "Plan" and "Foods" have none and give 17.7 from
/// theirs, the two ratios disagreeing by about a point the way they always
/// do. `body` is the shipped token in that range, and no new type size was
/// invented to split the difference. The first attempt here was 13 — a
/// caption, which is what Material's bar draws and what made the shipped
/// bar read as chrome rather than as the four rooms of the app.
TextStyle _tabLabelStyle(
  BuildContext context,
  HearthColors colors,
  bool selected,
) => context.text.body.copyWith(
  color: selected ? colors.accent : colors.textPrimary,
  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
  // `body` carries the line height of something you read a paragraph of.
  // On one word of chrome that is air the bar does not have: C2 tucks the
  // label about two points under its icon, and at the token's own height
  // the icon, the gap and the word do not fit 60 points between them.
  height: 1.2,
);

/// One tab in the bar, drawn as C2 draws it.
class _BottomTab extends StatelessWidget {
  const _BottomTab({
    required this.destination,
    required this.selected,
    required this.showLabel,
    required this.onTap,
  });

  final AppDestination destination;
  final bool selected;
  final bool showLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Semantics(
      key: ValueKey<String>('tab-${destination.path}'),
      label: destination.semanticLabel,
      button: true,
      selected: selected,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        // The only place the word survives once the label has stood down,
        // for somebody who can see the icon and does not know it.
        message: destination.label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(HearthRadius.md),
          // The bar's own height, on the tab rather than on the row: the
          // row's height is unbounded here, and a stretched child of an
          // unbounded row is asked to be infinitely tall. Outside the
          // padding, so the tab is 60 and the fill inside it is inset the
          // way C2 insets its pill — put within, it made each tab 68, and
          // every point the bar grows is a point the screen above it
          // loses. A shopping-list fold assertion with 1.3 points of
          // slack is what found that.
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: HearthTouch.kitchenTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: HearthSpacing.xs,
                vertical: HearthSpacing.xs,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: selected ? colors.navSelected : Colors.transparent,
                  borderRadius: BorderRadius.circular(HearthRadius.md),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      selected ? destination.selectedIcon : destination.icon,
                      size: 24,
                      // Never the fill alone (§6.3): the icon switches to
                      // its filled variant and to the accent, and the word
                      // below it changes colour and weight.
                      color: selected ? colors.accent : colors.textSecondary,
                    ),
                    if (showLabel) ...<Widget>[
                      const SizedBox(height: HearthSpacing.xxs),
                      Text(
                        destination.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: _tabLabelStyle(context, colors, selected),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Hearth's own sidebar.
///
/// Built from primitives rather than [NavigationRail] because the rail's
/// semantics could not be made to expose a usable label per destination — and
/// screen-reader labels on every interactive element are a non-negotiable
/// (spec §6.3), not something to hand to a widget that might drop them.
class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.section,
    required this.currentIndex,
    required this.onDestinationSelected,
    required this.onLeave,
  });

  /// 14.5% of the window, which is what board B draws, clamped so a
  /// narrow desktop keeps a readable rail and a very wide one does not
  /// grow a corridor. It was a flat 208 at every size.
  static double widthFor(double windowWidth) =>
      HearthLayout.sidebar(windowWidth);

  final BuiltSection section;
  final int currentIndex;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final List<AppDestination> tabs = section.destinations;
    return Container(
      width: widthFor(MediaQuery.sizeOf(context).width),
      // The tan, not paper. `surfaceSunken` was measured off *this* sidebar
      // on board B — the foundation note says so — and then the sidebar
      // went on being drawn in `surface` while the tan was used for its
      // selected row. Which is why that row read as the sidebar having
      // swallowed it: the highlight was the ground's own colour.
      color: colors.surfaceSunken,
      padding: const EdgeInsets.symmetric(
        vertical: HearthSpacing.lg,
        horizontal: HearthSpacing.sm,
      ),
      child: SafeArea(
        right: false,
        // Scrollable, because the rail is a fixed 208pt column of text in a
        // window whose height the user chooses. A way home, a section heading
        // and four rows already run past the bottom of a 400pt window at 3x —
        // dynamic type is honoured, not capped (spec §6.3), so the rail has to
        // give way rather than the text.
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // The app's own name and mark, above the room you are in
              // (the November 2026 templates).
              //
              // Only at ordinary text sizes. "Hearth" is one word and a
              // 208pt rail cannot wrap it: at three times the text the
              // wordmark alone is wider than the column, and this rail is
              // already tight enough that a way home, a section heading and
              // four rows run past the bottom of a 400pt window. Decoration
              // gives up the space first.
              if (A11y.scaleOf(context) <= A11y.reflowThreshold) ...<Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    HearthSpacing.md,
                    0,
                    HearthSpacing.md,
                    HearthSpacing.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Hearth', style: context.text.sectionHeader),
                      const SizedBox(height: HearthSpacing.xs),
                      HearthSketch(
                        svg: kPotMark,
                        size: 44,
                        color: colors.textMuted,
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, thickness: 1, color: colors.outline),
                const SizedBox(height: HearthSpacing.sm),
              ],
              // The way out, above everything it is a way out of.
              _HomeItem(section: section, onTap: onLeave),
              const SizedBox(height: HearthSpacing.sm),
              // Which room you are in, so the tabs below are read as this
              // section's rather than as the whole app's.
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  HearthSpacing.md,
                  0,
                  HearthSpacing.md,
                  HearthSpacing.sm,
                ),
                child: Semantics(
                  header: true,
                  container: true,
                  child: Text(
                    section.label,
                    style: context.text.sectionHeader,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              for (int i = 0; i < tabs.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: HearthSpacing.xs),
                  child: _SidebarItem(
                    destination: tabs[i],
                    selected: i == currentIndex,
                    onTap: () => onDestinationSelected(i),
                  ),
                ),
              // Below the tabs, not among them: it is not one of this
              // section's screens and should not read as one.
              const _SettingsButton(),
            ],
          ),
        ),
      ),
    );
  }
}

/// The way into Settings, in whichever chrome is showing.
///
/// One widget rather than two spellings, because "the same place whichever
/// screen you are looking at" is the whole point of it: Settings used to live
/// on the home screen alone, so changing a preference about the screen you
/// were on meant leaving that screen and coming back.
///
/// It pushes rather than replacing, so Settings returns you to the section
/// you opened it from — which the home screen's own route does too.
class _SettingsButton extends StatelessWidget {
  const _SettingsButton({this.compact = false});

  /// Icon alone, for the slim bar above a phone's content. The sidebar has
  /// room for the word and uses it, the same way its other rows do.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    void open() => GoRouter.of(context).push('/settings');

    if (compact) {
      return IconButton(
        icon: Icon(Icons.settings_outlined, size: 20, color: colors.textMuted),
        tooltip: 'Settings',
        onPressed: open,
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: HearthSpacing.sm),
      child: Tooltip(
        message: 'Settings',
        child: TextButton.icon(
          onPressed: open,
          icon: Icon(
            Icons.settings_outlined,
            size: 18,
            color: colors.textMuted,
          ),
          label: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Settings',
              style: context.text.body.copyWith(color: colors.textSecondary),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          style: TextButton.styleFrom(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(
              horizontal: HearthSpacing.md,
              vertical: HearthSpacing.sm,
            ),
          ),
        ),
      ),
    );
  }
}

/// "‹ Home", at the top of the sidebar.
class _HomeItem extends StatelessWidget {
  const _HomeItem({required this.section, required this.onTap});

  final AppSection section;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Semantics(
      button: true,
      // Says where it goes and what it leaves, because "Home" alone is
      // ambiguous in an app whose sections are rooms (spec §6.3).
      label: 'Home. Leave ${section.label} and go back to all of Hearth.',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(HearthRadius.md),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(HearthRadius.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: HearthTouch.minTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: HearthSpacing.md,
                vertical: HearthSpacing.sm,
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.chevron_left,
                    size: 20,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(width: HearthSpacing.sm),
                  Expanded(
                    child: Text(
                      'Home',
                      style: context.text.label.copyWith(
                        color: colors.textSecondary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The narrow-window equivalent: a slim bar above the section, carrying the way
/// home on the left and the room's name on the right.
///
/// It costs a row of vertical space on a phone, which is the price of the way
/// out being in one predictable place rather than repeated inside four screens
/// that would each have to remember to draw it.
class _SectionBar extends StatelessWidget {
  const _SectionBar({required this.section, required this.onLeave});

  final AppSection section;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(bottom: BorderSide(color: colors.outline)),
      ),
      child: SafeArea(
        bottom: false,
        // Fixed shares rather than natural widths, so that turning dynamic
        // type all the way up ellipsises both halves instead of overflowing
        // the row (spec §6.3).
        child: Row(
          children: <Widget>[
            Flexible(
              flex: 3,
              child: _HomeItem(section: section, onTap: onLeave),
            ),
            Flexible(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  0,
                  HearthSpacing.sm,
                  HearthSpacing.sm,
                  HearthSpacing.sm,
                ),
                // Hard against the right edge, balancing the way home on the
                // left rather than floating in the middle of its share.
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    // The templates draw this bar as two words, one at
                    // each end, in one size: the way back on the left and
                    // where you are on the right. The section's own icon
                    // used to sit in front of the word — a 16pt glyph
                    // repeating what the word beside it already said, in
                    // the one strip of the screen with no room to spare.
                    Flexible(
                      child: Text(
                        section.label,
                        style: context.text.label.copyWith(
                          color: colors.textSecondary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    // Beyond the section's own name, so the bar reads
                    // "where you are" and then "the app's own settings" —
                    // and it is in the same place on every one of the four
                    // screens, which is the whole of the fix.
                    const _SettingsButton(compact: true),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final AppDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Semantics(
      key: ValueKey<String>('sidebar-${destination.path}'),
      label: destination.semanticLabel,
      button: true,
      selected: selected,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected ? colors.sidebarSelected : Colors.transparent,
        borderRadius: BorderRadius.circular(HearthRadius.md),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(HearthRadius.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: HearthTouch.minTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: HearthSpacing.md,
                vertical: HearthSpacing.sm,
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    selected ? destination.selectedIcon : destination.icon,
                    size: 20,
                    // Dark on the selected row, as board B draws it, and
                    // not only for that reason: the accent on
                    // `sidebarSelected` is 3.7:1.
                    color: selected ? colors.textPrimary : colors.textSecondary,
                  ),
                  const SizedBox(width: HearthSpacing.md),
                  Expanded(
                    child: Text(
                      destination.label,
                      style: context.text.label.copyWith(
                        color: selected
                            ? colors.textPrimary
                            : colors.textSecondary,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
