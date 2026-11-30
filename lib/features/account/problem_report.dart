/// What a bug report has to carry when nothing is watching (§12.3).
///
/// Hearth is installed straight onto two phones. There is no TestFlight, no
/// crash reporter and no server-side record of which build is on which
/// handset, so the whole of what anyone knows about a problem is what the
/// other person says about it — and what they say is "it did something
/// weird". That is not a bug report; it is a mood.
///
/// This is the diagnostic half, written out so it can be handed over with
/// the sentence the person types themselves. Four facts about the build and
/// three about sync, which between them separate the failures that look
/// identical from the outside: a phone that never migrated from one that
/// did, a phone two builds behind from one on today's, and a write that is
/// waiting for a network from one that has stopped being tried at all.
///
/// **It carries nothing else, deliberately.** No recipe, no meal, no photo,
/// no name, no address, no household code, no identifier of any kind, and
/// no text the server sent back. A sync error is the one omission worth
/// arguing about — it is the most useful line there could be — but it is
/// free text from a database that has row identifiers in it, and a
/// diagnostic that quietly ships a row of somebody's food log is not a
/// diagnostic anyone should paste into a message. What it says instead is
/// *that* the last attempt failed, which is enough to know where to look.
///
/// Pure enough to test on its own: it takes the facts and returns the words,
/// and the screen's only job is to read the providers and show the result
/// before anything is copied.
library;

import '../../core/build_info.dart';
import 'settings_kit.dart' show describeAgo;

/// The diagnostics a problem report carries, and how they read.
class ProblemReport {
  const ProblemReport({
    required this.lastFullSync,
    required this.queued,
    this.lastFullSyncKnown = true,
    this.stranded = 0,
    this.isSyncing = false,
    this.lastAttemptFailed = false,
    this.appVersion = BuildInfo.appVersion,
    this.schemaVersion = BuildInfo.schemaVersion,
    this.exportFormatVersion = BuildInfo.exportFormatVersion,
    this.commitSha = BuildInfo.commitSha,
  });

  /// When this device and the server were last fully in step, or null for
  /// never. See [lastFullSyncKnown] for the third answer.
  final DateTime? lastFullSync;

  /// False while the stored checkpoint is still being read.
  ///
  /// The distinction the sync panel already makes and for the same reason: a
  /// device that syncs hourly must not report "never" because the answer had
  /// not arrived by the time somebody tapped Copy. A report that lies sends
  /// whoever reads it looking in the wrong place, which is worse than a
  /// report with a gap in it.
  final bool lastFullSyncKnown;

  /// Writes sitting in the queue, waiting for their turn or for a network.
  final int queued;

  /// Writes that have stopped being tried after too many refusals. Counted
  /// separately because the two states look the same to the person holding
  /// the phone and mean entirely different things to whoever is fixing it.
  final int stranded;

  final bool isSyncing;

  /// Whether the last pass reported a failure — never *which* failure. See
  /// the library comment.
  final bool lastAttemptFailed;

  final String appVersion;
  final int schemaVersion;
  final int exportFormatVersion;

  /// Empty when the build stamped no commit in, which is the honest answer
  /// for anything run from a working copy. Taken as a value rather than read
  /// off [BuildInfo] inside, because a compile-time constant is a thing no
  /// test can vary.
  final String commitSha;

  /// The line the sync panel already shows, kept word for word.
  ///
  /// Two spellings of the same three numbers on two screens is a bug waiting
  /// to be reported about a feature whose entire job is reporting bugs.
  String get versionLine =>
      'Hearth $appVersion · data $schemaVersion · export $exportFormatVersion';

  /// The same words the diagnostics line in Settings uses, shortened by the
  /// same code.
  ///
  /// `BuildInfo.labelFor` rather than a substring of its own: how much of a
  /// forty-character hash is worth showing is a decision, and two screens
  /// deciding it separately is two screens that will one day disagree about
  /// which build somebody is running.
  String get buildLine => BuildInfo.labelFor(commitSha) ?? 'build not stamped';

  String get lastFullSyncLine {
    if (!lastFullSyncKnown) return 'Last full sync: still being read';
    final DateTime? at = lastFullSync;
    if (at == null) return 'Last full sync: never on this device';
    return 'Last full sync: ${describeAgo(at)}';
  }

  String get queuedLine => queued == 0
      ? 'Waiting to send: nothing'
      : 'Waiting to send: $queued ${queued == 1 ? 'change' : 'changes'}';

  /// Only when there is something to say. A line reading "0" every time is a
  /// line people stop reading.
  String? get strandedLine => stranded == 0
      ? null
      : 'Stopped trying: $stranded '
            '${stranded == 1 ? 'change' : 'changes'}';

  String get attemptLine {
    if (isSyncing) return 'Last sync attempt: still running';
    if (lastAttemptFailed) return 'Last sync attempt: failed';
    return 'Last sync attempt: no error reported';
  }

  /// The last line, and not a disclaimer.
  ///
  /// It is addressed to the person about to paste this into a message: they
  /// are entitled to know what they are handing over without reading it line
  /// by line, and knowing is what makes them willing to send it at all.
  static const String assurance =
      'Diagnostics only — no recipes, meals, photos, names or account '
      'details are included.';

  static const String heading = 'Hearth problem report';

  /// The whole thing, exactly as it reaches the clipboard.
  String get text => <String>[
    heading,
    '',
    versionLine,
    buildLine,
    lastFullSyncLine,
    queuedLine,
    ?strandedLine,
    attemptLine,
    '',
    assurance,
  ].join('\n');
}
