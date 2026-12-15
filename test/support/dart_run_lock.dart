import 'dart:io';

/// Serialises anything that shells out to `dart run`.
///
/// Every suite under `test/tool` runs a tool script in a subprocess, and
/// `dart run` re-copies the package's native assets on each invocation —
/// `rewriteInstallNames` → `_getInstallName` → `otool`. Two of those at once
/// read a dylib the other is mid-copy, `otool` prints nothing usable, and the
/// run dies in `parseOtoolArchitectureSections` on a null check. The failure
/// lands on whichever suite lost the race, so it looks like a different
/// flaky test every time: three distinct ones here before it was pinned
/// down. Running `test/tool` with `--concurrency=1` passes 63 for 63, which
/// is what identified it.
///
/// Warming a bundle first does not help — the copy happens per run, not once.
/// Serialising does, and it costs about seven seconds across the whole
/// directory.
///
/// `flutter test` gives each suite its own `flutter_tester` process, so this
/// is an ordinary advisory lock between processes rather than something that
/// has to understand isolates. A crash releases it: the OS drops the lock
/// when the process holding it exits, so there is no stale lock to reap.
T withDartRunLock<T>(T Function() body) {
  final File lock = File('.dart_tool/hearth_dart_run.lock')
    ..createSync(recursive: true);
  final RandomAccessFile handle = lock.openSync(mode: FileMode.write);
  try {
    handle.lockSync(FileLock.blockingExclusive);
    try {
      return body();
    } finally {
      handle.unlockSync();
    }
  } finally {
    handle.closeSync();
  }
}
