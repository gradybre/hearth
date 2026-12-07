import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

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

  ProcessResult resolve(String configPath) => Process.runSync('dart', <String>[
    'run',
    'tool/resolve_target.dart',
    configPath,
  ]);

  /// What the install script does with stdout, spelled the same way.
  ///
  /// `dart run` prefixes `Running build hooks...` with no trailing newline, so
  /// the marker is load-bearing rather than cosmetic and this mirrors the
  /// script's `sed` instead of trusting the whole of stdout.
  String? answerIn(ProcessResult result) {
    final Match? m = RegExp(r'HEARTH_PROJECT=(\w+)')
        .firstMatch('${result.stdout}');
    return m?.group(1);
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

  test('a missing file is a refusal, not an empty answer', () {
    final ProcessResult r = resolve('${tmp.path}/nothing-here.json');

    expect(r.exitCode, 1);
    expect(answerIn(r), isNull);
  });
}
