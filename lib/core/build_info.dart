/// What build this is, for the diagnostics panel (handoff §12.3).
///
/// A constant with a test holding it to `pubspec.yaml`, rather than a plugin.
/// `package_info_plus` is the usual answer and it is a platform dependency on
/// three platforms to read a string this repository already knows — and a
/// version that has to be fetched asynchronously is a version the panel shows
/// as blank on the frame somebody screenshots.
///
/// The obvious risk of a hand-copied constant is that it drifts from the real
/// one and quietly reports the wrong build, which is worse than no version at
/// all: a diagnostic that lies is a diagnostic that sends somebody looking in
/// the wrong release. So `test/architecture/build_info_test.dart` reads
/// `pubspec.yaml` and fails the suite when the two disagree. Bumping the
/// version is two lines in one commit, and forgetting the second is a red
/// suite rather than a wrong answer.
abstract final class BuildInfo {
  /// Exactly as `pubspec.yaml` spells it, `major.minor.patch+build`.
  static const String appVersion = '1.0.11+12';

  /// The commit this build was made from, stamped in at build time.
  ///
  /// Empty on a `flutter run` nobody passed `--dart-define=GIT_SHA=...` to,
  /// which is most of them, and the panel then says nothing rather than
  /// guessing. The install script passes it for anything that reaches a
  /// phone.
  ///
  /// Version alone cannot answer the question the phones actually raise.
  /// Two builds of `1.0.0+1` are indistinguishable by version, and iterating
  /// against two handsets produces exactly that: "has her phone got the fix?"
  /// is unanswerable without the commit, and guessing at it is how somebody
  /// spends an evening debugging a build that was never installed.
  static const String commitSha = String.fromEnvironment('GIT_SHA');

  /// `build abc1234`, or null when nothing was stamped.
  ///
  /// Takes the value rather than reading the constant so it can be tested:
  /// `commitSha` is fixed at compile time, so a test cannot vary it, and
  /// truncation that is never exercised is truncation that is wrong the
  /// first time a full forty-character hash arrives.
  static String? labelFor(String sha) {
    if (sha.isEmpty) return null;
    return 'build ${sha.length <= 7 ? sha : sha.substring(0, 7)}';
  }

  /// This build's label for the diagnostics panel, or null if unstamped.
  static String? get buildLabel => labelFor(commitSha);

  /// The local database's schema version.
  ///
  /// Worth showing beside the app version rather than instead of it: the two
  /// come apart. A build that failed to migrate is the same app on an older
  /// schema, and that is precisely the state somebody would be reporting.
  static const int schemaVersion = 35;

  /// The version an export would be written as (spec §7.4).
  ///
  /// Here because "what would I get if I exported right now" is a question
  /// about this build, and because a file's own manifest is no help to
  /// somebody deciding whether to take one.
  static const int exportFormatVersion = 2;
}
