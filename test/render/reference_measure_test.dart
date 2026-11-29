@Tags(<String>['render'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/theme/hearth_colors.dart';

import 'reference_measure.dart';

/// What the acceptance targets actually are, in numbers.
///
/// Two jobs. It writes `reference-measurements.md` beside the renders, so
/// a pull request can show where the theme's numbers came from instead of
/// asserting that somebody looked carefully. And it holds the shipped
/// colour roles against the pixels they were taken from, so a token
/// nudged later fails here rather than drifting quietly away from the
/// board it was meant to match.
///
/// Tagged `render` and so outside the ordinary suite: it reads 3.7MB of
/// PNG, which is slow, and it is evidence rather than behaviour.
void main() {
  final List<String> table = <String>[
    '# Measured from the acceptance targets',
    '',
    'Written by `test/render/reference_measure_test.dart`. Logical pixels',
    'of the shipping screen, never source pixels.',
    '',
  ];

  tearDownAll(() => writeTable('reference-measurements.md', table));

  group('colour roles come from the boards', () {
    late ReferencePanel home;
    late ReferencePanel today;
    late ReferencePanel week;
    late ReferencePanel sheet;
    late ReferencePanel desktop;

    setUpAll(() async {
      home = await ReferencePanel.load('A1-home.png');
      today = await ReferencePanel.load('A2-today.png');
      week = await ReferencePanel.load('C2-week.png');
      sheet = await ReferencePanel.load('C1-log-lunch.png');
      desktop = await ReferencePanel.loadDesktopBoard();
    });

    void record(String role, int measured, Color shipped, {int tolerance = 5}) {
      final int d = channelDistance(measured, shipped.toARGB32());
      table.add(
        '- **$role** — board ${hex(measured)}, '
        'shipped ${hex(shipped.toARGB32())}, '
        'worst channel $d',
      );
      expect(
        d,
        lessThanOrEqualTo(tolerance),
        reason:
            '$role is ${hex(shipped.toARGB32())} in the theme and '
            '${hex(measured)} on '
            'the board. The handoff allows about five channel levels.',
      );
    }

    test('the page is the pale cream the panels are painted on', () {
      final HearthColors light = HearthColors.light();
      table.add('## Colour');
      record('page paper', today.patch(30, 440, 460, 455), light.background);
      record(
        'page paper (Home)',
        home.patch(30, 600, 460, 610),
        light.background,
      );
    });

    test('and the sheet is a shade brighter than the page', () {
      record(
        'sheet / raised paper',
        sheet.patch(30, 400, 460, 415),
        HearthColors.light().surface,
      );
    });

    test('the summary card is cocoa, not a dark grey', () {
      record(
        'inverted summary',
        today.patch(60, 215, 420, 230),
        HearthColors.ink().background,
      );
    });

    test('the primary action is burnt terracotta', () {
      record(
        'primary action',
        today.patch(60, 395, 420, 420),
        HearthColors.light().accent,
      );
    });

    test("today's row in the week is its own quiet amber", () {
      record(
        'highlight band',
        week.patch(30, 465, 470, 480),
        HearthColors.light().highlightSurface,
      );
    });

    test('a chosen segment is a tan, not the accent', () {
      record(
        'segment, chosen',
        week.patch(40, 270, 240, 300),
        HearthColors.light().segmentSelected,
      );
    });

    test('the tab you are standing in is warmer than today is', () {
      // The indicator on C2's bar, measured left of its icon where the fill
      // is flat for twenty pixels by sixty. It is its own role: deeper than
      // `highlightSurface`, which is a fact about a row, and paler than
      // `segmentSelected`, which is a position within a control.
      record(
        'nav indicator',
        week.patch(150, 922, 170, 980),
        HearthColors.light().navSelected,
      );
    });

    test('the desktop sidebar is the tan, and its row a salmon on it', () {
      // Two measurements that have to be taken together. `surfaceSunken`
      // was measured off this sidebar when the foundation was rebuilt, and
      // the sidebar then went on being drawn in `surface` while the tan was
      // spent on its selected row — so the highlight was the ground's own
      // colour, and the row read as the sidebar having swallowed it.
      //
      // Both patches stop at source x 220, where the sidebar ends and the
      // list pane begins. A first attempt ran to 360 and was reading the
      // pane's own selected row — which is `selectedSurface`, a different
      // role, and close enough in tone to look like a plausible answer.
      record(
        'sidebar ground (board B)',
        desktop.patch(36, 620, 170, 700),
        HearthColors.light().surfaceSunken,
      );
      record(
        'sidebar row, selected (board B)',
        desktop.patch(40, 348, 100, 386),
        HearthColors.light().sidebarSelected,
      );
    });

    test('and the row the desktop pane is reading is a blush, not the tan', () {
      // The one role that is only drawn on board B: the phone has no
      // second pane, so nothing on the A or C panels is a selected row.
      // Measured right of the thumbnail on the open recipe, where the row
      // is flat for eighty pixels.
      //
      // It is worth holding because the two candidates are a shade apart
      // and the wrong one looks deliberate. `surfaceSunken`, the desktop
      // sidebar's tan, shipped here for a while: it is twelve levels off
      // this patch, which is past the handoff's tolerance and reads as the
      // sidebar having swallowed a row.
      record(
        'row, selected (board B)',
        desktop.patch(620, 395, 700, 420),
        HearthColors.light().selectedSurface,
      );
    });
  });

  group('type sizes come from the ink, not from a guess', () {
    test('the phone panels agree on a scale for every role', () async {
      final ReferencePanel home = await ReferencePanel.load('A1-home.png');
      final ReferencePanel today = await ReferencePanel.load('A2-today.png');
      final ReferencePanel recipes = await ReferencePanel.load(
        'A3-recipes.png',
      );

      void say(String label, InkBox box, double span) {
        table.add(
          '- **$label** — ${box.height.toStringAsFixed(1)}lp of ink, '
          'about ${box.fontSize(span).round()}pt',
        );
      }

      table
        ..add('')
        ..add('## Type');
      say('Home masthead', home.ink(30, 35, 270, 110), InkBox.serifCapOnly);
      say(
        'page heading (Today)',
        today.ink(28, 70, 180, 130),
        InkBox.serifCapToDescender,
      );
      say(
        'page heading (Recipes)',
        recipes.ink(25, 70, 220, 130),
        InkBox.serifCapToDescender,
      );
      say(
        'calorie readout',
        today.ink(38, 215, 300, 270, onDark: true),
        InkBox.sansAscender,
      );
      say(
        'recipe title (hero)',
        recipes.ink(22, 545, 360, 590),
        InkBox.serifCapToDescender,
      );
      say(
        'list title',
        recipes.ink(170, 660, 460, 692),
        InkBox.serifCapToDescender,
      );
      say('metadata', recipes.ink(170, 695, 250, 718), InkBox.sansCapOnly);

      // The one assertion in here, because it is the one that would
      // silently undo the redesign: the page heading has to lead.
      expect(
        today.ink(28, 70, 180, 130).fontSize(InkBox.serifCapToDescender),
        greaterThan(
          recipes.ink(170, 660, 460, 692).fontSize(InkBox.serifCapToDescender),
        ),
      );
    });
  });
}
