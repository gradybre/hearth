import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// `config/example.json` is the only committed account of what a runtime
/// config must contain, and the real files are gitignored and per-machine.
///
/// That makes drift silent in the worst way. `String.fromEnvironment` has no
/// failure mode: a key the template never mentioned is simply the empty
/// string, so a fresh machine, or the prod config for the phones, is
/// configured wrongly and nothing says so until a feature is quietly dead.
/// `SUPABASE_RECOVERY_REDIRECT` had already drifted this way - read in
/// `lib/app/providers.dart`, absent from the template - which is what
/// prompted this.
///
/// It matters more now there are two config files rather than one (spec
/// §13): every key has to be set twice, and a key nobody knows about is a
/// key that is set in neither.
void main() {
  /// Keys supplied at build time by tooling rather than from a config file,
  /// so they have no business in the template.
  const Set<String> stampedAtBuildTime = <String>{
    // tool/install_to_phones.sh passes the commit it built from.
    'GIT_SHA',
  };

  late Set<String> readByTheApp;
  late Map<String, Object?> template;

  setUpAll(() {
    final RegExp define = RegExp(r"fromEnvironment\(\s*'([A-Z0-9_]+)'");
    readByTheApp = <String>{};
    for (final FileSystemEntity e in Directory(
      'lib',
    ).listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      if (e.path.endsWith('.g.dart') || e.path.endsWith('.drift.dart')) {
        continue;
      }
      for (final RegExpMatch m in define.allMatches(e.readAsStringSync())) {
        readByTheApp.add(m.group(1)!);
      }
    }
    readByTheApp.removeAll(stampedAtBuildTime);

    final File f = File('config/example.json');
    expect(f.existsSync(), isTrue, reason: 'config/example.json is missing');
    template = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
  });

  test('the template names every key the app reads from a config file', () {
    expect(
      readByTheApp,
      isNotEmpty,
      reason: 'found no fromEnvironment calls at all; has the scan broken?',
    );

    final Set<String> missing = readByTheApp.difference(template.keys.toSet());
    expect(
      missing,
      isEmpty,
      reason:
          'these are read by lib/ but absent from config/example.json, so '
          'nobody setting up a machine or writing config/prod.json would '
          'know to set them: ${missing.join(', ')}. fromEnvironment returns '
          'an empty string rather than failing, so the symptom is a dead '
          'feature, not an error.',
    );
  });

  test('and names nothing the app no longer reads', () {
    final Set<String> stale = template.keys.toSet().difference(readByTheApp);
    expect(
      stale,
      isEmpty,
      reason:
          'config/example.json lists ${stale.join(', ')}, which nothing in '
          'lib/ reads. A template that asks for values the app ignores '
          'teaches the wrong thing twice over, once per config file.',
    );
  });

  test('and carries names only, never a value', () {
    final List<String> populated = <String>[
      for (final MapEntry<String, Object?> e in template.entries)
        if (e.value is! String || (e.value! as String).isNotEmpty) e.key,
    ];
    expect(
      populated,
      isEmpty,
      reason:
          'config/example.json is committed, so a value in it is a published '
          'one. These carry something: ${populated.join(', ')}. The URL and '
          'publishable key are public by design, but the template is the '
          'wrong place to say so - it is the shape, not the contents.',
    );
  });
}
