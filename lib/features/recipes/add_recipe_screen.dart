import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/screen_title.dart';

/// Which way a recipe comes in, asked before any of them shows its fields
/// (screen S11, spec §5.2, §5.3; review F14, F18).
///
/// The import screen used to ask all of them at once: a picture strip, a link
/// field, a paste box and a notes box, stacked down one page, before anybody
/// had said which one they were doing. F18's finding was that this reads as
/// maintenance rather than as a task — and the cost is not only reading, it
/// is that three of the four fields are irrelevant to whatever you came to
/// do, and nothing says so.
///
/// So the question is asked first and only the chosen method's fields are
/// shown. Nothing here is hidden or disabled when the server is unreachable:
/// each destination explains its own unavailability in its own words, and a
/// greyed-out row with no reason is worse than a row that tells you why.
class AddRecipeScreen extends StatelessWidget {
  const AddRecipeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final double gutter = MediaQuery.sizeOf(context).width >= 840
        ? HearthSpacing.gutterExpanded
        : HearthSpacing.gutterCompact;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        title: Text('Homemade recipe', style: context.text.sectionHeader),
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.all(gutter),
          children: <Widget>[
            const ScreenTitle('Add a recipe'),
            const SizedBox(height: HearthSpacing.xs),
            Text(
              'Something you make at home.',
              style: context.text.body.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: HearthSpacing.lg),
            for (final _Way way in _homemade)
              _WayRow(way: way, key: Key('add-recipe-${way.id}')),
            const SizedBox(height: HearthSpacing.md),
            // Said once, here, rather than on each of the three import
            // screens: nothing an extraction produces is written without
            // somebody reading it first (CLAUDE.md rule 4).
            Text(
              "Imported recipes always open for review before they're saved.",
              style: context.text.metadata.copyWith(color: colors.textMuted),
            ),
            const SizedBox(height: HearthSpacing.xl),
            // A meal you ordered is a different act that produces a recipe
            // anyway (spec §5.2), so it keeps its way in -- below the line,
            // because this screen is about the things you cook.
            Divider(color: colors.outline, height: 1),
            const SizedBox(height: HearthSpacing.md),
            Text('Ate out instead?', style: context.text.sectionHeader),
            const SizedBox(height: HearthSpacing.xs),
            const _WayRow(way: _eatOut, key: Key('add-recipe-eat-out')),
          ],
        ),
      ),
    );
  }
}

/// One way a recipe gets in.
class _Way {
  const _Way({
    required this.id,
    required this.label,
    required this.blurb,
    required this.path,
  });

  final String id;
  final String label;
  final String blurb;
  final String path;
}

/// Typing first: a recipe out of your own head is still the common case.
const List<_Way> _homemade = <_Way>[
  _Way(
    id: 'write',
    label: 'Write or paste a recipe',
    blurb: 'Start with ingredients and directions.',
    path: '/recipe/new',
  ),
  _Way(
    id: 'link',
    label: 'Import from a link',
    blurb: "Paste the recipe's web address.",
    path: '/recipe/import/link',
  ),
  _Way(
    id: 'photos',
    label: 'Import photos or screenshots',
    blurb: 'Combine several pictures into one recipe.',
    path: '/recipe/import/photos',
  ),
  _Way(
    id: 'ai',
    label: 'Create with AI',
    blurb: 'Describe a meal, then review the draft.',
    path: '/recipe/write',
  ),
];

const _Way _eatOut = _Way(
  id: 'eat-out',
  label: 'Build what you ordered',
  blurb: 'From a restaurant menu.',
  path: '/recipe/eat-out',
);

/// One tappable row: what it does, what that means, and a chevron.
///
/// A `ListTile` would do most of this, and does one thing wrong at three
/// times the text: it keeps title and subtitle on fixed lines and clips. This
/// lets both wrap, which is what the review's reflow rule asks for.
class _WayRow extends StatelessWidget {
  const _WayRow({required this.way, super.key});

  final _Way way;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Semantics(
      button: true,
      label: '${way.label}. ${way.blurb}',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => context.push(way.path),
        child: Container(
          constraints: const BoxConstraints(minHeight: HearthTouch.minTarget),
          padding: const EdgeInsets.symmetric(vertical: HearthSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Text(way.label, style: context.text.sectionHeader),
                  ),
                  const SizedBox(width: HearthSpacing.sm),
                  Icon(
                    Icons.chevron_right,
                    size: MediaQuery.textScalerOf(context).scale(20),
                    color: colors.accent,
                  ),
                ],
              ),
              const SizedBox(height: HearthSpacing.xs),
              Text(
                way.blurb,
                style: context.text.body.copyWith(color: colors.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
