import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../support/dart_run_lock.dart';

/// The one fact that must never be wrong: which Supabase project a config
/// points at.
///
/// `SeedTarget` is tested directly in `seed_target_test.dart`. What is tested
/// here is the thin shell contract on top of it, because
/// `tool/install_to_phones.sh` now refuses to install unless the project
/// inside the config matches the environment named on the command line, and it
/// learns the project by parsing this tool's stdout. A change that printed the
/// answer differently would not fail any existing test; it would make the
/// install script's guard stop matching, and a guard that matches nothing
/// passes everything.
void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('resolve_target'));
  tearDown(() => tmp.deleteSync(recursive: true));

  /// A config file holding [url], with a key shaped like a real publishable
  /// one. Not a real key: see the placeholder rules in
  /// `test/architecture/no_secrets_committed_test.dart`.
  String configNaming(String url) {
    final File f = File('${tmp.path}/some-name.json');
    f.writeAsStringSync(
      jsonEncode(<String, String>{
        'SUPABASE_URL': url,
        'SUPABASE_PUBLISHABLE_KEY': 'sb_publishable_NOT_A_REAL_KEY_EXAMPLE',
      }),
    );
    return f.path;
  }

  ProcessResult resolve(String configPath) => withDartRunLock(
    () => Process.runSync('dart', <String>[
      'run',
      'tool/resolve_target.dart',
      configPath,
    ]),
  );

  /// What the install script would set `RESOLVED` to, by running the script's
  /// own `sed` over this run's stdout.
  ///
  /// It runs the real thing rather than approximating it. The first version of
  /// this helper matched `RegExp(r'HEARTH_PROJECT=(\w+)')` while describing
  /// itself as a mirror of `sed -n 's/.*HEARTH_PROJECT=//p'`, and the two
  /// disagree: `sed` takes the whole remainder of the line and prints one line
  /// per match, so `HEARTH_PROJECT=dev (hearth-test)` is `dev` to that regex
  /// and `dev (hearth-test)` to the script. Both divergences are fail-closed
  /// — the script would refuse a correct install rather than allow a wrong one
  /// — but locking that contract is this file's whole reason for existing, and
  /// it cannot be locked with an approximation of it.
  String? answerIn(ProcessResult result) {
    final File out = File('${tmp.path}/stdout.txt');
    out.writeAsStringSync('${result.stdout}');
    final ProcessResult sed = Process.runSync('sed', <String>[
      '-n',
      's/.*HEARTH_PROJECT=//p',
      out.path,
    ]);
    final String answer = '${sed.stdout}'.trimRight();
    return answer.isEmpty ? null : answer;
  }

  const String devUrl = 'https://rhyomdiihpiigynzeshu.supabase.co';
  const String prodUrl = 'https://iizsdbvohyhwbukrwilf.supabase.co';

  test('names the dev project', () {
    final ProcessResult r = resolve(configNaming(devUrl));

    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(answerIn(r), 'dev');
  });

  test('names prod whatever the file is called', () {
    // The point of the whole arrangement. `config/hosted.json` is in this tree
    // today holding prod's URL under a name that does not say so, and the
    // install script used to choose a database by filename alone.
    final ProcessResult r = resolve(configNaming(prodUrl));

    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(answerIn(r), 'prod');
  });

  test('refuses a project it cannot name, and prints no answer', () {
    final ProcessResult r = resolve(
      configNaming('https://someoneelses.supabase.co'),
    );

    expect(r.exitCode, 1);
    expect(
      answerIn(r),
      isNull,
      reason:
          'a usable-looking answer on a failed run is how the install '
          'script would be talked into the wrong database',
    );
    expect('${r.stderr}', contains('someoneelses'));
  });

  test('refuses a local stack rather than letting it pass as dev', () {
    // A localhost URL carries no project ref at all. The dangerous reading is
    // "no ref, so not prod, so dev"; the right one is "cannot be named".
    final ProcessResult r = resolve(configNaming('http://127.0.0.1:54321'));

    expect(r.exitCode, 1);
    expect(answerIn(r), isNull);
  });

  test('refuses a secret key outright', () {
    final File f = File('${tmp.path}/secret.json');
    f.writeAsStringSync(
      jsonEncode(<String, String>{
        'SUPABASE_URL': devUrl,
        'SUPABASE_PUBLISHABLE_KEY': 'sb_secret_NOT_A_REAL_KEY_EXAMPLE',
      }),
    );

    final ProcessResult r = resolve(f.path);

    expect(
      r.exitCode,
      1,
      reason: 'non-negotiable 1: the client ships no secret',
    );
    expect(answerIn(r), isNull);
  });

  test('a marker with anything after it is taken whole, and so refuses', () {
    // Not hypothetical: this is the divergence that made the old regex helper
    // a false mirror. The script compares `RESOLVED` to the environment it was
    // asked for, so a tool that one day printed `HEARTH_PROJECT=dev
    // (hearth-test)` would set `RESOLVED` to the whole remainder, fail the
    // comparison, and refuse a correct install. That is the safe direction,
    // and pinning it here is what stops someone "fixing" the tool's output
    // into something the shell reads differently.
    final File out = File('${tmp.path}/stdout.txt');
    out.writeAsStringSync('Some chatter\nHEARTH_PROJECT=dev (hearth-test)\n');

    final ProcessResult sed = Process.runSync('sed', <String>[
      '-n',
      's/.*HEARTH_PROJECT=//p',
      out.path,
    ]);

    expect('${sed.stdout}'.trimRight(), 'dev (hearth-test)');
    expect(
      '${sed.stdout}'.trimRight(),
      isNot('dev'),
      reason:
          'the shell takes the rest of the line, so this would not match '
          'the environment asked for and the install would be refused',
    );
  });

  test('a missing file is a refusal, not an empty answer', () {
    final ProcessResult r = resolve('${tmp.path}/nothing-here.json');

    expect(r.exitCode, 1);
    expect(answerIn(r), isNull);
  });
}
