import 'dart:io';

import 'seeder/target.dart';

/// Prints which Supabase project a config file points at: `dev` or `prod`.
///
/// This exists so that a shell script can ask the question `SeedTarget` already
/// answers, instead of answering it again in bash. `tool/install_to_phones.sh`
/// used to decide which database the phones would talk to from the *name* of
/// the config file — `prod` selected `config/prod.json` and nothing checked
/// what was inside it. The near miss that produced `SeedTarget` was the same
/// shape one step earlier: `config/*.json` is gitignored, so its contents are
/// whatever is on the machine, and `config/hosted.json` still sits in this tree
/// pointing at production under a name that does not say so.
///
/// Duplicating the two project refs into a shell script would have made a
/// second source of truth for the one fact that must never be wrong, so the
/// refs stay in `SupabaseProject` and this prints the answer.
///
/// Exit 0 and `HEARTH_PROJECT=<dev|prod>` on stdout; exit 1 and the reason on
/// stderr. Nothing is printed on both, because the caller compares the answer
/// to the environment it was asked for, and a usable-looking string on a failed
/// run is how a guard gets talked round.
///
/// The marker is deliberate, but not for the reason first given here. That
/// comment claimed `dart run` writes `Running build hooks...` to *stdout*
/// without a newline, so a bare `dev` would arrive as `Running build
/// hooks...dev`. Measured with the streams separated, that is wrong: stdout is
/// exactly `HEARTH_PROJECT=<name>\n` and the chatter is on stderr. The reason
/// to keep the marker is the honest one — it makes the contract between this
/// file and `tool/install_to_phones.sh` explicit, and it survives any future
/// line this tool or the toolchain decides to print on stdout.
void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('usage: dart run tool/resolve_target.dart <config.json>');
    exit(2);
  }

  try {
    stdout.writeln(
      'HEARTH_PROJECT=${SeedTarget.read(args.single).project.name}',
    );
  } on SeedTargetError catch (error) {
    stderr.writeln(error.message);
    exit(1);
  }
}
