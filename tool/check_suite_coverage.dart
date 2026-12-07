// Fails when the test runner quietly ran fewer suites than exist on disk.
//
// On 2026-11-30, `flutter test` in a macOS worktree printed `All tests
// passed` with +6286 ~311 while loading only two of the eleven guards in
// `test/architecture/`. The other nine — including the migration-history
// guard, the domain-purity boundary and the secrets scanner's companions —
// never executed. The run exited 0. CI, on the same commit, loaded all 431
// files, so nothing had actually slipped through; but "the suite is green"
// had been covering a shortfall nobody could see, which is the failure
// `.github/workflows/ci.yml` names in its own comment: a check nothing runs
// is not a gate.
//
// The cause was never found and is probably upstream — concurrency,
// `--concurrency=1`, an emptied `build/test_cache`, stale hooks-runner locks
// and a full `flutter clean` were each ruled out by measurement. So this does
// not try to fix it. It makes it loud: whatever the runner skips, the next
// line of output names.
//
// Usage, after a run that wrote a machine-readable report:
//
//   flutter test --file-reporter json:test-report.json
//   dart run tool/check_suite_coverage.dart test-report.json
//
// More than one report may be given, and the union is what counts. CI runs
// the suite in several pieces — the main run excludes the `render` and `live`
// tags, and the gallery runs `test/render` on its own — so no single report
// names every suite that ran, and comparing against one of them would report
// a shortfall that is not there.
//
// `--not-run=<prefix>` excuses suites that are deliberately not run in this
// environment: the `live` suites need credentials and a hosted project, so CI
// cannot run them at all. Each excused file is printed by name. That is the
// whole point of the flag rather than a silent filter — an exclusion nobody
// sees is how the thing this guard exists to catch gets back in. A prefix
// that excuses nothing is an error, because a stale exclusion that matches no
// file is a check that has quietly stopped applying.
//
// Exit 0 when every on-disk suite appears in some report or is excused, 1 when
// any is missing (naming them), 2 when the input cannot be read — because a
// coverage check that silently passes on a missing report would be the same
// bug one level up.
import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  exit(_run(args));
}

/// Separated so every path returns a code and nothing falls off the end.
int _run(List<String> args) {
  const String notRunFlag = '--not-run=';
  final List<String> reportPaths = <String>[];
  final List<String> notRunPrefixes = <String>[];
  for (final String arg in args) {
    if (arg.startsWith(notRunFlag)) {
      final String prefix = arg.substring(notRunFlag.length).trim();
      if (prefix.isEmpty) {
        stderr.writeln(
          'An empty $notRunFlag excuses everything or nothing; '
          'neither is a thing to ask for.',
        );
        return 2;
      }
      notRunPrefixes.add(prefix);
    } else {
      reportPaths.add(arg);
    }
  }

  if (reportPaths.isEmpty) {
    stderr.writeln(
      'usage: dart run tool/check_suite_coverage.dart <report.json> '
      '[more-reports.json ...] [--not-run=<path prefix>]\n'
      'Produce a report with: flutter test --file-reporter json:<path>',
    );
    return 2;
  }

  final Set<String> loaded = <String>{};
  for (final String path in reportPaths) {
    final File report = File(path);
    if (!report.existsSync()) {
      stderr.writeln(
        'No report at $path. The run that should have written it either did '
        'not finish or was not given --file-reporter, and an unverified '
        'suite must not read as a verified one.',
      );
      return 2;
    }
    final Set<String> fromThis = _suitePathsIn(report);
    if (fromThis.isEmpty) {
      stderr.writeln(
        'The report at $path names no suites at all, which is not a shortfall '
        'but a broken report. Check the run actually executed.',
      );
      return 2;
    }
    loaded.addAll(fromThis);
  }

  final Set<String> onDisk = _testFilesUnder(Directory('test'));
  if (onDisk.isEmpty) {
    stderr.writeln('No *_test.dart files under test/; is this the repo root?');
    return 2;
  }

  // Resolved before the comparison so a stale exclusion is caught even on a
  // run where nothing is missing. An exclusion is a claim about this
  // environment, and a claim that no longer matches any file has stopped
  // being true without anybody being told.
  final Set<String> excused = <String>{};
  for (final String prefix in notRunPrefixes) {
    final Set<String> matched = onDisk
        .where((String path) => path.startsWith(prefix))
        .toSet();
    if (matched.isEmpty) {
      stderr.writeln(
        'Nothing on disk starts with "$prefix", so that --not-run excuses no '
        'file. Either the suites moved and the exclusion should follow them, '
        'or they are gone and it should be deleted. An exclusion that matches '
        'nothing is a check that has quietly stopped applying.',
      );
      return 2;
    }
    excused.addAll(matched);
  }

  final List<String> missing =
      onDisk.difference(loaded).difference(excused).toList()..sort();
  if (missing.isEmpty) {
    stdout.writeln(
      'Suite coverage: ${loaded.intersection(onDisk).length} loaded, '
      '${onDisk.length} on disk. Nothing skipped.',
    );
    if (excused.isNotEmpty) {
      final List<String> named = excused.toList()..sort();
      stdout.writeln(
        'Not run here, deliberately (${named.length}), and so not verified by '
        'this run:',
      );
      for (final String path in named) {
        stdout.writeln('  $path');
      }
    }
    return 0;
  }

  stderr.writeln(
    'Suite coverage: ${onDisk.length} test files on disk, but the runner '
    'loaded ${loaded.intersection(onDisk).length}. These never ran, and the '
    'run reported success anyway:\n',
  );
  for (final String path in missing) {
    stderr.writeln('  $path');
  }
  stderr.writeln(
    '\nA single named file has always run correctly even while the '
    'whole-directory run did not, so run one directly to confirm it still '
    "passes. The history is in this file's header.",
  );
  return 1;
}

/// Every `suite` event's path, normalised to a repo-relative POSIX path.
///
/// The JSON reporter emits one object per line. A malformed line is skipped
/// rather than fatal: the reporter interleaves with compiler output in some
/// failure modes, and a check that dies on the first odd line would report
/// nothing on exactly the runs worth reporting on.
Set<String> _suitePathsIn(File report) {
  final Set<String> paths = <String>{};
  for (final String line in report.readAsLinesSync()) {
    if (line.isEmpty || !line.startsWith('{')) continue;
    final Object? decoded;
    try {
      decoded = jsonDecode(line);
    } on FormatException {
      continue;
    }
    if (decoded is! Map<String, Object?>) continue;
    final Object? suite = decoded['suite'];
    if (suite is! Map<String, Object?>) continue;
    final Object? path = suite['path'];
    if (path is String && path.isNotEmpty) {
      paths.add(_relative(path));
    }
  }
  return paths;
}

Set<String> _testFilesUnder(Directory root) {
  if (!root.existsSync()) return <String>{};
  return <String>{
    for (final FileSystemEntity e in root.listSync(recursive: true))
      if (e is File && e.path.endsWith('_test.dart')) _relative(e.path),
  };
}

/// Repo-relative, forward-slashed, so an absolute path from the reporter and
/// a relative one from the directory walk compare equal.
String _relative(String path) {
  final String posix = path.replaceAll(r'\', '/');
  final String cwd = Directory.current.path.replaceAll(r'\', '/');
  final String trimmed = posix.startsWith('$cwd/')
      ? posix.substring(cwd.length + 1)
      : posix;
  return trimmed.startsWith('./') ? trimmed.substring(2) : trimmed;
}
