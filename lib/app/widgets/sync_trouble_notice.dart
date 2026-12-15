import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/sync/sync_engine.dart';
import '../providers.dart';
import '../sync_controller.dart';
import '../theme/hearth_colors.dart';
import '../theme/hearth_spacing.dart';
import '../theme/hearth_theme.dart';

/// What this device has not managed to send, where the work was done
/// (review N17).
///
/// Sync detail and stranded-write recovery live in Settings, which is the
/// right home for them and the wrong place to find out. A shopping list the
/// other phone cannot see looks exactly like one it can, and that is the
/// state this exists to break: the two devices must not appear to be
/// sharing a list while one of them is holding writes nobody will send.
///
/// **It says nothing when everything is fine.** A healthy-state banner on
/// every screen is a line of furniture people learn to look past, which is
/// how the unhealthy state gets looked past with it.
///
/// Two states, because they ask for two different things:
///
///  * **Queued** — the last pass found the server unreachable. Quiet,
///    because there is nothing to do: the writes are kept and will go when
///    the network comes back. §7.1 is explicit that offline logging is never
///    blocked, so this never stands in anybody's way. Only offline: a write
///    the server turned down and is waiting out its backoff is not a
///    network problem, and saying so sent the user hunting for one.
///
/// Both read the last pass that *ended*, never the one in flight. Passes run
/// on every write, resume and retry timer, and a notice that vanished for
/// each one shifted the screen up and down under the user's thumb.
///  * **Stopped** — refused enough times that nothing is asking any more,
///    or a pull that failed outright. Persistent, and it offers the route
///    to the screen that can retry it. Nothing will resolve this on its
///    own, which is exactly why going quiet about it is the wrong answer.
class SyncTroubleNotice extends ConsumerWidget {
  const SyncTroubleNotice({required this.onOpenDetails, super.key});

  /// Opens the existing sync detail and recovery screen.
  ///
  /// Passed in rather than routed from here: this widget sits in the app's
  /// shared layer and the screen it points at is a feature's, so wiring it
  /// the other way would have the shared layer depending on a feature.
  final VoidCallback onOpenDetails;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SyncStatus status = ref.watch(syncControllerProvider).settled;
    final SyncResult? result = status.result;
    final int stopped = (result?.stranded ?? 0) + (result?.failed ?? 0);
    final bool pullFailed = status.error != null;
    final int queued = (result?.stoppedBecauseOffline ?? false)
        ? result!.stillQueued
        : 0;

    if (stopped > 0 || pullFailed) {
      return _Notice(
        icon: Icons.sync_problem,
        tone: context.colors.overAccent,
        title: pullFailed && stopped == 0
            ? 'This device could not reach the household'
            : stopped == 1
            ? '1 change has stopped trying to send'
            : '$stopped changes have stopped trying to send',
        body: pullFailed && stopped == 0
            ? 'What you do here is saved on this device. The other phone '
                  'may not be showing it yet.'
            : 'They are still here, and the other phone has not got them. '
                  'Nothing will send them without something changing.',
        action: 'See what is waiting',
        onAction: onOpenDetails,
      );
    }

    if (queued > 0) {
      return _Notice(
        icon: Icons.cloud_queue,
        tone: context.colors.textMuted,
        title: queued == 1
            ? 'Saved on this device, 1 change still to send'
            : 'Saved on this device, $queued changes still to send',
        // No action: there is nothing for anybody to do, and offering a
        // button would make a normal state look like a fault.
        body: 'They will go across when the connection is back.',
      );
    }

    return const SizedBox.shrink();
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.tone,
    required this.title,
    required this.body,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final Color tone;
  final String title;
  final String body;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Semantics(
      container: true,
      // One sentence, so a reader is not read an icon, a heading and a
      // paragraph as three unrelated things.
      label: '$title. $body',
      excludeSemantics: action == null,
      child: Container(
        margin: const EdgeInsets.only(bottom: HearthSpacing.md),
        padding: const EdgeInsets.all(HearthSpacing.md),
        decoration: BoxDecoration(
          color: colors.surface,
          // Never colour alone (§6.3): the icon and the words carry it too.
          border: Border(left: BorderSide(color: tone, width: 3)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(icon, size: 20, color: tone),
            const SizedBox(width: HearthSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title, style: context.text.label),
                  const SizedBox(height: HearthSpacing.xxs),
                  Text(
                    body,
                    style: context.text.metadata.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  if (action case final String label) ...<Widget>[
                    const SizedBox(height: HearthSpacing.xs),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        key: const ValueKey<String>('sync-trouble-details'),
                        onPressed: onAction,
                        child: Text(label),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
