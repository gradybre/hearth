import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/a11y/accessibility.dart';
import '../../app/providers.dart';
import '../../app/shell/sections.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/hearth_sketch.dart';
import '../../app/widgets/recipe_art.dart';
import '../../app/widgets/screen_title.dart';
import '../recipes/timer_bar.dart';

/// The way into the house (spec §6.2, and the November 2026 templates).
///
/// Hearth is one app with several rooms in it, and this is the landing that
/// says so. Four cards of equal weight said something untrue about it: the
/// rooms are not equal, one of them is the reason the app exists, and the
/// screen read as a menu of four equivalent choices.
///
/// So the first room leads — its name in the serif, what is in it, and the
/// one thing it offers from the front door — and the rest are rows under it.
/// A row is still a door; what it is not is a claim to the same share of the
/// screen.
///
/// **Still no live data.** A hero showing today's remaining calories would be
/// the obvious next thing and would wire this screen to Nutrition's providers
/// — the exact coupling the registry exists to avoid. The button is not that:
/// it is an action the registry declares, so this screen knows that a section
/// may have one and how to draw it, and does not know what logging is or
/// which room does it.
///
/// One thing the templates draw that is not here yet: the illustrations. They
/// are hand-authored vector paths and their own change.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  /// The column stops widening here. On a Mac a single card stretched across
  /// 1400px reads as a stray banner; a centred column reads as a page.
  ///
  /// Held in the theme beside the width the *lists* use, so the two are one
  /// decision rather than two numbers in two files that happen to differ.
  static const double maxContentWidth = HearthLayout.launcherWidth;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final double gutter = MediaQuery.sizeOf(context).width >= 840
        ? HearthSpacing.gutterExpanded
        : HearthSpacing.gutterCompact;

    return Scaffold(
      backgroundColor: colors.background,
      // A running timer belongs to the app, not to the recipe you happen to be
      // looking at (spec §5.2) — and going home is a route swap, which takes
      // the shell and the bar it carries with it. So every screen that can be
      // the whole of what you are looking at carries one: the shell, the recipe
      // you opened from it, and this. It renders nothing when nothing is on.
      bottomNavigationBar: const CookTimerBar(),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: maxContentWidth),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                gutter,
                HearthSpacing.xl,
                gutter,
                HearthSpacing.xxl,
              ),
              children: <Widget>[
                const _Masthead(),
                const SizedBox(height: HearthSpacing.xl),
                // The first built room leads. Registry order already means
                // "what is built first, then what is coming", so which room
                // that is stays a fact about the registry rather than a
                // name written into this screen.
                //
                // Guarded, because `builtSections` is a runtime filter over
                // editable data and the type system does not promise it
                // anything: a registry of nothing but planned rooms is one
                // line away, and `.first` on the app's root screen would
                // throw before its first frame. The loop this replaced
                // degraded to a masthead and a footer, and so does this.
                if (builtSections.isNotEmpty) ...<Widget>[
                  _SectionHero(section: builtSections.first),
                  const SizedBox(height: HearthSpacing.xl),
                ],
                // The furnished rooms only. Board A1 draws House as the
                // one row under the hero and names Fitness and Health in
                // the footer, and the handoff authorises that: a walkable
                // placeholder given the same row as a room you use every
                // day says they are the same kind of thing. Neither
                // becomes unreachable — the footer names are the way in.
                for (final BuiltSection section
                    in builtSections
                        .skip(1)
                        .where((BuiltSection s) => s.isFurnished))
                  _SectionRow(section: section),
                const SizedBox(height: HearthSpacing.xl),
                const _ComingLater(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The app's own name, and the way to its settings.
///
/// Settings live here because they belong to the app rather than to any one
/// room. The recipe library keeps its own way in as well: that is the only
/// route to settings from inside a section, and taking it away would mean
/// leaving the section to change the theme.
class _Masthead extends StatelessWidget {
  const _Masthead();

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    // The strapline under the wordmark is gone. It said what the app is for
    // directly above a hero that says what the first room is for, and two
    // sentences of orientation in a column is one more than anybody reads.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Expanded(
              child: Semantics(
                header: true,
                container: true,
                // The app's own name, at the size board A1 draws it:
                // 44 logical pixels of cap height on a 390pt phone,
                // which is a 62pt face. It was 29 — the same size as a
                // recipe's title, on the one screen where the name is
                // the subject.
                child: Text('Hearth', style: context.text.masthead),
              ),
            ),
            const SizedBox(width: HearthSpacing.sm),
            IconButton(
              icon: const Icon(Icons.settings_outlined),
              tooltip: 'Settings',
              onPressed: () => context.push('/settings'),
            ),
          ],
        ),
        const SizedBox(height: HearthSpacing.sm),
        Divider(height: 1, thickness: 1, color: colors.outlineStrong),
      ],
    );
  }
}

/// The room that leads, and the one thing it offers from the front door.
///
/// Its name in the serif at the size the templates draw it, what is in it,
/// a primary action if the registry gave it one, and the way in under that.
///
/// The way in is the link, not the whole block. A hero whose every pixel is
/// a button swallows the button inside it: the only thing on this screen
/// that should be bigger than "open the room" is "log a meal", and nesting
/// one tap target inside another is how a press lands on the wrong one.
class _SectionHero extends ConsumerWidget {
  const _SectionHero({required this.section});

  final BuiltSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final HearthColors colors = context.colors;
    void enter() => context.go(
      // Back where you were in it, not to its first tab (U08).
      ref.read(lastDestinationProvider.notifier).pathFor(section),
    );

    // Dropped at accessibility text sizes. It is decoration, and
    // decoration is the first thing to give up the screen when the words
    // need it: at three times the text a 150pt drawing above a 102pt
    // heading puts the button that logs a meal off the bottom of a phone.
    final bool drawn =
        (section.artwork != null || section.sketch != null) &&
        A11y.scaleOf(context) <= A11y.reflowThreshold;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (drawn) ...<Widget>[
          // Most of the column, not a 150pt square in the middle of it.
          // On board A1 the pot and its sprig run about four-fifths of
          // the panel's width and are the first thing the screen is;
          // at 150 it was a stamp with a lot of paper round it, and the
          // handoff says so in as many words.
          //
          // Capped, so a desktop window does not turn a line drawing
          // into a mural: past the launcher column's width it has
          // stopped being a welcome and started being wallpaper.
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final double size = (constraints.maxWidth * 0.82).clamp(
                150.0,
                340.0,
              );
              return Center(
                child: section.artwork != null
                    // The painted mark where the room has one. By width
                    // alone: the pot is wider than it is tall and its
                    // sprig runs out to the right, so forcing it into a
                    // square would letterbox it and shrink the pot.
                    ? HearthMark(asset: section.artwork!, width: size)
                    : HearthSketch(
                        svg: section.sketch,
                        size: size,
                        // A shade lighter than the words under it: the
                        // drawing is the welcome and the heading is the
                        // information, and a line drawing at full text
                        // weight competes with its own title.
                        color: colors.textMuted,
                      ),
              );
            },
          ),
          const SizedBox(height: HearthSpacing.lg),
        ],
        // A heading, not merely heading-sized. The masthead above marks
        // itself as one, so without this a screen reader navigating by
        // headings finds the app's name and nothing for the room filling
        // most of the screen (spec §6.3).
        Semantics(
          header: true,
          // A page heading. On A1 "Nutrition" is the second-largest
          // thing on the screen, under the wordmark and over
          // everything else; `recipeTitle` is for a recipe's name.
          child: ScreenTitle(section.label),
        ),
        const SizedBox(height: HearthSpacing.xs),
        Text(
          section.blurb,
          style: context.text.body.copyWith(color: colors.textSecondary),
        ),
        if (section.primaryAction case final SectionAction action) ...<Widget>[
          const SizedBox(height: HearthSpacing.lg),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              // Sized for a kitchen rather than to the 48pt floor, like the
              // day screen's: it is the same action and the same hands
              // (spec §5.6, §6.3).
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(HearthTouch.kitchenTarget),
              ),
              onPressed: () => action.onTap(context),
              icon: Icon(action.icon),
              label: Text(action.label, style: context.text.label),
            ),
          ),
        ],
        const SizedBox(height: HearthSpacing.sm),
        // No hand-written semantics over this one. It used to carry
        // [AppSection.semanticLabel] with the button's own label excluded,
        // which left a control reading "Open Nutrition" answering to
        // "Nutrition. Recipes, meal plans, shopping lists, and nutrition
        // logs." — so saying the words on it did nothing, which is what
        // WCAG 2.5.3 is about. The button's own label is the right one,
        // and the room's name and sentence are read as themselves above.
        // Centred under the button rather than tucked against the left
        // margin: on A1 it is the quiet second option below a
        // full-width primary, and the two read as a pair.
        Align(
          child: TextButton.icon(
            onPressed: enter,
            // The arrow after the words, which is the direction it goes.
            iconAlignment: IconAlignment.end,
            icon: const Icon(Icons.arrow_forward, size: 18),
            label: Text(section.openLabel),
          ),
        ),
      ],
    );
  }
}

/// One of the other rooms, and the way into it.
///
/// A row rather than a card. The cards were all the same size, which said
/// the rooms were of the same importance — and on the one screen whose job
/// is to point at the room you want, that is the wrong thing to say.
class _SectionRow extends ConsumerWidget {
  const _SectionRow({required this.section});

  /// Built, because the row's whole job is to be the way in. A room that is
  /// only named has no `path` to offer, and the type says so.
  final BuiltSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final HearthColors colors = context.colors;
    void enter() => context.go(
      // Back where you were in it, not to its first tab (U08).
      ref.read(lastDestinationProvider.notifier).pathFor(section),
    );

    return Semantics(
      button: true,
      label: section.semanticLabel,
      onTap: enter,
      container: true,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Divider(height: 1, thickness: 1, color: colors.outline),
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: enter,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: HearthSpacing.md),
                child: Row(
                  children: <Widget>[
                    // A drawing where the room has one, the glyph where it
                    // has not: the rooms will not all be drawn on the same
                    // day, and a row with a gap in it where the others have
                    // a mark reads as a row that failed to load.
                    //
                    // Muted, not accent, either way. The hero above already
                    // spends the accent twice — the button and the link —
                    // and a tinted icon on every row after it is the
                    // 60/30/10 leak §6.1 is about.
                    if (section.sketch case final String sketch)
                      HearthSketch(
                        svg: sketch,
                        size: 32,
                        color: colors.textSecondary,
                      )
                    else
                      Icon(section.icon, size: 28, color: colors.textSecondary),
                    const SizedBox(width: HearthSpacing.lg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            section.label,
                            style: context.text.sectionHeader,
                          ),
                          const SizedBox(height: HearthSpacing.xxs),
                          Text(
                            section.blurb,
                            style: context.text.metadata.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: HearthSpacing.sm),
                    Icon(Icons.chevron_right, color: colors.textMuted),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What the house does not have yet.
///
/// A sentence, not a control: nothing here can be tapped, so nothing here can
/// disappoint. Its words come from the registry, so furnishing Fitness takes
/// it out of this line with no copy to rewrite — and when the last one is
/// furnished the line stops rendering entirely.
///
/// It reads [AppSection.isFurnished] rather than `unbuiltSections`, which is
/// the narrower question of whether a room has tabs at all. Since spec §11
/// every room has tabs, so `unbuiltSections` is empty and this line had
/// stopped rendering while three of the four cards above it still opened on
/// "Not built yet." — four identical doors and no way to tell which rooms are
/// empty, which is precisely what this line exists to prevent.
class _ComingLater extends ConsumerWidget {
  const _ComingLater();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<AppSection> later = appSections
        .where((AppSection s) => !s.isFurnished)
        .toList(growable: false);
    if (later.isEmpty) return const SizedBox.shrink();

    final HearthColors colors = context.colors;
    // A proper list, because the middot has taken over the job the old
    // colon was doing. The names used to be joined by commas alone to stop
    // "Fitness and Health" reading as the sentence continuing — after a
    // separator there is no sentence left to continue.
    //
    // The names are the way in now. They used to be a sentence under
    // three rows that each led somewhere; the rows are gone, and a
    // footer that only names a room nobody can reach would have taken
    // the room away rather than moved it.
    // Upright, although the templates draw it in italic. Hearth bundles
    // one roman face per family and no italic, so `FontStyle.italic` here
    // is a synthesised slant — and at twelve points in the muted tone it
    // is thin enough that the §6.3 contrast guideline cannot find a glyph
    // pixel anywhere near the text colour: it measured the darkest thing
    // in the line at 1.64:1 against the page, on CI's fonts, while
    // passing on a Mac's. The middot and the muted tone already say
    // "aside"; a faux italic was only ever going to say it worse.
    final TextStyle aside = context.text.metadata.copyWith(
      color: colors.textMuted,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: HearthSpacing.xs),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text('In development · ', style: aside),
          for (int i = 0; i < later.length; i++) ...<Widget>[
            if (i > 0)
              Text(i == later.length - 1 ? ' and ' : ', ', style: aside),
            _ComingLaterLink(section: later[i]),
          ],
        ],
      ),
    );
  }
}

/// One unfurnished room's name, in the footer, as the way into it.
class _ComingLaterLink extends ConsumerWidget {
  const _ComingLaterLink({required this.section});

  final AppSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final HearthColors colors = context.colors;
    if (section is! BuiltSection) {
      return Text(
        section.label,
        style: context.text.metadata.copyWith(color: colors.textMuted),
      );
    }
    final BuiltSection built = section as BuiltSection;
    void enter() =>
        context.go(ref.read(lastDestinationProvider.notifier).pathFor(built));
    return Semantics(
      button: true,
      // Says where it goes and what it is. The word alone is a room's
      // name in the middle of a sentence about development, and
      // "Fitness" announced on its own says neither (spec §6.3). It
      // still begins with the word printed on it, which is what WCAG
      // 2.5.3 asks so that saying what it says presses it.
      label: '${built.label}. In development.',
      excludeSemantics: true,
      onTap: enter,
      child: TextButton(
        onPressed: enter,
        style: TextButton.styleFrom(
          // Android's 48, not iOS's 44: this screen is swept against
          // both guidelines and everything else on it already clears the
          // higher one. A floor on the width as well, because "Health"
          // at twelve points is narrower than a fingertip.
          minimumSize: const Size(
            HearthTouch.androidTarget,
            HearthTouch.androidTarget,
          ),
          padding: const EdgeInsets.symmetric(horizontal: HearthSpacing.xs),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(
          section.label,
          // Underlined, not merely coloured: in a muted line of text,
          // colour alone is the only thing marking it as a way in, and
          // colour alone is never the meaning (spec §6.3).
          style: context.text.metadata.copyWith(
            color: colors.accent,
            decoration: TextDecoration.underline,
            decorationColor: colors.accent,
          ),
        ),
      ),
    );
  }
}
