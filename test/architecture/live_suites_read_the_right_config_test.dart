import 'dart:io';

import 'package:test/test.dart';

/// A live suite has to take its key from the database it is dialling.
///
/// Three of them did not. `round_trip_live_test`, `library_sync_live_test`
/// and `ingredient_match_delete_live_test` connect to the local stack at a
/// hardcoded `http://127.0.0.1:54321`, and read `SUPABASE_PUBLISHABLE_KEY`
/// out of `config/local.json` — which names a *hosted* project, and has
/// since the day it was written. The local stack issues its own key, in
/// `config/localstack.json`, so those three presented a key the stack has
/// never heard of while their own comments called it "the local stack's".
///
/// Nothing caught it because these suites are `--tags live` and CI never
/// runs them: the only signal was a developer running them by hand and
/// reading an auth error. So the guard is static — it reads the files rather
/// than the network, which means it runs in the ordinary suite.
///
/// What it cannot catch: a suite that opens the right file and then uses the
/// value for the wrong thing, a `config/*.json` whose contents point
/// somewhere other than its name suggests, and a suite that reads its config
/// through a helper — the helper is named in another file, so this one has
/// nothing to check. Those are contents and indirection; this is wiring.
void main() {
  // Which config each destination is entitled to read.
  const String localStack = 'config/localstack.json';
  const String hosted = 'config/hosted-test.json';

  // The local stack's address, as the suites write it.
  final RegExp dialsLocalStack = RegExp(r'127\.0\.0\.1:54321');
  // The *code*, not the prose: a `File('config/…')` the suite actually opens.
  // Keying on bare text would flag a comment that names the wrong file in
  // order to warn about it, which is the opposite of what is wanted.
  final RegExp opensAConfig = RegExp(
    r"File\('(config/[A-Za-z0-9._-]+\.json)'\)",
  );

  test('a live suite reads the key for the database it dials', () {
    final Directory dir = Directory('test/integration');
    expect(
      dir.existsSync(),
      isTrue,
      reason: 'is the test running from the repository root?',
    );

    final List<File> suites =
        dir
            .listSync()
            .whereType<File>()
            .where((File f) => f.path.endsWith('_live_test.dart'))
            .toList()
          ..sort((File a, File b) => a.path.compareTo(b.path));
    expect(
      suites.length,
      greaterThan(3),
      reason: 'the live suites came out too few to be the real list',
    );

    final List<String> wrong = <String>[];
    for (final File suite in suites) {
      final String text = suite.readAsStringSync();
      final Set<String> named = opensAConfig
          .allMatches(text)
          .map((RegExpMatch m) => m.group(1)!)
          .toSet();
      if (named.isEmpty) continue; // reads its config through a helper

      final String entitled = dialsLocalStack.hasMatch(text)
          ? localStack
          : hosted;
      final Iterable<String> offending = named.where(
        (String n) => n != entitled,
      );
      for (final String n in offending) {
        wrong.add(
          '${suite.path} dials '
          '${dialsLocalStack.hasMatch(text) ? 'the local stack' : 'the hosted '
                    'test project'} but reads $n, and should read $entitled',
        );
      }
    }

    expect(
      wrong,
      isEmpty,
      reason:
          'a key from one database does not open another:\n'
          '${wrong.join('\n')}',
    );
  });
}
