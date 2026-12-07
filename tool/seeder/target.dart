import 'dart:convert';
import 'dart:io';

/// Which Supabase project a run is pointed at, decided by the project ref
/// rather than by the filename it came from.
///
/// This exists because of a near miss. `config/*.json` is gitignored — only
/// `config/example.json` is tracked — so the contents of `config/local.json`
/// are whatever happens to be on the machine, with nothing in the repository
/// holding them to a meaning. `docs/SUPABASE_SETUP.md` records that
/// `config/local.json` once named the real project, which is the arrangement
/// CLAUDE.md rule 9 exists to forbid, and a seeder that trusted the filename
/// would have written a bulk batch straight into the phones' database.
///
/// So the filename decides nothing. The URL carries the project ref, the ref
/// is matched against the two this household owns, and an unrecognised ref is
/// refused outright rather than assumed harmless.
enum SupabaseProject {
  /// `hearth-test` — the development project, also the live suite's target.
  dev('rhyomdiihpiigynzeshu', 'hearth-test'),

  /// `hearth` — production. The phones. Brendan's and his partner's logs.
  prod('iizsdbvohyhwbukrwilf', 'hearth');

  const SupabaseProject(this.ref, this.label);

  final String ref;
  final String label;

  static SupabaseProject? byRef(String ref) {
    for (final SupabaseProject project in SupabaseProject.values) {
      if (project.ref == ref) return project;
    }
    return null;
  }
}

/// A resolved, named target: where a run will write and what it is called.
class SeedTarget {
  const SeedTarget({
    required this.project,
    required this.url,
    required this.publishableKey,
    required this.configPath,
  });

  final SupabaseProject project;
  final String url;
  final String publishableKey;
  final String configPath;

  bool get isProd => project == SupabaseProject.prod;

  /// Reads a config file and names the project it points at.
  ///
  /// Throws [SeedTargetError] rather than returning something approximate:
  /// every failure here is a failure to know which database is about to be
  /// written to, and there is no safe default for that.
  static SeedTarget read(String configPath) {
    final File file = File(configPath);
    if (!file.existsSync()) {
      throw SeedTargetError('$configPath does not exist');
    }

    final Map<String, dynamic> config;
    try {
      config = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    } on FormatException catch (error) {
      // Deliberately the offset and not the message. A `FormatException`
      // quotes the offending source, and this text is now printed to a
      // terminal by `tool/install_to_phones.sh` — so a config with a stray
      // comma and a secret key in it would have had a fragment of that key
      // echoed. CLAUDE.md is explicit that a scanner which echoes a key has
      // published it twice.
      final String where = error.offset == null
          ? ''
          : ' at offset ${error.offset}';
      throw SeedTargetError('$configPath is not readable JSON$where');
    } on Object catch (_) {
      throw SeedTargetError('$configPath could not be read');
    }

    final String url = '${config['SUPABASE_URL'] ?? ''}'.trim();
    final String key = '${config['SUPABASE_PUBLISHABLE_KEY'] ?? ''}'.trim();
    if (url.isEmpty || key.isEmpty) {
      throw SeedTargetError(
        '$configPath is missing SUPABASE_URL or SUPABASE_PUBLISHABLE_KEY',
      );
    }
    if (!key.startsWith('sb_publishable_')) {
      // A secret key here would bypass RLS and skip every check the phones
      // go through — non-negotiable 1, and the reason this tool writes
      // through the RPC as a signed-in member at all.
      throw SeedTargetError(
        '$configPath does not hold a publishable key. This tool writes as '
        'you, through RLS; it must never hold a secret key.',
      );
    }

    final String ref = refOf(url);
    final SupabaseProject? project = SupabaseProject.byRef(ref);
    if (project == null) {
      throw SeedTargetError(
        '$configPath points at project "$ref", which is neither '
        '${SupabaseProject.dev.label} (${SupabaseProject.dev.ref}) nor '
        '${SupabaseProject.prod.label} (${SupabaseProject.prod.ref}). '
        'Refusing: this tool will not write to a database it cannot name.',
      );
    }

    return SeedTarget(
      project: project,
      url: url,
      publishableKey: key,
      configPath: configPath,
    );
  }

  /// The project ref out of a Supabase URL, or '' when there is none.
  ///
  /// `https://abcdefgh.supabase.co` -> `abcdefgh`. A localhost stack has no
  /// ref and deliberately gets an empty string, so it lands in the
  /// unrecognised branch above rather than passing as dev.
  static String refOf(String url) {
    final Uri? parsed = Uri.tryParse(url);
    final String host = parsed?.host ?? '';
    if (!host.endsWith('.supabase.co')) return '';
    final String first = host.split('.').first;
    return first == host ? '' : first;
  }

  /// Whether this run may proceed, given the flags it was started with.
  ///
  /// Prod needs three separate things to line up: the flag, a typed
  /// confirmation, and a recorded pass of this exact batch on dev. Any one
  /// missing stops the run.
  String? refuseReason({
    required bool prodRequested,
    required bool devPassRecorded,
  }) {
    if (isProd && !prodRequested) {
      return 'This is ${project.label} (production, the phones). Re-run with '
          '--prod if that is really what you want.';
    }
    if (!isProd && prodRequested) {
      return '--prod was given but $configPath points at ${project.label}. '
          'Refusing rather than guessing which you meant.';
    }
    if (isProd && !devPassRecorded) {
      return 'This batch has not passed verification on '
          '${SupabaseProject.dev.label} yet. Run it there first.';
    }
    return null;
  }
}

class SeedTargetError implements Exception {
  const SeedTargetError(this.message);
  final String message;
  @override
  String toString() => message;
}
