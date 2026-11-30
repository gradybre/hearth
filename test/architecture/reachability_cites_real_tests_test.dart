import 'dart:io';

import 'package:test/test.dart';

/// The reachability table has to keep pointing at tests that exist.
///
/// The handoff asks for the table in a fixed shape — capability, previous
/// entry, new visible entry, and *the test that exercises it* — and the last
/// column is the only one a reader cannot check by looking at the app. A
/// renamed test leaves the row still reading as evidence while proving
/// nothing, which is worse than an empty cell: it is the documentation
/// equivalent of a test that asserts a visible string as a proxy for a
/// capability.
///
/// Same bargain `artwork_brief_matches_the_registry_test.dart` makes with
/// the artwork brief, for the same reason.
void main() {
  final File table = File('docs/design/ui-redesign-2026-11/REACHABILITY.md');

  test('every test file the reachability table names exists', () {
    expect(
      table.existsSync(),
      isTrue,
      reason: 'is the test running from the repository root?',
    );
    final String text = table.readAsStringSync();

    final Set<String> cited = RegExp(r'`([a-z0-9_]+_test\.dart)`')
        .allMatches(text)
        .map((RegExpMatch m) => m.group(1)!)
        .toSet();
    expect(
      cited.length,
      greaterThan(10),
      reason: 'the table came out too short to be the real one',
    );

    final Set<String> onDisk = <String>{
      for (final FileSystemEntity e in Directory(
        'test',
      ).listSync(recursive: true))
        if (e is File && e.path.endsWith('_test.dart')) e.uri.pathSegments.last,
    };

    final List<String> missing = cited.difference(onDisk).toList()..sort();
    expect(
      missing,
      isEmpty,
      reason:
          'the reachability table cites tests that no longer exist: '
          '${missing.join(', ')}. Point the row at the test that covers '
          'the capability now, or say plainly that nothing does.',
    );
  });

  test('and every test name it quotes is a test somebody can run', () {
    final String text = table.readAsStringSync();

    // The quoted names, which follow an em dash or a semicolon in the last
    // column. An ellipsis means the row abbreviated a long one.
    final Set<String> quoted = <String>{
      for (final RegExpMatch m in RegExp(r'[—;] "([^"]+)"').allMatches(text))
        m.group(1)!.replaceAll('…', '').trim(),
    };
    expect(quoted.length, greaterThan(5));

    final StringBuffer corpus = StringBuffer();
    for (final FileSystemEntity e in Directory(
      'test',
    ).listSync(recursive: true)) {
      if (e is File && e.path.endsWith('.dart')) {
        corpus.write(e.readAsStringSync());
      }
    }
    final String all = corpus.toString();

    final List<String> gone = <String>[
      for (final String name in quoted)
        if (!all.contains(name)) name,
    ]..sort();
    expect(
      gone,
      isEmpty,
      reason:
          'the reachability table quotes test names that no test has: '
          '${gone.map((String g) => '"$g"').join(', ')}.',
    );
  });
}
