import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../support/dart_run_lock.dart';

/// The guard that notices a suite the runner quietly skipped.
///
/// It exists because `flutter test` reported `All tests passed` while running
/// two of the eleven files in `test/architecture/`, and the only reason that
/// was ever discovered was somebody grepping a log by hand. A check written
/// to catch a silent failure has to be shown failing, or it joins the thing
/// it was meant to catch.
///
/// The "complete" report is synthesised from the real tree rather than
/// committed as a fixture, so this cannot rot as test files are added: the
/// day a new suite appears, the synthesised report contains it too.
void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('coverage_guard'));
  tearDown(() => tmp.deleteSync(recursive: true));

  List<String> onDiskSuites() => <String>[
    for (final FileSystemEntity e in Directory(
      'test',
    ).listSync(recursive: true))
      if (e is File && e.path.endsWith('_test.dart'))
        e.path.replaceAll(r'\', '/'),
  ]..sort();

  File reportNaming(List<String> paths, {String name = 'report.json'}) {
    final File f = File('${tmp.path}/$name');
    f.writeAsStringSync(
      paths
          .map(
            (String p) => jsonEncode(<String, Object?>{
              'type': 'suite',
              'suite': <String, Object?>{
                'id': paths.indexOf(p),
                'platform': 'vm',
                'path': p,
              },
            }),
          )
          .join('\n'),
    );
    return f;
  }

  ProcessResult runAll(List<String> args) => withDartRunLock(
    () => Process.runSync('dart', <String>[
      'run',
      'tool/check_suite_coverage.dart',
      ...args,
    ]),
  );

  ProcessResult run(String reportPath) => runAll(<String>[reportPath]);

  test('a report naming every suite on disk passes', () {
    final ProcessResult r = run(reportNaming(onDiskSuites()).path);
    expect(
      r.exitCode,
      0,
      reason:
          'a complete run must not be reported as a shortfall:\n'
          '${r.stderr}',
    );
  });

  test('and one missing suite fails, naming it', () {
    final List<String> all = onDiskSuites();
    expect(
      all,
      contains('test/tool/check_suite_coverage_test.dart'),
      reason: 'this test should be among the files it walks',
    );
    final String dropped = all.firstWhere(
      (String p) => p.endsWith('build_info_test.dart'),
      orElse: () => all.first,
    );

    final ProcessResult r = run(
      reportNaming(all.where((String p) => p != dropped).toList()).path,
    );

    expect(r.exitCode, 1, reason: 'a skipped suite must fail the check');
    expect(
      r.stderr.toString(),
      contains(dropped),
      reason:
          'the check has to name what was skipped; a count alone leaves '
          'somebody grepping a log, which is how this went unnoticed',
    );
  });

  test('and a report that was never written is not silent success', () {
    final ProcessResult r = run('${tmp.path}/never_written.json');
    expect(
      r.exitCode,
      2,
      reason: 'an unverified suite must not read as a verified one',
    );
  });

  group('a run split across several reports', () {
    // CI runs the suite in pieces: the main run excludes the `render` and
    // `live` tags and the gallery runs `test/render` on its own. No single
    // report names everything that ran, so a check reading one of them would
    // invent a shortfall and go red on a complete run.
    test('passes when the union covers the tree, though neither half does', () {
      final List<String> all = onDiskSuites();
      final int split = all.length ~/ 2;
      final File first = reportNaming(all.sublist(0, split), name: 'a.json');
      final File second = reportNaming(all.sublist(split), name: 'b.json');

      // Proof the split is load-bearing: each half alone must fail, or this
      // test would pass without the union doing any work.
      expect(run(first.path).exitCode, 1, reason: 'first half alone');
      expect(run(second.path).exitCode, 1, reason: 'second half alone');

      final ProcessResult r = runAll(<String>[first.path, second.path]);
      expect(r.exitCode, 0, reason: 'the union is complete:\n${r.stderr}');
    });

    test('and still fails when a suite is in neither', () {
      final List<String> all = onDiskSuites();
      final String dropped = all.firstWhere(
        (String p) => p.endsWith('domain_purity_test.dart'),
        orElse: () => all.first,
      );
      final List<String> kept = all.where((String p) => p != dropped).toList();
      final int split = kept.length ~/ 2;

      final ProcessResult r = runAll(<String>[
        reportNaming(kept.sublist(0, split), name: 'a.json').path,
        reportNaming(kept.sublist(split), name: 'b.json').path,
      ]);

      expect(r.exitCode, 1);
      expect(r.stderr.toString(), contains(dropped));
    });
  });

  group('suites deliberately not run here', () {
    // The `live` suites cannot run in CI: they need a hosted project,
    // credentials, and permission to wipe what they find. Before this they
    // were loaded and then skipped, which let the check pass while proving
    // nothing about them. Excusing them by name is the more honest green.
    test('are excused, and named in the output rather than hidden', () {
      final List<String> all = onDiskSuites();
      final List<String> withoutLive = all
          .where((String p) => !p.startsWith('test/integration'))
          .toList();
      expect(
        withoutLive.length,
        lessThan(all.length),
        reason: 'test/integration should exist for this test to mean anything',
      );

      // Without the flag it is a shortfall, which is what makes the flag the
      // thing under test rather than scenery.
      expect(run(reportNaming(withoutLive).path).exitCode, 1);

      final ProcessResult r = runAll(<String>[
        reportNaming(withoutLive).path,
        '--not-run=test/integration',
      ]);

      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect(
        r.stdout.toString(),
        contains('test/integration'),
        reason:
            'an exclusion nobody sees is how a check quietly stops applying; '
            'it has to print what it let through',
      );
    });

    test('but an exclusion matching nothing is an error, not a no-op', () {
      // A stale exclusion left behind after suites move or go away is a
      // check that has stopped applying while still reading green. Treated
      // as a broken input, like an unreadable report.
      final ProcessResult r = runAll(<String>[
        reportNaming(onDiskSuites()).path,
        '--not-run=test/nothing_lives_here',
      ]);

      expect(r.exitCode, 2);
      expect(r.stderr.toString(), contains('test/nothing_lives_here'));
    });

    test('and an empty exclusion is refused outright', () {
      final ProcessResult r = runAll(<String>[
        reportNaming(onDiskSuites()).path,
        '--not-run=',
      ]);
      expect(r.exitCode, 2);
    });
  });
}
