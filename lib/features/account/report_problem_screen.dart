import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/sync_controller.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import 'problem_report.dart';
import 'settings_kit.dart';

/// The report, shown before it is copied (§12.3, CLAUDE.md rule 4).
///
/// Two phones, no TestFlight, no crash reporter: when something goes wrong
/// the only channel is one person telling the other, and what gets told is
/// "it did something weird". The facts that would make that actionable are
/// all already in the app — which build, which schema, how long since the
/// last full pass, how much is stuck in the queue — and none of them are
/// facts anybody can recite from memory while annoyed with their phone.
///
/// **The clipboard, not a share sheet.** `share_plus` is in the app, but
/// the only thing wired to it shares *files*: sharing a string would mean a
/// new adapter and a new provider, in a file this change does not touch.
/// `Clipboard` needs no package, already appears a few rows up in this same
/// feature where the household code is copied, and works identically on all
/// three target platforms — share_plus's text path does not, and Windows is
/// one of the three. Paste beats a share sheet for this anyway: the report
/// goes into a message the person is already writing, underneath the
/// sentence about what actually happened.
///
/// **Nothing leaves on its own.** The report is on screen in full before
/// the button that copies it, there is no network call anywhere in this
/// file, and the clipboard is as far as it goes. Whoever is holding the
/// phone decides who reads it.
class ReportProblemScreen extends ConsumerStatefulWidget {
  const ReportProblemScreen({super.key});

  @override
  ConsumerState<ReportProblemScreen> createState() => _ReportProblemState();
}

class _ReportProblemState extends ConsumerState<ReportProblemScreen> {
  /// Set once the text is on the clipboard, so the tap says something
  /// happened. Without it the only feedback is the clipboard, which is
  /// invisible until somebody pastes.
  bool _copied = false;

  /// Whether the platform refused the clipboard. Rare, and silence would be
  /// indistinguishable from success — which on this screen means somebody
  /// pasting nothing into a message and wondering why no one replied.
  bool _failed = false;

  Future<void> _copy(ProblemReport report) async {
    try {
      await Clipboard.setData(ClipboardData(text: report.text));
      if (mounted) {
        setState(() {
          _copied = true;
          _failed = false;
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _copied = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final SyncStatus status = ref.watch(syncControllerProvider);
    final AsyncValue<DateTime?> last = ref.watch(lastFullSyncProvider);

    final ProblemReport report = ProblemReport(
      lastFullSync: last.value,
      lastFullSyncKnown: !last.isLoading,
      queued: ref.watch(pendingWriteCountProvider).value ?? 0,
      stranded: status.result?.stranded ?? 0,
      isSyncing: status.isSyncing,
      // Not `hasProblem`, which also counts stranded writes — those get a
      // line of their own, and reporting them twice would read as two
      // separate things having gone wrong.
      lastAttemptFailed:
          status.error != null || (status.result?.failed ?? 0) > 0,
    );

    return SettingsPage(
      title: 'Report a problem',
      blurb:
          'Copy this and send it with a sentence about what happened. '
          'Nothing is sent from here — the text goes to your clipboard and '
          'no further.',
      children: <Widget>[
        SettingsGroup(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(HearthSpacing.md),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceSunken,
                  borderRadius: BorderRadius.circular(HearthRadius.md),
                  border: Border.all(color: colors.outline),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(HearthSpacing.md),
                  // Selectable, so the half of it somebody wants can be
                  // taken by hand on a desktop, and readable as one block
                  // to a screen reader rather than eight orphaned lines.
                  child: Semantics(
                    label: 'The report that will be copied. ${report.text}',
                    container: true,
                    child: SelectableText(
                      report.text,
                      // The body style, not the metadata style the sync
                      // line uses: this is read rather than glanced at, and
                      // it scales with the device's type setting either way
                      // (spec §6.3).
                      style: context.text.body.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SettingsActionRow(
              icon: Icons.copy_outlined,
              title: 'Copy report',
              subtitle:
                  'Puts the text above on your clipboard. Nothing is sent.',
              semanticLabel:
                  'Copy report. Puts the diagnostics above on your '
                  'clipboard, ready to paste. Nothing is sent anywhere.',
              onTap: () => _copy(report),
            ),
            if (_copied || _failed)
              Padding(
                padding: const EdgeInsets.all(HearthSpacing.md),
                // A live region with an icon as well as a tone, so the
                // outcome is never carried by color alone (spec §6.3).
                child: SettingsMessage(
                  text: _failed
                      ? 'That could not be copied on this device. The report '
                            'above can be selected and copied by hand.'
                      : 'Copied. Paste it wherever you are telling somebody '
                            'what went wrong.',
                  isError: _failed,
                ),
              ),
          ],
        ),
      ],
    );
  }
}
