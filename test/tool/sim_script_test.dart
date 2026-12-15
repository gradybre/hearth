import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../support/dart_run_lock.dart';

/// `tool/sim.sh` keeps one simulator per Supabase project so each holds its
/// own session. Its whole value rests on never launching one project's build
/// in the other project's simulator, so the refusals are what is tested here.
/// Every case stops before a simulator is touched.
void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('sim_script'));
  tearDown(() => tmp.deleteSync(recursive: true));

  // `tool/sim.sh` reaches `dart run` itself, so it races exactly like the
  // suites that call it directly.
  ProcessResult sim(List<String> args, {String? config}) => withDartRunLock(
    () => Process.runSync(
      'bash',
      <String>['tool/sim.sh', ...args],
      environment: <String, String>{'HEARTH_SIM_CONFIG': ?config},
    ),
  );

  /// A config naming [url]. Not a real key: see the placeholder rules in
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

  test('has no default environment', () {
    final ProcessResult r = sim(<String>[]);
    expect(r.exitCode, isNot(0));
    expect(r.stderr, contains('has no default'));
  });

  test('refuses an environment it does not know', () {
    final ProcessResult r = sim(<String>['staging']);
    expect(r.exitCode, isNot(0));
    expect(r.stderr, contains("unknown environment 'staging'"));
  });

  test('refuses an option it does not know', () {
    final ProcessResult r = sim(<String>['dev', '--fast']);
    expect(r.exitCode, isNot(0));
    expect(r.stderr, contains("unknown option '--fast'"));
  });

  test('refuses a missing config', () {
    final ProcessResult r = sim(<String>[
      'dev',
    ], config: '${tmp.path}/absent.json');
    expect(r.exitCode, isNot(0));
    expect(r.stderr, contains('absent.json'));
  });

  const String devUrl = 'https://rhyomdiihpiigynzeshu.supabase.co';
  const String prodUrl = 'https://iizsdbvohyhwbukrwilf.supabase.co';

  test('refuses a prod config for the dev simulator', () {
    final ProcessResult r = sim(<String>['dev'], config: configNaming(prodUrl));
    expect(r.exitCode, isNot(0));
    expect(r.stderr, contains("points at the prod project, but 'dev'"));
  });

  test('refuses a dev config for the prod simulator', () {
    final ProcessResult r = sim(<String>['prod'], config: configNaming(devUrl));
    expect(r.exitCode, isNot(0));
    expect(r.stderr, contains("points at the dev project, but 'prod'"));
  });

  test('refuses a config that cannot be tied to a project', () {
    final ProcessResult r = sim(<String>[
      'dev',
    ], config: configNaming('http://127.0.0.1:54321'));
    expect(r.exitCode, isNot(0));
    expect(r.stderr, contains('Could not tell which Supabase project'));
    // The resolver's own reason, so this cannot pass on a resolver that
    // failed to start: that prints the first line and not this one.
    expect(r.stderr, contains('will not write to a database it cannot name'));
  });
}
