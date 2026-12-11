import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/undo_snackbar.dart';
import '../../data/repositories/plan_repository.dart';
import '../../domain/planning/week_template.dart';

/// Naming a week worth having again (spec §5.6).
Future<String?> showSaveTemplateSheet(BuildContext context) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) => const _SaveSheet(),
    );

/// Choosing a saved week to put onto this one.
Future<WeekTemplate?> showApplyTemplateSheet(BuildContext context) =>
    showModalBottomSheet<WeekTemplate>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) => const _ApplySheet(),
    );

class _SaveSheet extends StatefulWidget {
  const _SaveSheet({
    this.title = 'Save this week',
    this.note =
        'Everything planned this week, kept by weekday so you can put it '
        'on another week later.',
    this.initialName = '',
    this.actionLabel = 'Save',
  });

  final String title;
  final String note;
  final String initialName;
  final String actionLabel;

  @override
  State<_SaveSheet> createState() => _SaveSheetState();
}

class _SaveSheetState extends State<_SaveSheet> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initialName,
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Sheet(
    title: widget.title,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          widget.note,
          style: context.text.metadata.copyWith(
            color: context.colors.textMuted,
          ),
        ),
        const SizedBox(height: HearthSpacing.lg),
        TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          style: context.text.body,
          decoration: const InputDecoration(
            labelText: 'Call it something',
            hintText: 'A good week',
          ),
          onSubmitted: (String value) => Navigator.of(context).pop(value),
        ),
        const SizedBox(height: HearthSpacing.lg),
        SizedBox(
          width: double.infinity,
          height: HearthTouch.minTarget,
          child: FilledButton(
            onPressed: () => Navigator.of(context).pop(_name.text),
            child: Text(widget.actionLabel),
          ),
        ),
      ],
    ),
  );
}

class _ApplySheet extends ConsumerWidget {
  const _ApplySheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<WeekTemplate>> saved = ref.watch(
      weekTemplatesProvider,
    );

    return _Sheet(
      title: 'Use a saved week',
      // Three states, not two. `.value ?? []` turned a read failure into
      // "no saved weeks yet" — an answer about the saved weeks given by
      // something that never managed to ask (review N06).
      child: switch (saved) {
        AsyncError(:final Object error) => _Unreadable(
          error: error,
          onRetry: () => ref.invalidate(weekTemplatesProvider),
        ),
        AsyncLoading() => const Padding(
          padding: EdgeInsets.symmetric(vertical: HearthSpacing.xl),
          child: Center(child: CircularProgressIndicator()),
        ),
        AsyncValue<List<WeekTemplate>>(:final List<WeekTemplate>? value)
            when value == null || value.isEmpty =>
          Text(
            'No saved weeks yet. Plan a week you like, then save it from '
            'this menu — “Save this week to use again”.',
            style: context.text.body.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        AsyncValue<List<WeekTemplate>>(:final List<WeekTemplate> value) =>
          _SavedWeeks(templates: value),
      },
    );
  }
}

/// What the sheet is when the saved weeks could not be read.
class _Unreadable extends StatelessWidget {
  const _Unreadable({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Row(
        children: <Widget>[
          Icon(
            Icons.error_outline,
            size: 20,
            color: context.colors.textSecondary,
            semanticLabel: 'Could not be read',
          ),
          const SizedBox(width: HearthSpacing.sm),
          Expanded(
            child: Text(
              'Your saved weeks could not be read.',
              style: context.text.body,
            ),
          ),
        ],
      ),
      const SizedBox(height: HearthSpacing.xs),
      Text(
        'Nothing has been lost — this is a read, not a write.',
        style: context.text.metadata.copyWith(color: context.colors.textMuted),
      ),
      const SizedBox(height: HearthSpacing.md),
      FilledButton(onPressed: onRetry, child: const Text('Try again')),
    ],
  );
}

/// The saved weeks, each with what it holds and what can be done to it.
class _SavedWeeks extends ConsumerWidget {
  const _SavedWeeks({required this.templates});

  final List<WeekTemplate> templates;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Scrolls. A dozen saved weeks at three times the text ran off the
    // bottom of the sheet with no way to reach the last of them (review
    // N06). The height is the sheet's to decide; this only has to be
    // scrollable within it.
    return ListView(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      children: <Widget>[
        for (final WeekTemplate template in templates)
          _SavedWeekRow(template: template),
      ],
    );
  }
}

class _SavedWeekRow extends ConsumerWidget {
  const _SavedWeekRow({required this.template});

  final WeekTemplate template;

  /// What this week will put on the one you are looking at.
  ///
  /// Said before it happens rather than counted afterwards: applying is
  /// additive and lands on days that may already have meals, so the number
  /// and the days are the review (review N06, spec §5.3).
  String get _summary {
    final Set<int> weekdays = <int>{
      for (final TemplateEntry entry in template.entries) entry.weekday,
    };
    final int meals = template.entries.length;
    return '$meals ${meals == 1 ? 'meal' : 'meals'} across '
        '${weekdays.length} ${weekdays.length == 1 ? 'day' : 'days'}';
  }

  Future<void> _rename(BuildContext context, WidgetRef ref) async {
    final String? name = await showRenameTemplateSheet(context, template);
    if (name == null || name.trim().isEmpty) return;
    await ref
        .read(planRepositoryProvider)
        .putTemplate(
          WeekTemplate(
            id: template.id,
            name: name,
            entries: template.entries,
            updatedAt: template.updatedAt,
          ),
        );
    ref.invalidate(weekTemplatesProvider);
  }

  Future<void> _forget(BuildContext context, WidgetRef ref) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final PlanRepository repository = ref.read(planRepositoryProvider);
    await repository.deleteTemplate(template.id);
    ref.invalidate(weekTemplatesProvider);
    // A week somebody spent an evening planning, removed by one tap on an
    // icon. `putTemplate` puts back the same week, id included, rather
    // than a copy of it.
    showUndoSnackBar(
      messenger,
      message: 'Forgot “${template.name}”.',
      onUndo: () async {
        await repository.putTemplate(template);
        ref.invalidate(weekTemplatesProvider);
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(template.name, style: context.text.body),
    subtitle: Text(
      _summary,
      style: context.text.metadata.copyWith(color: context.colors.textMuted),
    ),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        IconButton(
          onPressed: () => _rename(context, ref),
          tooltip: 'Rename ${template.name}',
          icon: const Icon(Icons.edit_outlined),
        ),
        IconButton(
          onPressed: () => _forget(context, ref),
          tooltip: 'Forget ${template.name}',
          icon: const Icon(Icons.delete_outline),
        ),
      ],
    ),
    onTap: () => Navigator.of(context).pop(template),
  );
}

/// Renaming a saved week.
Future<String?> showRenameTemplateSheet(
  BuildContext context,
  WeekTemplate template,
) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (BuildContext context) => _SaveSheet(
    title: 'Rename this saved week',
    note: 'The meals in it do not change.',
    initialName: template.name,
    actionLabel: 'Rename',
  ),
);

class _Sheet extends StatelessWidget {
  const _Sheet({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      // Material rather than a DecoratedBox: a ListTile paints its background
      // and its tap ink onto the nearest Material ancestor, so a coloured box
      // in between hides the splash entirely. Flutter asserts on it, and a
      // widget test caught it before the device did.
      child: Material(
        color: context.colors.background,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(HearthRadius.xl),
        ),
        child: Padding(
          padding: const EdgeInsets.all(HearthSpacing.lg),
          // Bounded, with whatever is left over handed to the child. A
          // sheet whose content is as tall as its content happens to be
          // runs off the bottom of a small phone at three times the text,
          // and a RenderFlex overflow is not a scroll bar (review N06).
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.85,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: context.text.sectionHeader),
                const SizedBox(height: HearthSpacing.sm),
                Flexible(child: child),
                const SizedBox(height: HearthSpacing.md),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
