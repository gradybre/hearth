import 'dart:convert';
import 'dart:io';

/// What this seeder has written, and what has passed verification on dev.
///
/// Two jobs, both about not destroying things:
///
/// **Written hashes** are how a re-run tells its own unchanged row from one
/// you corrected on a phone since. Without them the planner cannot see the
/// difference, and "update my own row" and "revert your correction" are the
/// same operation.
///
/// **Passes** are what a production run needs. A batch may only reach the
/// phones after that exact content passed verification on dev, so the ledger
/// keys on the batch's content hash — editing a macro after passing
/// invalidates the pass, while re-reading the file does not.
///
/// Local bookkeeping, not household data: it holds ids and hashes, never
/// macros, credentials or anything read from a label.
class PassLedger {
  PassLedger._(this._path, this._written, this._passes);

  static const String defaultPath = '.hearth-seed-ledger.json';

  final String _path;
  final Map<String, String> _written;
  final Set<String> _passes;

  static PassLedger open([String path = defaultPath]) {
    final File file = File(path);
    if (!file.existsSync()) {
      return PassLedger._(path, <String, String>{}, <String>{});
    }
    try {
      final Map<String, dynamic> json =
          jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      return PassLedger._(
        path,
        <String, String>{
          for (final MapEntry<String, dynamic> e
              in (json['written'] as Map<String, dynamic>? ?? const {}).entries)
            e.key: '${e.value}',
        },
        <String>{
          for (final dynamic p
              in (json['passes'] as List<dynamic>? ?? const []))
            '$p',
        },
      );
    } on Object {
      // A ledger that cannot be read is treated as empty, which is the safe
      // direction: every row looks unseen, so nothing is updated in place
      // and nothing has a dev pass. It costs a review, never a wipe.
      return PassLedger._(path, <String, String>{}, <String>{});
    }
  }

  Map<String, String> writtenHashes() =>
      Map<String, String>.unmodifiable(_written);

  bool hasPass(String contentHash) => _passes.contains(contentHash);

  void record(String foodId, String fingerprint) =>
      _written[foodId] = fingerprint;

  void recordPass(String contentHash) => _passes.add(contentHash);

  void save() {
    File(_path).writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(<String, Object?>{
        'written': _written,
        'passes': _passes.toList()..sort(),
      }),
    );
  }
}
