import 'package:flutter/material.dart';

/// Hearth's colour tokens (spec §6.1).
///
/// Palette discipline is 60/30/10 with two to four colours total: one surface
/// family, one neutral text family, one accent. Everything here is a member of
/// one of those three families or a shade of them — resist adding a fifth hue.
///
/// **Macro states do now carry a green and a red, and the exception is
/// deliberate.** They were both terracotta to begin with — #A8480F against
/// #8A3A0B, which is the same colour to most eyes, and in dark mode the
/// "over" shade was actually the *lighter* of the two. The icon and the label
/// were doing the entire job while the palette pretended to help.
///
/// So [goodAccent] and [overAccent] are a real pair now, chosen as a herb
/// green and a brick red rather than a traffic light: this is a kitchen, not a
/// dashboard, and Hearth is defined against the calorie cop. That is a fifth
/// hue and a sixth; nothing else gets one.
///
/// Colour still never carries meaning alone (spec §6.3), and here that is not
/// a formality. Simulated for deuteranopia the two collapse to nearly the same
/// khaki — about 1.2:1 apart — so the check, the arrow, and the words beside
/// them are the signal, and the colour is what makes it quick.
@immutable
class HearthColors extends ThemeExtension<HearthColors> {
  const HearthColors({
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceSunken,
    required this.outline,
    required this.outlineStrong,
    required this.selectedSurface,
    required this.highlightSurface,
    required this.segmentSelected,
    required this.navSelected,
    required this.sidebarSelected,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.accentPressed,
    required this.onAccent,
    required this.goodAccent,
    required this.overAccent,
    required this.progressTrack,
    required this.error,
    required this.onError,
  });

  /// Light: warm paper cream, cocoa text, terracotta accent.
  ///
  /// The first version of this palette was cream only on paper. Its ground was
  /// `#FBF7F0` — 1.07:1 against pure white, which is to say indistinguishable
  /// from it — cards were `#FFFDF8` at 1.02:1, and `surfaceElevated` was
  /// literally `#FFFFFF`. A screen of cards on a ground was therefore three
  /// shades of white separated by 1.05:1, and it read exactly as the clinical
  /// white §6.1 defines Hearth against.
  ///
  /// The surfaces below are cream you can actually see: the ground is 1.28:1
  /// against white, no channel reaches 255 anywhere in the light theme, and
  /// the red-to-blue spread that carries the warmth is 28 on the ground rather
  /// than 11. Cards sit 1.12:1 above the ground instead of 1.05:1, so a card
  /// still reads as a card once the ground stops being white.
  ///
  /// [surfaceElevated] is the one to watch: it is the palest thing here, it
  /// paints the small floating buttons on the library screens, and the first
  /// attempt at this fix left it at 1.06:1 from white — still white to the
  /// eye, on the very screen the complaint was about. The whole ramp had to
  /// drop a step to leave it somewhere to be.
  ///
  /// Warming a ground costs contrast against dark text, so three tokens moved
  /// with it: [outlineStrong] darkened to hold 3:1 as a focus ring on the
  /// (now deeper) field fill, and [accent] and [textMuted] darkened to clear
  /// full AA on every one of the four surfaces rather than only on the pale
  /// three. No hue was added and none was dropped.
  ///
  /// **Re-measured from the November acceptance targets (28 Nov 2026).**
  /// The old ramp put the page at its darkest tone and lifted cards off
  /// it; the boards do the opposite. The page is the palest, warmest cream
  /// in the picture, a sheet sits a shade brighter still, and the tans are
  /// what sink — a sidebar, a chosen segment, a field. `#ECE2D0`, the page
  /// until now, is close to the desktop sidebar on board B, which is where
  /// it has gone. Every number below is the median of a flat patch of the
  /// supplied PNG; `test/render/reference_measure_test.dart` holds them
  /// against those pixels so they cannot drift back.
  factory HearthColors.light() => const HearthColors(
    background: Color(0xFFFAF1E5),
    surface: Color(0xFFFCF5EA),
    // The same cream as [surface], and that is the measurement, not an
    // oversight. The boards draw one raised paper: a sheet, a card and a
    // menu are all #FCF5EA, and what separates a menu from the card under
    // it is its shadow and its edge, not a fourth tone. A paler step
    // invented to keep the ramp four deep came out 1.05:1 from pure
    // white, which is the "light mode is just white" complaint this whole
    // ramp exists to answer.
    surfaceElevated: Color(0xFFFCF5EA),
    surfaceSunken: Color(0xFFF0DEC9),
    selectedSurface: Color(0xFFF8E5D5),
    highlightSurface: Color(0xFFFCECD4),
    segmentSelected: Color(0xFFECD3AB),
    navSelected: Color(0xFFFBE5C3),
    sidebarSelected: Color(0xFFE5B193),
    outline: Color(0xFFDFCDB2),
    outlineStrong: Color(0xFF83715A),
    textPrimary: Color(0xFF2A211A),
    textSecondary: Color(0xFF574538),
    textMuted: Color(0xFF6B5849),
    accent: Color(0xFF933D0E),
    accentPressed: Color(0xFF7C3305),
    onAccent: Color(0xFFFBF5EA),
    goodAccent: Color(0xFF3F5F2E),
    overAccent: Color(0xFFA81F2B),
    progressTrack: Color(0xFFDDCEB2),
    error: Color(0xFF8A2A17),
    onError: Color(0xFFFBF5EA),
  );

  /// Dark: near-black ground, brightened cream text, lifted accent.
  ///
  /// Deliberately *not* a simple inversion of the light palette. A warm
  /// dark-brown ground with cream text turns muddy in poor kitchen light and
  /// struggles to clear WCAG AA, so the ground drops close to black and keeps
  /// only a trace of warmth. Legibility at arm's length wins over cosiness
  /// here (spec §6.1's kitchen-first rule beating its palette preference).
  factory HearthColors.dark() => const HearthColors(
    background: Color(0xFF141110),
    surface: Color(0xFF1C1815),
    surfaceElevated: Color(0xFF241F1B),
    surfaceSunken: Color(0xFF0F0D0C),
    // The three new roles, adapted rather than sampled: the pictures
    // specify a light appearance, and a cream band on near-black would be
    // the brightest thing in a dark kitchen. Each is the dark ground
    // lifted by about the same step its light counterpart is sunk.
    selectedSurface: Color(0xFF33231B),
    highlightSurface: Color(0xFF2B2119),
    segmentSelected: Color(0xFF3A3028),
    navSelected: Color(0xFF332920),
    sidebarSelected: Color(0xFF3A2A20),
    outline: Color(0xFF3A322B),
    outlineStrong: Color(0xFF7A6B5C),
    textPrimary: Color(0xFFF6EFE4),
    textSecondary: Color(0xFFCDBEAB),
    textMuted: Color(0xFFA89685),
    accent: Color(0xFFEE9B63),
    accentPressed: Color(0xFFF3B183),
    onAccent: Color(0xFF241109),
    goodAccent: Color(0xFF8FB86A),
    overAccent: Color(0xFFFF7A7A),
    progressTrack: Color(0xFF322A24),
    error: Color(0xFFF2A08F),
    onError: Color(0xFF241109),
  );

  /// Ink: the one surface that is dark in both themes.
  ///
  /// The day's summary is the loudest thing on the logging screen and the
  /// November 2026 templates draw it as a cocoa card with cream on it —
  /// inverted against the paper in light mode, lifted above the near-black in
  /// dark mode. It is a *surface*, not a theme, so it is a whole
  /// [HearthColors] rather than two more tokens bolted onto the other two:
  /// everything drawn inside it — the rings, the minor bars, a text button,
  /// a progress bar — already reads its colours from the ambient extension,
  /// and handing that subtree a different one is the only way to recolour all
  /// of them without an `onInk` flag threaded through widgets that are also
  /// used on paper.
  ///
  /// **One palette, not one per theme, and that is deliberate.** Against the
  /// light ground it reads 10.9:1, which is the inversion the template is
  /// about; against the dark ground it reads 1.34:1 lighter, which is a
  /// lifted card and is what a hero should be when everything around it has
  /// dimmed. Two palettes would be two things to keep in contrast, to look at
  /// and to break, for a difference nobody asked for.
  ///
  /// It is a full ramp rather than a single fill because the things drawn on
  /// it have grounds of their own, and `contrast_test.dart` runs this through
  /// every assertion it runs the other two through — so a tone darkened here
  /// fails there rather than in a kitchen. The tightest pair is the accent as
  /// link text on [surfaceElevated], at 5.2:1.
  ///
  /// No new hue: the text is the cream already in the palette, and the accent
  /// is the dark theme's lifted amber, because terracotta on cocoa is not a
  /// colour anybody can read.
  factory HearthColors.ink() => const HearthColors(
    // Measured off A2's summary card: a redder, deeper cocoa than the
    // brown this was, which read as a dark grey beside the paper.
    background: Color(0xFF352217),
    surface: Color(0xFF3F2B1F),
    surfaceElevated: Color(0xFF473225),
    surfaceSunken: Color(0xFF281910),
    selectedSurface: Color(0xFF4A3425),
    highlightSurface: Color(0xFF422D20),
    segmentSelected: Color(0xFF4A3425),
    navSelected: Color(0xFF503A28),
    sidebarSelected: Color(0xFF5A4030),
    outline: Color(0xFF5C4535),
    outlineStrong: Color(0xFFA2907E),
    textPrimary: Color(0xFFF6EFE1),
    textSecondary: Color(0xFFDCCDBA),
    textMuted: Color(0xFFBCAA97),
    accent: Color(0xFFEE9B63),
    accentPressed: Color(0xFFF3B183),
    onAccent: Color(0xFF241109),
    goodAccent: Color(0xFF8FB86A),
    overAccent: Color(0xFFFF7A7A),
    progressTrack: Color(0xFF5A4C40),
    error: Color(0xFFF2A08F),
    onError: Color(0xFF241109),
  );

  /// The page ground.
  final Color background;

  /// Cards, sheets, list rows.
  final Color surface;

  /// Raised surfaces: dialogs, menus.
  final Color surfaceElevated;

  /// Recessed surfaces: input fields, inactive tabs.
  final Color surfaceSunken;

  /// A row the pane is showing — the desktop library's chosen recipe.
  ///
  /// Clay-tinted rather than merely darker, because it is the one surface
  /// in the app that means "this is the thing you are looking at" and the
  /// accent bar down its edge should look like it belongs to the fill.
  final Color selectedSurface;

  /// Today, in a list of days.
  ///
  /// Quieter and yellower than [selectedSurface]: nobody chose today, it
  /// simply is today, and a band as loud as a selection would read as one.
  final Color highlightSurface;

  /// The chosen half of a segmented control — Meals over Nutrition,
  /// Remaining over All.
  ///
  /// A tan, not the accent. Filled clay is reserved for the actions that
  /// are actually filled in the panels; a segment is a position, not a
  /// thing to press next.
  final Color segmentSelected;

  /// The destination you are in, in the tab bar.
  ///
  /// Measured off board C2, where it fills a rounded rect around the icon
  /// *and* its label rather than hugging the icon the way Material's own
  /// indicator does. Warmer and deeper than [highlightSurface]: today is a
  /// fact about a row, and this is where you are standing.
  ///
  /// Board B gives the desktop sidebar the same shape a step deeper again,
  /// `#E5B092`, because the sidebar's own ground is the sunken tan rather
  /// than paper. That one is not shipped and the sidebar still marks its
  /// row with [surfaceSunken].
  final Color navSelected;

  /// The room you are in, in the desktop sidebar.
  ///
  /// The same mark as [navSelected] one step deeper, because the sidebar's
  /// own ground is [surfaceSunken] rather than paper and a tab bar's amber
  /// would barely lift off it. Measured off board B's selected row.
  ///
  /// Carries dark text and a dark icon, not the accent: the accent on this
  /// is 3.7:1, which is under AA, and the board draws both dark anyway.
  final Color sidebarSelected;

  /// Hairline dividers and card borders.
  final Color outline;

  /// Borders that need to be seen: focused fields, selected chips.
  final Color outlineStrong;

  /// Body copy, recipe titles, macro numbers.
  final Color textPrimary;

  /// Supporting copy that must still clear AA.
  final Color textSecondary;

  /// Metadata and hints. Large or bold use only — see the contrast test.
  final Color textMuted;

  /// The single accent: actions, progress fill, selection.
  final Color accent;

  final Color accentPressed;

  /// Text and icons drawn on [accent].
  final Color onAccent;

  /// A macro sitting where you want it (spec §5.6's `MacroTone.good`).
  ///
  /// The one hue outside the warm family, and it earns the exception: the
  /// palette is built on a single accent, so "normal" and "good" had nothing
  /// to tell them apart. A herb green rather than a signalling green — this
  /// is a kitchen, not a dashboard.
  ///
  /// **Never the only thing saying it** (§6.3). Simulated for deuteranopia,
  /// this and [overAccent] collapse to almost the same khaki — about 1.2:1
  /// apart — so the check, the arrow and the words beside them are not
  /// decoration around the colour, they are the signal, and the colour is the
  /// decoration.
  final Color goodAccent;

  /// Reinforces an over-target macro state. Never the only signal.
  final Color overAccent;

  /// The unfilled part of a progress bar.
  final Color progressTrack;

  /// Validation failures. A deep brick in light, a lifted coral in dark — both
  /// inside the warm family rather than a fifth hue. As everywhere else, the
  /// message carries the meaning; this only reinforces it (spec §6.3).
  final Color error;

  /// Text and icons drawn on [error].
  final Color onError;

  @override
  HearthColors copyWith({
    Color? background,
    Color? surface,
    Color? surfaceElevated,
    Color? surfaceSunken,
    Color? outline,
    Color? outlineStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? selectedSurface,
    Color? highlightSurface,
    Color? segmentSelected,
    Color? navSelected,
    Color? sidebarSelected,
    Color? textMuted,
    Color? accent,
    Color? accentPressed,
    Color? onAccent,
    Color? goodAccent,
    Color? overAccent,
    Color? progressTrack,
    Color? error,
    Color? onError,
  }) => HearthColors(
    background: background ?? this.background,
    surface: surface ?? this.surface,
    surfaceElevated: surfaceElevated ?? this.surfaceElevated,
    surfaceSunken: surfaceSunken ?? this.surfaceSunken,
    outline: outline ?? this.outline,
    outlineStrong: outlineStrong ?? this.outlineStrong,
    textPrimary: textPrimary ?? this.textPrimary,
    textSecondary: textSecondary ?? this.textSecondary,
    selectedSurface: selectedSurface ?? this.selectedSurface,
    highlightSurface: highlightSurface ?? this.highlightSurface,
    segmentSelected: segmentSelected ?? this.segmentSelected,
    navSelected: navSelected ?? this.navSelected,
    sidebarSelected: sidebarSelected ?? this.sidebarSelected,
    textMuted: textMuted ?? this.textMuted,
    accent: accent ?? this.accent,
    accentPressed: accentPressed ?? this.accentPressed,
    onAccent: onAccent ?? this.onAccent,
    goodAccent: goodAccent ?? this.goodAccent,
    overAccent: overAccent ?? this.overAccent,
    progressTrack: progressTrack ?? this.progressTrack,
    error: error ?? this.error,
    onError: onError ?? this.onError,
  );

  @override
  HearthColors lerp(ThemeExtension<HearthColors>? other, double t) {
    if (other is! HearthColors) return this;
    return HearthColors(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      surfaceSunken: Color.lerp(surfaceSunken, other.surfaceSunken, t)!,
      outline: Color.lerp(outline, other.outline, t)!,
      outlineStrong: Color.lerp(outlineStrong, other.outlineStrong, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      selectedSurface: Color.lerp(selectedSurface, other.selectedSurface, t)!,
      highlightSurface: Color.lerp(
        highlightSurface,
        other.highlightSurface,
        t,
      )!,
      segmentSelected: Color.lerp(segmentSelected, other.segmentSelected, t)!,
      navSelected: Color.lerp(navSelected, other.navSelected, t)!,
      sidebarSelected: Color.lerp(sidebarSelected, other.sidebarSelected, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentPressed: Color.lerp(accentPressed, other.accentPressed, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      goodAccent: Color.lerp(goodAccent, other.goodAccent, t)!,
      overAccent: Color.lerp(overAccent, other.overAccent, t)!,
      progressTrack: Color.lerp(progressTrack, other.progressTrack, t)!,
      error: Color.lerp(error, other.error, t)!,
      onError: Color.lerp(onError, other.onError, t)!,
    );
  }
}

/// WCAG contrast helpers, used by the theme tests and by any widget that has
/// to choose a foreground at runtime.
abstract final class Contrast {
  /// WCAG 2.1 contrast ratio between two opaque colours, 1.0 to 21.0.
  static double ratio(Color foreground, Color background) {
    final double a = foreground.computeLuminance();
    final double b = background.computeLuminance();
    final double lighter = a > b ? a : b;
    final double darker = a > b ? b : a;
    return (lighter + 0.05) / (darker + 0.05);
  }

  /// AA for body text.
  static bool meetsAA(Color foreground, Color background) =>
      ratio(foreground, background) >= 4.5;

  /// AA for large text (18pt+, or 14pt+ bold) and for UI component boundaries.
  static bool meetsAALarge(Color foreground, Color background) =>
      ratio(foreground, background) >= 3.0;
}
