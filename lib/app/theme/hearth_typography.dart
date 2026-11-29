import 'package:flutter/material.dart';

/// Hearth's type tokens (spec §6.1).
///
/// A serif with character for titles, a quiet humanist sans for body and data.
/// Both are bundled variable fonts, so weight is driven by an explicit
/// [FontVariation] on the `wght` axis rather than relying on synthetic
/// weights — and Fraunces' optical-size axis is tracked to the actual size, so
/// a 32pt title and a 20pt header are drawn with the right letterforms rather
/// than one scaled copy.
///
/// Every numeric style carries [FontFeature.tabularFigures]. Macro columns
/// have to align, and a live "142 g protein left" readout must not jitter as
/// digits change.
abstract final class HearthTypography {
  static const String serif = 'Fraunces';
  static const String sans = 'SourceSans3';

  /// Fraunces' softness axis. ~50 rounds the sharp corners a little, reading
  /// like ink spread on paper — a recipe box rather than a spreadsheet.
  static const double _softness = 50;

  /// Fraunces' "wonk" axis stays at 0: the wonky letterforms are charming in a
  /// specimen and a legibility cost at arm's length in a kitchen.
  static const double _wonk = 0;

  static List<FontVariation> _serifAxes(double weight, double opticalSize) =>
      <FontVariation>[
        FontVariation('wght', weight),
        FontVariation('opsz', opticalSize),
        const FontVariation('SOFT', _softness),
        const FontVariation('WONK', _wonk),
      ];

  static List<FontVariation> _sansAxes(double weight) => <FontVariation>[
    FontVariation('wght', weight),
  ];

  /// Serif headers are drawn a step lighter in dark mode.
  ///
  /// Light text on a dark ground blooms — the same weight that reads as
  /// confident on cream reads as heavy and slightly smeared inverted.
  static double serifHeaderWeight({required bool isDark}) => isDark ? 500 : 600;

  /// One serif header at a given size, with `opsz` tracked to that size.
  ///
  /// Every serif style goes through here so the optical-size axis can never
  /// drift from the rendered size — the thing the class doc promises.
  static TextStyle _serifHeader({
    required bool isDark,
    required double size,
    required double height,
  }) => TextStyle(
    fontFamily: serif,
    fontSize: size,
    height: height,
    fontWeight: isDark ? FontWeight.w500 : FontWeight.w600,
    fontVariations: _serifAxes(serifHeaderWeight(isDark: isDark), size),
  );

  /// "Hearth", at the top of Home, and nothing else.
  ///
  /// The largest thing in the app by a long way, and the only place the
  /// app says its own name. Measured off A1: 44 logical pixels of cap
  /// height on a 390pt phone, which at Fraunces' 0.70 cap ratio is a 62pt
  /// face. A page heading is two-thirds of it.
  ///
  /// The desktop sidebar draws the same word at about 44. That is the
  /// wordmark at a smaller size rather than a separate role, so it takes
  /// this token with a size override at the one place it appears.
  static TextStyle masthead({required bool isDark}) =>
      _serifHeader(isDark: isDark, size: 62, height: 1.0);

  /// A heading that divides a screen — "Meals" on Today, "Ingredients" on
  /// a recipe.
  ///
  /// Much larger than [sectionHeader], and deliberately a different role
  /// rather than a change to it. The boards draw these at about 34pt,
  /// which is editorial: the screen is a page and these are its sections.
  /// [sectionHeader] stays at 20 for the subheads inside a form or a
  /// sheet, where 34 would be shouting — the handoff is explicit that
  /// nothing here enlarges every serif at once.
  static TextStyle screenSection({required bool isDark}) =>
      _serifHeader(isDark: isDark, size: 34, height: 1.1);

  /// The name of a screen — "Recipes" over the library, with the list of
  /// them beginning underneath.
  ///
  /// The largest thing in the app, and deliberately larger than a recipe's
  /// own name. Measured off the November templates rather than chosen: the
  /// word there runs about an eighth of the panel's height, which on a
  /// 390pt phone is a 44pt face. A recipe title at 32 under it reads as the
  /// next step down, which is what it is.
  static TextStyle screenTitle({required bool isDark}) =>
      _serifHeader(isDark: isDark, size: 45, height: 1.05);

  /// 29, measured off A3's hero rather than chosen: 27 logical pixels of
  /// cap-to-descender on a 390pt phone. It was 32, which is close enough
  /// to the 45pt page heading above it to blur the step between them.
  static TextStyle recipeTitle({required bool isDark}) =>
      _serifHeader(isDark: isDark, size: 29, height: 1.1);

  /// A name in a list of them — a recipe's row in the library.
  ///
  /// Between [sectionHeader] and [recipeTitle], because it is neither: a
  /// heading for a group of things, nor the subject of a screen. The
  /// templates draw it a shade above a section heading, and at 20 it sat
  /// too close to the line beneath it to lead the row.
  static TextStyle listTitle({required bool isDark}) =>
      _serifHeader(isDark: isDark, size: 23, height: 1.15);

  /// The one figure a screen is read for — "850 kcal left" on the day.
  ///
  /// Serif rather than [macroReadout]'s sans, because this is a headline and
  /// not a column of data: it is read once, from across a kitchen, and the
  /// templates draw it in the same face as a recipe title. Tabular figures
  /// all the same — it counts down as the day is logged, and a headline that
  /// shifts sideways on every entry is worse than a small one that does.
  ///
  /// A shade smaller than [recipeTitle]: a recipe's name is the subject of
  /// its screen, and this is the subject of one card on a screen whose
  /// subject is the meals below it.
  static TextStyle heroReadout({required bool isDark}) => _serifHeader(
    // 39, off A2's "850 kcal left": 29 logical pixels of ascender on a
    // 390pt phone. At 34 the one figure the screen exists for was
    // smaller than the word "Today" above it.
    isDark: isDark,
    size: 39,
    height: 1.05,
  ).copyWith(fontFeatures: const <FontFeature>[FontFeature.tabularFigures()]);

  static TextStyle sectionHeader({required bool isDark}) =>
      _serifHeader(isDark: isDark, size: 20, height: 1.2);

  /// The title of a confirmation dialog — "Sign out?", "Discard this recipe?".
  ///
  /// A step above [sectionHeader] and below [recipeTitle]: a dialog title is
  /// the loudest thing on screen while it is up, but it is not a recipe name.
  /// 24 is also what Material sizes `headlineSmall`, so adopting it changes
  /// the face without moving any dialog's layout.
  static TextStyle dialogTitle({required bool isDark}) =>
      _serifHeader(isDark: isDark, size: 24, height: 1.15);

  /// Directions, notes, and general prose.
  static TextStyle body() => TextStyle(
    fontFamily: sans,
    fontSize: 16,
    height: 1.5,
    fontWeight: FontWeight.w400,
    fontVariations: _sansAxes(400),
  );

  /// An ingredient line. Same size as body, but its numbers must align down
  /// the list, so it takes tabular figures.
  static TextStyle ingredient() => TextStyle(
    fontFamily: sans,
    fontSize: 16,
    height: 1.5,
    fontWeight: FontWeight.w400,
    fontVariations: _sansAxes(400),
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
  );

  /// The large macro number on the day view.
  static TextStyle macroReadout() => TextStyle(
    fontFamily: sans,
    fontSize: 36,
    height: 1.0,
    fontWeight: FontWeight.w400,
    fontVariations: _sansAxes(400),
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
  );

  /// Labels under macro numbers, timestamps, source badges.
  static TextStyle metadata() => TextStyle(
    fontFamily: sans,
    fontSize: 12,
    height: 1.4,
    fontWeight: FontWeight.w500,
    fontVariations: _sansAxes(500),
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
  );

  /// Buttons and interactive labels.
  static TextStyle label() => TextStyle(
    fontFamily: sans,
    fontSize: 15,
    height: 1.3,
    fontWeight: FontWeight.w600,
    fontVariations: _sansAxes(600),
  );

  /// A Material [TextTheme] so stock widgets inherit the same type.
  ///
  /// **Every slot is filled, deliberately.** A slot left null here does not
  /// reach a widget as null: [ThemeData] merges the platform's default
  /// typography underneath this theme, so an unset slot silently becomes
  /// Material's — in Material's font. That is how every confirmation title in
  /// the app came to be drawn in Roboto: Material 3 resolves an `AlertDialog`
  /// title from `headlineSmall`, which nothing here had ever set. It passed
  /// every colour and layout check, because only the typeface was wrong.
  ///
  /// `test/app/theme/material_type_slots_test.dart` holds the line.
  static TextTheme materialTextTheme({required bool isDark}) {
    final TextStyle bodyStyle = body();
    final TextStyle title = recipeTitle(isDark: isDark);
    return TextTheme(
      // Nothing in Hearth is set larger than a recipe title, so the display
      // ramp tops out there rather than inventing sizes above it.
      displayLarge: title,
      displayMedium: title,
      displaySmall: title,
      // `headlineLarge` is the Material 3 date picker's header.
      headlineLarge: title,
      headlineMedium: title,
      // `headlineSmall` is the AlertDialog title.
      headlineSmall: dialogTitle(isDark: isDark),
      titleLarge: sectionHeader(isDark: isDark),
      titleMedium: sectionHeader(isDark: isDark).copyWith(fontSize: 17),
      // `titleSmall` is the date picker's weekday row and mode toggle.
      titleSmall: _serifHeader(isDark: isDark, size: 14, height: 1.3),
      bodyLarge: bodyStyle,
      bodyMedium: bodyStyle,
      bodySmall: metadata().copyWith(fontSize: 13),
      labelLarge: label(),
      labelMedium: metadata(),
      labelSmall: metadata(),
    );
  }
}

/// Named type roles, reachable from any widget via `Theme.of(context)`.
@immutable
class HearthTextStyles extends ThemeExtension<HearthTextStyles> {
  const HearthTextStyles({
    required this.recipeTitle,
    required this.heroReadout,
    required this.sectionHeader,
    required this.body,
    required this.ingredient,
    required this.macroReadout,
    required this.metadata,
    required this.label,
    required this.screenTitle,
    required this.listTitle,
    required this.masthead,
    required this.screenSection,
    required this.dialogTitle,
  });

  factory HearthTextStyles.of({required bool isDark}) => HearthTextStyles(
    recipeTitle: HearthTypography.recipeTitle(isDark: isDark),
    heroReadout: HearthTypography.heroReadout(isDark: isDark),
    sectionHeader: HearthTypography.sectionHeader(isDark: isDark),
    body: HearthTypography.body(),
    ingredient: HearthTypography.ingredient(),
    macroReadout: HearthTypography.macroReadout(),
    metadata: HearthTypography.metadata(),
    label: HearthTypography.label(),
    screenTitle: HearthTypography.screenTitle(isDark: isDark),
    listTitle: HearthTypography.listTitle(isDark: isDark),
    masthead: HearthTypography.masthead(isDark: isDark),
    screenSection: HearthTypography.screenSection(isDark: isDark),
    dialogTitle: HearthTypography.dialogTitle(isDark: isDark),
  );

  final TextStyle recipeTitle;
  final TextStyle heroReadout;
  final TextStyle sectionHeader;
  final TextStyle body;
  final TextStyle ingredient;
  final TextStyle macroReadout;
  final TextStyle metadata;
  final TextStyle label;
  final TextStyle screenTitle;
  final TextStyle listTitle;
  final TextStyle masthead;
  final TextStyle screenSection;
  final TextStyle dialogTitle;

  @override
  HearthTextStyles copyWith({
    TextStyle? recipeTitle,
    TextStyle? heroReadout,
    TextStyle? sectionHeader,
    TextStyle? body,
    TextStyle? ingredient,
    TextStyle? macroReadout,
    TextStyle? metadata,
    TextStyle? label,
    TextStyle? screenTitle,
    TextStyle? listTitle,
    TextStyle? masthead,
    TextStyle? screenSection,
    TextStyle? dialogTitle,
  }) => HearthTextStyles(
    recipeTitle: recipeTitle ?? this.recipeTitle,
    heroReadout: heroReadout ?? this.heroReadout,
    sectionHeader: sectionHeader ?? this.sectionHeader,
    body: body ?? this.body,
    ingredient: ingredient ?? this.ingredient,
    macroReadout: macroReadout ?? this.macroReadout,
    metadata: metadata ?? this.metadata,
    label: label ?? this.label,
    screenTitle: screenTitle ?? this.screenTitle,
    listTitle: listTitle ?? this.listTitle,
    masthead: masthead ?? this.masthead,
    screenSection: screenSection ?? this.screenSection,
    dialogTitle: dialogTitle ?? this.dialogTitle,
  );

  @override
  HearthTextStyles lerp(ThemeExtension<HearthTextStyles>? other, double t) {
    if (other is! HearthTextStyles) return this;
    return HearthTextStyles(
      recipeTitle: TextStyle.lerp(recipeTitle, other.recipeTitle, t)!,
      heroReadout: TextStyle.lerp(heroReadout, other.heroReadout, t)!,
      sectionHeader: TextStyle.lerp(sectionHeader, other.sectionHeader, t)!,
      body: TextStyle.lerp(body, other.body, t)!,
      ingredient: TextStyle.lerp(ingredient, other.ingredient, t)!,
      macroReadout: TextStyle.lerp(macroReadout, other.macroReadout, t)!,
      metadata: TextStyle.lerp(metadata, other.metadata, t)!,
      label: TextStyle.lerp(label, other.label, t)!,
      screenTitle: TextStyle.lerp(screenTitle, other.screenTitle, t)!,
      listTitle: TextStyle.lerp(listTitle, other.listTitle, t)!,
      masthead: TextStyle.lerp(masthead, other.masthead, t)!,
      screenSection: TextStyle.lerp(screenSection, other.screenSection, t)!,
      dialogTitle: TextStyle.lerp(dialogTitle, other.dialogTitle, t)!,
    );
  }
}
