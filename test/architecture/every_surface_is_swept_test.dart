import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../support/swept_surfaces.dart';

/// A sweep cannot miss what it was never told about (spec §6.3).
///
/// The accessibility sweep is a list of journeys somebody wrote down. Three
/// times in one package a surface was put behind an interaction — the rings
/// behind Details, the log sheet's confirm view, the ways to add a recipe —
/// and each time it left the swept surface without a sound, because nothing
/// anywhere said it should have been added.
///
/// Extending the sweep by hand each time treats the symptom. This makes the
/// omission itself the failure: anything in `lib/` that puts a sheet or a
/// dialog on the screen must be named in [sweptSurfaces] or in [notSweptYet],
/// and the second one costs you a sentence explaining why.
/// What counts as putting a surface in front of somebody.
///
/// `MaterialPageRoute` joined the sheets and dialogs when a screen pushed
/// imperatively turned out to be swept by neither guard: `screen_sweep_test`
/// walks the registry of destinations and never sees an imperative push, and
/// this file only looked for sheets and dialogs. A whole screen is the
/// largest thing that can go unswept, which is exactly what made it easy to
/// miss - the gap was found by reading a subagent's deviation note, not by
/// anything failing.
///
/// Declared once rather than per test: two copies of the rule that must
/// agree is the shape of bug this file exists to catch.
final RegExp _opener = RegExp(r'\b(showModalBottomSheet|showDialog)\b');

/// Pushing a whole screen, which is a separate contract from opening a sheet.
///
/// It needs its own list rather than joining [_opener] because the two ask
/// different questions of the same file. A surface marked `isInline` is
/// deliberately *not* counted as declaring an opener - that is what keeps a
/// file from hiding an unswept sheet behind an inline one - but it does mean
/// a sweep visits that file, which is the whole question here. Folding
/// screens into [_opener] flagged five files whose screens are swept
/// perfectly well.
final RegExp _pusher = RegExp(r'\bMaterialPageRoute\b');

void main() {
  test('every sheet and dialog is either swept or written down', () {
    final Directory lib = Directory('lib');
    expect(
      lib.existsSync(),
      isTrue,
      reason: 'lib/ should exist; is the test running from the repo root?',
    );

    final Set<String> declared = <String>{
      for (final SweptSurface surface in sweptSurfaces)
        if (!surface.isInline) surface.opensFrom,
      ...notSweptYet.keys,
    };

    final List<String> unaccounted = <String>[];
    for (final FileSystemEntity entity in lib.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith('.g.dart')) continue;
      if (!_opener.hasMatch(entity.readAsStringSync())) continue;
      if (declared.contains(entity.path)) continue;
      unaccounted.add(entity.path);
    }

    expect(
      unaccounted,
      isEmpty,
      reason:
          'These put a sheet or a dialog on the screen and no sweep visits '
          'them. Add a SweptSurface for each in test/support/'
          'swept_surfaces.dart, or an entry in notSweptYet saying why not:\n'
          '${unaccounted.join('\n')}',
    );
  });

  test('and nothing is written down that no longer opens one', () {
    // The other direction. An entry left behind after its sheet is gone reads
    // as coverage that does not exist, and an excuse for a file that no
    // longer needs one is worse than no excuse at all.
    //
    // "Still opens something" now means a sheet, a dialog *or* a pushed
    // screen. A notSweptYet entry written for a pushed screen opens neither
    // of the first two, and reading it as stale would delete the excuse and
    // then immediately demand it back.
    bool stillOpensSomething(String source) =>
        _opener.hasMatch(source) || _pusher.hasMatch(source);

    final List<String> stale = <String>[
      for (final SweptSurface surface in sweptSurfaces)
        // A screen the router owns opens nothing itself — `context.push` is
        // a route name, and the GoRoute that answers it lives in the router.
        // Such a screen is still a surface worth walking, so writing one
        // down must not read as a stale entry.
        if (!File(surface.opensFrom).existsSync() ||
            (!surface.isInline &&
                !surface.isRoutedScreen &&
                !stillOpensSomething(
                  File(surface.opensFrom).readAsStringSync(),
                )))
          surface.opensFrom,
      for (final String path in notSweptYet.keys)
        if (!File(path).existsSync() ||
            !stillOpensSomething(File(path).readAsStringSync()))
          path,
    ];

    expect(
      stale,
      isEmpty,
      reason:
          'These sources are missing or no longer open their declared overlay:\n'
          '${stale.join('\n')}',
    );
  });

  test('and nothing is both swept and excused', () {
    // An overlay cannot be both swept and excused. An inline/page journey
    // in the same source does not claim to visit its separate dialogs.
    final Set<String> swept = <String>{
      for (final SweptSurface surface in sweptSurfaces)
        if (!surface.isInline) surface.opensFrom,
    };

    expect(
      swept.intersection(notSweptYet.keys.toSet()),
      isEmpty,
      reason: 'these are listed as swept and as not-yet-swept',
    );
  });

  test('and every excuse actually says something', () {
    // An empty reason satisfies the map and tells the next reader nothing,
    // which is the state this list exists to replace.
    for (final MapEntry<String, String> entry in notSweptYet.entries) {
      expect(
        entry.value.trim().length,
        greaterThan(20),
        reason: '${entry.key} is excused without a reason worth reading',
      );
    }
  });

  test('every swept surface says how to tell it arrived', () {
    // "No exception" is equally true of a journey that never left the screen
    // it started on. Three of this sweep's first flows reported success from
    // exactly there.
    for (final SweptSurface surface in sweptSurfaces) {
      expect(
        surface.arrived,
        isNotNull,
        reason: '${surface.name} has no way to tell it got there',
      );
    }
  });

  test('every pushed screen is either swept or written down', () {
    // The gap this closes: a screen pushed with MaterialPageRoute is visited
    // by neither guard. `screen_sweep_test.dart` walks the registry of
    // destinations, so it only ever sees what the shell declares; this file
    // looked for sheets and dialogs. A whole screen fell between them, which
    // is the largest thing that could go unswept and so the easiest to miss.
    //
    // Unlike the sheet check above, an `isInline` surface counts here. There
    // the question is "does this file hide an unswept sheet behind an inline
    // one"; here it is only "does any sweep go to this file at all".
    //
    // What this does NOT catch, stated so nobody trusts it further than it
    // goes: it keys on the file doing the pushing, not on the screen pushed.
    // A new screen pushed from a file already named here passes, because the
    // pusher is accounted for and the destination is never looked at. That
    // is not hypothetical - "Report a problem" is pushed from
    // settings_screen.dart, which is in notSweptYet for its confirmation
    // dialogs, and this test stays green.
    //
    // Closing that needs the pushed widget's own name, and the pushes span
    // several lines, so it needs real parsing rather than another regex. A
    // regex that half-matches Dart would pass as loudly as one that works,
    // which is the failure this file is supposed to be the answer to.
    final Set<String> declared = <String>{
      for (final SweptSurface surface in sweptSurfaces) surface.opensFrom,
      ...notSweptYet.keys,
    };

    final List<String> unaccounted = <String>[];
    for (final FileSystemEntity entity in Directory(
      'lib',
    ).listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith('.g.dart')) continue;
      if (!_pusher.hasMatch(entity.readAsStringSync())) continue;
      if (declared.contains(entity.path)) continue;
      unaccounted.add(entity.path);
    }

    expect(
      unaccounted,
      isEmpty,
      reason:
          'These push a whole screen that no sweep visits. A screen pushed '
          'this way is not in the shell registry, so screen_sweep_test does '
          'not see it either, and it would reach a phone having been walked '
          'by nothing. Add a SweptSurface in test/support/swept_surfaces.dart '
          'or an entry in notSweptYet saying why not:\n'
          '${unaccounted.join('\n')}',
    );
  });
}
