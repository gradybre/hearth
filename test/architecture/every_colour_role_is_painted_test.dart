import 'dart:io';

import 'package:test/test.dart';

/// A colour role nobody paints is a role that is quietly wrong.
///
/// `selectedSurface` was measured off board B, documented as "the desktop
/// library's chosen recipe", held to AA by `contrast_test.dart` — and read
/// by no screen at all. The library drew its chosen row in `surfaceSunken`
/// instead, which is the board's *sidebar*, twelve channel levels away. Every
/// instrument the app has was satisfied: the measurement test holds the token
/// against the pixel it came from and says nothing about who uses it, and the
/// §6.3 sweep measures the contrast of whatever happens to be painted.
///
/// So this asks the one question neither of them asks: is each role actually
/// reached from somewhere that draws. Cheap, and it closes the gap between
/// "the token is right" and "the token is used".
///
/// It cannot catch a role used in *one* place that should be used in four —
/// that is what cost the segmented controls, which drew filled terracotta
/// everywhere while `segmentSelected` sat in one compact fallback. The guard
/// for that one is in `theme_test.dart`, against the theme that now paints
/// them.
void main() {
  test('every HearthColors role is read by something that draws', () {
    final File source = File('lib/app/theme/hearth_colors.dart');
    expect(
      source.existsSync(),
      isTrue,
      reason: 'is the test running from the repository root?',
    );

    // The declarations, which are the fields and nothing else: `final Color
    // name;` at one level of indentation inside the class.
    final RegExp declaration = RegExp(
      r'^  final Color (\w+);$',
      multiLine: true,
    );
    final List<String> roles = declaration
        .allMatches(source.readAsStringSync())
        .map((RegExpMatch m) => m.group(1)!)
        .toList();
    expect(
      roles.length,
      greaterThan(10),
      reason: 'the role list came out too short to be the real one',
    );

    // Everywhere a role could be read from. The palette's own file does not
    // count — it declares, copies and lerps every one of them, so counting it
    // would make the test pass by construction.
    final List<String> haystack = <String>[];
    for (final FileSystemEntity e in Directory(
      'lib',
    ).listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      if (e.path.endsWith('hearth_colors.dart')) continue;
      if (e.path.endsWith('.g.dart') || e.path.endsWith('.drift.dart')) {
        continue;
      }
      haystack.add(e.readAsStringSync());
    }

    final List<String> unpainted = <String>[
      for (final String role in roles)
        if (!haystack.any((String s) => s.contains('.$role'))) role,
    ];

    expect(
      unpainted,
      isEmpty,
      reason:
          'these colour roles are declared and never read outside the '
          'palette: ${unpainted.join(', ')}. Either something should be '
          'drawing with them — check the boards for what — or they should '
          'not be in the palette.',
    );
  });
}
