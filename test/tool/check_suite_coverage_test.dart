import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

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

  File reportNaming(List<String> paths) {
    final File f = File('${tmp.path}/report.json');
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

  ProcessResult run(String reportPath) => Process.runSync('dart', <String>[
    'run',
    'tool/check_suite_coverage.dart',
    reportPath,
  ]);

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
}
