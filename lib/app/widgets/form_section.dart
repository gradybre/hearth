import 'package:flutter/material.dart';

import '../a11y/accessibility.dart';
import '../theme/hearth_colors.dart';
import '../theme/hearth_spacing.dart';
import '../theme/hearth_theme.dart';

/// A named part of a form, optionally folded away until it is wanted.
///
/// The review's F14 is that these forms present setup before the task:
/// restaurant, default and zero-calorie switches above the nutrition you came
/// to type; photo, sketch and timing above the ingredients. The answer is not
/// to delete those controls but to put the necessary fields first and
/// disclose the rest — so this widget exists to make disclosing cheap enough
/// that it actually happens.
///
/// **Open state is the parent's, not this widget's.** That is deliberate and
/// it is what `ExpansionTile` could not give us. When saving stops on a field
/// inside a folded section, the form has to open that section, scroll to the
/// field and focus it — three things in one frame, decided by whoever ran the
/// validation. A section that owned its own boolean could only be asked
/// nicely. Pass [expanded] and [onExpandedChanged] and the form stays in
/// charge; pass neither and the section is simply always open.
///
/// [summary] is what the folded section says about itself. A disclosure that
/// hides filled-in fields behind a bare title is how entered work gets
/// forgotten — "Source, 30 min, 4 tags" is the reassurance that nothing was
/// lost.
class FormSection extends StatelessWidget {
  const FormSection({
    required this.title,
    required this.children,
    this.expanded,
    this.onExpandedChanged,
    this.summary,
    this.trailing,
    this.sectionKey,
    super.key,
  });

  final String title;
  final List<Widget> children;

  /// Null means this section does not fold. Otherwise the parent owns it.
  final bool? expanded;
  final ValueChanged<bool>? onExpandedChanged;

  /// Shown beside the title while folded, naming what is already in there.
  final String? summary;

  /// An action belonging to the section itself — "Read label", "Add".
  final Widget? trailing;

  /// For `Scrollable.ensureVisible` when a correction lives in here.
  final Key? sectionKey;

  bool get _foldable => expanded != null;
  bool get _open => expanded ?? true;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;

    final Widget heading = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(title, style: context.text.sectionHeader),
              if (!_open && summary != null && summary!.isNotEmpty)
                Text(
                  summary!,
                  style: context.text.metadata.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
            ],
          ),
        ),
        ?trailing,
        if (_foldable)
          ExcludeSemantics(
            child: Icon(
              _open ? Icons.expand_less : Icons.expand_more,
              color: colors.textSecondary,
            ),
          ),
      ],
    );

    return Column(
      key: sectionKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (_foldable)
          Semantics(
            // Announced for what it does. `excludeSemantics` here would drop
            // the tap action along with the label, which the activatable
            // guard in test/app/a11y catches — so the gesture detector keeps
            // its own node and this only renames it.
            button: true,
            expanded: _open,
            label: summary == null || _open ? title : '$title. $summary',
            child: InkWell(
              onTap: () => onExpandedChanged?.call(!_open),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: HearthTouch.minTarget,
                ),
                child: ExcludeSemantics(child: heading),
              ),
            ),
          )
        else
          heading,
        AnimatedCrossFade(
          duration: A11y.motion(context, const Duration(milliseconds: 180)),
          crossFadeState: _open
              ? CrossFadeState.showFirst
              : CrossFadeState.showSecond,
          firstChild: Padding(
            padding: const EdgeInsets.only(top: HearthSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            ),
          ),
          secondChild: const SizedBox(width: double.infinity),
          // Without this the folded half is still laid out and still
          // measured, so a long hidden section goes on reserving its height.
          sizeCurve: Curves.easeOut,
        ),
      ],
    );
  }
}
