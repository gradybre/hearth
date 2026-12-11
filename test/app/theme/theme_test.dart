import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/theme/hearth_colors.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/app/theme/hearth_typography.dart';

double _widthOf(TextStyle style, String text) {
  final TextPainter painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  final double width = painter.width;
  painter.dispose();
  return width;
}

void main() {
  group('theme construction', () {
    test('both themes carry the Hearth token extensions', () {
      for (final ThemeData theme in <ThemeData>[
        HearthTheme.light(),
        HearthTheme.dark(),
      ]) {
        expect(theme.extension<HearthColors>(), isNotNull);
        expect(theme.extension<HearthTextStyles>(), isNotNull);
      }
    });

    test('brightness and ground match the palette', () {
      final ThemeData light = HearthTheme.light();
      expect(light.brightness, Brightness.light);
      expect(light.scaffoldBackgroundColor, HearthColors.light().background);

      final ThemeData dark = HearthTheme.dark();
      expect(dark.brightness, Brightness.dark);
      expect(dark.scaffoldBackgroundColor, HearthColors.dark().background);
    });

    test('no Material surface role falls back to the card colour', () {
      // Unnamed `surfaceContainer*` roles all resolve to `surface`, which is
      // how dialogs, sheets, menus and the nav bar ended up sharing one
      // near-white. Naming them is the fix; this is the guard.
      for (final ThemeData theme in <ThemeData>[
        HearthTheme.light(),
        HearthTheme.dark(),
      ]) {
        final HearthColors c = theme.extension<HearthColors>()!;
        final ColorScheme s = theme.colorScheme;
        expect(
          <Color>{
            s.surfaceContainerLowest,
            s.surfaceContainerLow,
            s.surfaceContainer,
            s.surfaceContainerHigh,
            s.surfaceContainerHighest,
          }.length,
          greaterThan(2),
          reason: 'the container ramp has collapsed onto one colour',
        );
        expect(s.surfaceDim, c.surfaceSunken);
        expect(s.surfaceBright, c.surfaceElevated);
      }
    });

    test('elevation is never dyed with the accent', () {
      // `surfaceTint` falls back to `primary`, which puts a terracotta wash on
      // every elevated Material and on any app bar with content scrolled under
      // it — a 60/30/10 leak nobody asked for.
      for (final ThemeData theme in <ThemeData>[
        HearthTheme.light(),
        HearthTheme.dark(),
      ]) {
        expect(theme.colorScheme.surfaceTint, Colors.transparent);
        expect(theme.appBarTheme.surfaceTintColor, Colors.transparent);
        expect(theme.appBarTheme.scrolledUnderElevation, 0);
      }
    });

    test('the chrome that has no colour of its own gets Hearth tokens', () {
      for (final ThemeData theme in <ThemeData>[
        HearthTheme.light(),
        HearthTheme.dark(),
      ]) {
        final HearthColors c = theme.extension<HearthColors>()!;
        expect(theme.appBarTheme.backgroundColor, c.surface);
        expect(theme.dialogTheme.backgroundColor, c.surfaceElevated);
        expect(theme.bottomSheetTheme.modalBackgroundColor, c.surfaceElevated);
        expect(theme.popupMenuTheme.color, c.surfaceElevated);
        expect(theme.navigationBarTheme.backgroundColor, c.surface);
        expect(theme.navigationBarTheme.indicatorColor, c.surfaceSunken);
        expect(theme.navigationRailTheme.backgroundColor, c.surface);
      }
    });

    test('a chosen segment is the board tan, never filled clay', () {
      // The bug this holds: Material 3 paints a selected segment with
      // `colorScheme.secondaryContainer`, this scheme never set it, and an
      // unset `secondaryContainer` falls back to `secondary` — the accent.
      // So every segmented control in the app drew a filled terracotta
      // pill where C2 and C3 draw `#ECD3AB`, and nothing failed, because
      // the measurement test holds the *token* and the contrast sweep is
      // satisfied by reversed-out white on terracotta.
      //
      // Asserted against `segmentSelected` and separately against the
      // accent, so collapsing the two tokens later cannot make this pass
      // by accident.
      for (final ThemeData theme in <ThemeData>[
        HearthTheme.light(),
        HearthTheme.dark(),
      ]) {
        final HearthColors c = theme.extension<HearthColors>()!;
        final ButtonStyle? style = theme.segmentedButtonTheme.style;
        final Color? chosen = style?.backgroundColor?.resolve(<WidgetState>{
          WidgetState.selected,
        });
        final Color? rest = style?.backgroundColor?.resolve(
          const <WidgetState>{},
        );
        expect(
          chosen,
          c.segmentSelected,
          reason: 'a chosen segment must be the tan measured off board C2',
        );
        expect(
          chosen,
          isNot(c.accent),
          reason: 'filled clay is reserved for actions, not for a position',
        );
        expect(
          rest,
          c.surface,
          reason: "C2 draws the unchosen half as the sheet's own cream",
        );
        expect(
          style?.foregroundColor?.resolve(<WidgetState>{WidgetState.selected}),
          c.textPrimary,
          reason: 'the chosen label is ordinary dark text on the tan',
        );
      }
    });

    test('the status bar is told which way round it is', () {
      expect(
        HearthTheme.light().appBarTheme.systemOverlayStyle,
        SystemUiOverlayStyle.dark,
      );
      expect(
        HearthTheme.dark().appBarTheme.systemOverlayStyle,
        SystemUiOverlayStyle.light,
      );
    });

    test(
      'body text inherits the primary text colour, not Material default',
      () {
        final ThemeData light = HearthTheme.light();
        expect(
          light.textTheme.bodyMedium!.color,
          HearthColors.light().textPrimary,
        );
      },
    );
  });

  group('typography tokens', () {
    test('titles are the serif, body and data are the sans', () {
      final HearthTextStyles t = HearthTextStyles.of(isDark: false);
      expect(t.recipeTitle.fontFamily, HearthTypography.serif);
      expect(t.sectionHeader.fontFamily, HearthTypography.serif);
      expect(t.body.fontFamily, HearthTypography.sans);
      expect(t.ingredient.fontFamily, HearthTypography.sans);
      expect(t.macroReadout.fontFamily, HearthTypography.sans);
      expect(t.metadata.fontFamily, HearthTypography.sans);
    });

    test('every numeric style uses tabular figures', () {
      // Macro columns must align, and a live readout must not jitter as its
      // digits change (spec §5.6).
      final HearthTextStyles t = HearthTextStyles.of(isDark: false);
      for (final MapEntry<String, TextStyle> style in <String, TextStyle>{
        'ingredient': t.ingredient,
        'macroReadout': t.macroReadout,
        'metadata': t.metadata,
      }.entries) {
        expect(
          style.value.fontFeatures,
          contains(const FontFeature.tabularFigures()),
          reason: '${style.key} carries numbers and must be tabular',
        );
      }
    });

    test('tabular figures actually hold digit widths equal', () {
      final TextStyle style = HearthTypography.macroReadout();
      // '1' is the narrowest digit in most proportional fonts; if the feature
      // were not applied, these would differ.
      expect(_widthOf(style, '1111'), closeTo(_widthOf(style, '8888'), 0.01));
    });

    test('serif headers lighten in dark mode to stop them blooming', () {
      expect(HearthTypography.serifHeaderWeight(isDark: false), 600);
      expect(HearthTypography.serifHeaderWeight(isDark: true), 500);
      expect(
        HearthTextStyles.of(isDark: true).recipeTitle.fontWeight,
        FontWeight.w500,
      );
      expect(
        HearthTextStyles.of(isDark: false).recipeTitle.fontWeight,
        FontWeight.w600,
      );
    });

    test('the serif asks for weight and nothing Lora does not have', () {
      // This replaced a test asserting Fraunces' SOFT, WONK and opsz axes.
      // Lora has none of the three. An axis a font does not carry is not an
      // error at runtime — it is silently dropped — so leaving them would
      // have read for ever as deliberate styling that does nothing.
      final TextStyle title = HearthTypography.recipeTitle(isDark: false);
      final Map<String, double> axes = <String, double>{
        for (final FontVariation v in title.fontVariations!) v.axis: v.value,
      };
      expect(axes.keys, <String>['wght']);
      expect(axes['wght'], 600);
    });

    test('every serif weight is inside the range Lora actually has', () {
      // Lora stops at 700, where Fraunces went to 900. A token asking for 800
      // would be clamped without complaint, and the header would just look
      // like it had failed to land.
      final HearthTextStyles light = HearthTextStyles.of(isDark: false);
      final HearthTextStyles dark = HearthTextStyles.of(isDark: true);
      for (final HearthTextStyles styles in <HearthTextStyles>[light, dark]) {
        for (final TextStyle style in <TextStyle>[
          styles.masthead,
          styles.screenTitle,
          styles.screenSection,
          styles.recipeTitle,
          styles.listTitle,
          styles.heroReadout,
          styles.sectionHeader,
          styles.dialogTitle,
        ]) {
          final double weight = style.fontVariations!
              .firstWhere((FontVariation v) => v.axis == 'wght')
              .value;
          expect(
            weight,
            inInclusiveRange(
              HearthTypography.serifMinWeight,
              HearthTypography.serifMaxWeight,
            ),
            reason: 'Lora has no weight outside 400-700',
          );
        }
      }
    });

    test('the sans tracks its optical size, clamped to Inter\'s range', () {
      // The axis the serif gave up. Inter's opsz runs 14-32, so metadata at
      // 11 and the macro readout at 32.5 are the two that have to clamp
      // rather than ask for a size the font cannot draw.
      final HearthTextStyles t = HearthTextStyles.of(isDark: false);
      double opsz(TextStyle style) => style.fontVariations!
          .firstWhere((FontVariation v) => v.axis == 'opsz')
          .value;

      // Every number here is the point size of the token beside it, which is
      // the whole point of the axis: Inter is drawn for the size it is set
      // at. The sizes are Source Sans 3's old ones times 0.660/0.7275 — the
      // ratio of the two cap heights — so that the ink on the page is
      // unchanged by the swap.
      expect(opsz(t.body), 14.5);
      expect(opsz(t.ingredient), 14.5);
      expect(opsz(t.label), 14, reason: '13.5 is a hair below Inter\'s floor');
      expect(opsz(t.metadata), 14, reason: '11 is below Inter\'s floor');
      expect(opsz(t.macroReadout), 32, reason: '32.5 is above the ceiling');
    });

    test('the screen title leads, and every heading is the serif', () {
      // The November templates set the name of a screen above the name of a
      // recipe, and a recipe's name above a row in a list of them. Written
      // down because it is the one ordering the whole redesign leans on, and
      // a token nudged a point at a time will drift out of it silently.
      final HearthTextStyles t = HearthTextStyles.of(isDark: false);
      expect(t.screenTitle.fontSize!, greaterThan(t.recipeTitle.fontSize!));
      expect(t.recipeTitle.fontSize!, greaterThan(t.listTitle.fontSize!));
      expect(t.listTitle.fontSize!, greaterThan(t.sectionHeader.fontSize!));

      // Every one of them goes through the same private constructor, and
      // nothing but this says out loud that they are all the serif. The
      // optical-size half of this test went with Fraunces: Lora has no such
      // axis, and the sans carries it now instead.
      for (final MapEntry<String, TextStyle> style in <String, TextStyle>{
        'screenTitle': t.screenTitle,
        'listTitle': t.listTitle,
        'recipeTitle': t.recipeTitle,
        'sectionHeader': t.sectionHeader,
      }.entries) {
        expect(
          style.value.fontFamily,
          HearthTypography.serif,
          reason: '${style.key} should be drawn in the serif',
        );
      }
    });

    test('optical size differs between body and the macro readout', () {
      // This used to compare two serif headers. The optical-size axis moved
      // from the serif to the sans with the Lora/Inter pairing, so the pair
      // worth holding apart is now a 16pt line of prose and a 36pt number.
      double opsz(TextStyle s) => <String, double>{
        for (final FontVariation v in s.fontVariations!) v.axis: v.value,
      }['opsz']!;

      expect(
        opsz(HearthTypography.body()),
        isNot(opsz(HearthTypography.macroReadout())),
      );
    });
  });

  group('bundled fonts', () {
    test(
      'the two families really are distinct faces, not a shared fallback',
      () {
        // If the bundled fonts failed to load, both styles would fall back to
        // the same default and measure identically — which would make every
        // golden test meaningless.
        const String sample = 'Hearth recipe 12345';
        final double serif = _widthOf(
          HearthTypography.recipeTitle(isDark: false),
          sample,
        );
        final double sans = _widthOf(
          HearthTypography.body().copyWith(fontSize: 32),
          sample,
        );
        expect(serif, isNot(closeTo(sans, 0.5)));
        expect(serif, greaterThan(0));
      },
    );

    test('a planned meal is set in a real italic, not a slanted roman', () {
      // The reason four font files are bundled rather than two. If only the
      // upright face were registered, Flutter would fake the italic with a
      // skew — and a skewed roman keeps the roman's advance widths exactly,
      // so this measurement is the one thing that can tell the two apart.
      // Hearth italicises a planned meal and one aside on Home; both are set
      // in the sans.
      const String sample = 'Planned';
      final TextStyle upright = HearthTypography.metadata();
      final double roman = _widthOf(upright, sample);
      final double italic = _widthOf(
        upright.copyWith(fontStyle: FontStyle.italic),
        sample,
      );
      expect(
        italic,
        isNot(closeTo(roman, 0.01)),
        reason: 'identical advances mean the italic asset did not load',
      );

      final TextStyle title = HearthTypography.recipeTitle(isDark: false);
      expect(
        _widthOf(title.copyWith(fontStyle: FontStyle.italic), sample),
        isNot(closeTo(_widthOf(title, sample), 0.01)),
        reason: 'the serif italic is bundled too',
      );
    });
  });

  // Regression: the FilledButton style resolved only `pressed`, so a disabled
  // button painted full accent — a "Copy" button with nothing selected looked
  // exactly like one ready to fire. Colour is not the only signal (Flutter
  // marks the button disabled for a screen reader either way), but a primary
  // action that looks live and does nothing is a lie on screen.
  testWidgets('a disabled FilledButton does not paint like an enabled one', (
    WidgetTester tester,
  ) async {
    Future<Color?> background({required bool enabled}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: HearthTheme.light(),
          home: Scaffold(
            body: FilledButton(
              onPressed: enabled ? () {} : null,
              child: const Text('Copy'),
            ),
          ),
        ),
      );
      final ButtonStyle? style = tester
          .widget<FilledButton>(find.byType(FilledButton))
          .themeStyleOf(tester.element(find.byType(FilledButton)));
      return style?.backgroundColor?.resolve(<WidgetState>{
        if (!enabled) WidgetState.disabled,
      });
    }

    expect(
      await background(enabled: false),
      isNot(await background(enabled: true)),
    );
  });
}
