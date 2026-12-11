import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/error_summary.dart';
import '../../app/widgets/unsaved_work_guard.dart';
import '../../data/repositories/plan_repository.dart';
import '../../domain/planning/day_format.dart';
import '../../domain/planning/day_progress.dart';
import '../../domain/planning/target_schedule.dart';
import '../../domain/planning/week.dart';

/// Reviews this person's seven daily targets and where they apply (spec §5.6).
/// The opening week and account stay fixed until the sheet is dismissed.
Future<void> showMacroTargetsSheet(
  BuildContext context, {
  DateTime Function()? clock,
}) {
  final ProviderContainer container = ProviderScope.containerOf(
    context,
    listen: false,
  );
  final DateTime week = startOfWeek(container.read(selectedDateProvider));
  final String userId = container.read(currentUserIdProvider);
  final PlanRepository repository = container.read(planRepositoryProvider);
  final bool isCurrentWeek =
      week == startOfWeek(clock?.call() ?? DateTime.now());
  // A sheet is a screen, not part of the card it was opened from
  // (review N10).
  //
  // The action that opens this lives inside the day's `InkCard`, which
  // swaps the theme for its subtree — deliberately, and that swap is the
  // whole mechanism by which one dark card works in both modes.
  // `showModalBottomSheet` then captures the launching context's inherited
  // themes, also deliberately, so that a menu looks like the thing it came
  // from. Neither piece is wrong, and together they drew this entire sheet
  // in ink on a light-mode phone.
  //
  // The navigator's own context sits above every card, so its theme is the
  // app's. Taken here rather than inside the builder, whose context is the
  // one already carrying the capture.
  final ThemeData appTheme = Theme.of(Navigator.of(context).context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    constraints: BoxConstraints(
      maxWidth: 640,
      maxHeight: MediaQuery.sizeOf(context).height * 0.9,
    ),
    backgroundColor: Colors.transparent,
    builder: (BuildContext context) => Theme(
      data: appTheme,
      child: _MacroTargetsSheet(
        week: week,
        userId: userId,
        repository: repository,
        openedOnCurrentWeek: isCurrentWeek,
        clock: clock,
      ),
    ),
  );
}

/// The source of a week's targets, with a visible way to review them.
class TargetSourceAction extends StatelessWidget {
  const TargetSourceAction({
    super.key,
    required this.resolution,
    required this.hasTargets,
  });

  final ResolvedTargets? resolution;
  final bool hasTargets;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => showMacroTargetsSheet(context),
    // "Change ongoing targets" rather than "Using ongoing targets ·
    // Change": the dot was carrying a state and a verb at once, and this
    // is a button, so the verb belongs at the front where a screen reader
    // reaches it first. The brief rules out the dot either way.
    child: Text(
      resolution?.source == TargetSource.ongoing
          ? 'Change ongoing targets'
          : hasTargets
          ? 'Change this week’s targets'
          : 'Set targets',
    ),
  );
}

class _MacroTargetsSheet extends ConsumerStatefulWidget {
  const _MacroTargetsSheet({
    required this.week,
    required this.userId,
    required this.repository,
    required this.openedOnCurrentWeek,
    this.clock,
  });

  final DateTime week;
  final String userId;
  final PlanRepository repository;
  final bool openedOnCurrentWeek;
  final DateTime Function()? clock;

  @override
  ConsumerState<_MacroTargetsSheet> createState() => _MacroTargetsSheetState();
}

class _MacroTargetsSheetState extends ConsumerState<_MacroTargetsSheet> {
  final TextEditingController _kcal = TextEditingController();
  final TextEditingController _protein = TextEditingController();
  final TextEditingController _carbs = TextEditingController();
  final TextEditingController _fat = TextEditingController();

  // Blank means the Daily Value, not zero and not a prefilled daily value.
  final TextEditingController _fiber = TextEditingController();
  final TextEditingController _sodium = TextEditingController();
  final TextEditingController _cholesterol = TextEditingController();

  late final DateTime _week;
  late final String _userId;
  late final PlanRepository _repository;
  late final bool _openedOnCurrentWeek;
  ResolvedTargets? _initial;
  List<String> _savedText = <String>[];
  bool _useOngoing = true;
  bool _saving = false;
  String? _error;

  /// What a refused save objected to, and where (review N07).
  ///
  /// It used to be one sentence — "Enter a number of zero or more for each
  /// target" — drawn below the fields, which on a phone is below the fold.
  /// Pressing Save appeared to do nothing, and finding the offending field
  /// was the reader's job. [FormErrorSummary] is the app's existing answer
  /// to exactly that (F01); this is the third form to use it.
  List<FormProblem> _problems = <FormProblem>[];

  final Map<String, FocusNode> _focus = <String, FocusNode>{};

  FocusNode _focusFor(String label) => _focus.putIfAbsent(label, FocusNode.new);

  List<TextEditingController> get _controllers => <TextEditingController>[
    _kcal,
    _protein,
    _carbs,
    _fat,
    _fiber,
    _sodium,
    _cholesterol,
  ];

  DateTime get _now => widget.clock?.call() ?? DateTime.now();
  bool get _hasOngoing => _initial?.ongoingBoundary?.isStopped == false;
  bool get _accountMatches => ref.read(currentUserIdProvider) == _userId;
  bool get _dirty =>
      _savedText.length != _controllers.length ||
      <int>[for (int i = 0; i < _controllers.length; i++) i]
          .any((int i) => _controllers[i].text != _savedText[i]);

  String get _weekRange {
    final DateTime end = addDays(_week, 6);
    final String startYear = _week.year == end.year ? '' : ', ${_week.year}';
    return '${monthName(_week)} ${_week.day}$startYear – '
        '${monthName(end)} ${end.day}, ${end.year}';
  }

  @override
  void initState() {
    super.initState();
    _week = widget.week;
    _userId = widget.userId;
    _repository = widget.repository;
    _openedOnCurrentWeek = widget.openedOnCurrentWeek;
  }

  @override
  void dispose() {
    for (final FocusNode node in _focus.values) {
      node.dispose();
    }
    for (final TextEditingController controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _seed(ResolvedTargets resolution) {
    // A no-target answer is a completed load too. Refreshes, navigation and
    // account changes must never replace numbers the person has since typed.
    if (_initial != null ||
        resolution.userId != _userId ||
        resolution.weekStart != _week) {
      return;
    }
    _initial = resolution;
    final MacroTargets? existing = resolution.targets;
    if (existing != null) {
      final List<double?> values = <double?>[
        existing.kcal,
        existing.proteinG,
        existing.carbG,
        existing.fatG,
        existing.fiberG,
        existing.sodiumMg,
        existing.cholesterolMg,
      ];
      for (int i = 0; i < values.length; i++) {
        _controllers[i].text = values[i] == null ? '' : _trim(values[i]!);
      }
    }
    _savedText = _controllers.map((TextEditingController c) => c.text).toList();
    _useOngoing =
        _openedOnCurrentWeek &&
        (!_hasOngoing || resolution.source != TargetSource.exactWeek);
  }

  static String _trim(double value) =>
      value == value.roundToDouble() ? value.round().toString() : '$value';

  MacroTargets _enteredTargets() => MacroTargets(
    kcal: double.tryParse(_kcal.text.trim()) ?? 0,
    proteinG: double.tryParse(_protein.text.trim()) ?? 0,
    carbG: double.tryParse(_carbs.text.trim()) ?? 0,
    fatG: double.tryParse(_fat.text.trim()) ?? 0,
    fiberG: double.tryParse(_fiber.text.trim()),
    sodiumMg: double.tryParse(_sodium.text.trim()),
    cholesterolMg: double.tryParse(_cholesterol.text.trim()),
  );

  bool _canWrite({required bool ongoing}) {
    if (_saving) return false;
    if (!_accountMatches) {
      setState(
        () => _error =
            'The account changed. Close this sheet and '
            'reopen targets for the current account.',
      );
      return false;
    }
    if (ongoing && _week != startOfWeek(_now)) {
      setState(
        () => _error = _hasOngoing
            ? 'A new week has started. Choose This week only to save for '
                  'these dates, or reopen the current week to change ongoing targets.'
            : 'A new week has started. Turn off “Use these targets each new '
                  'week” to save for these dates, or reopen the current week.',
      );
      return false;
    }
    return _initial != null;
  }

  /// The fields, paired with what they are called on screen.
  ///
  /// The same order and the same labels the sheet draws them in, so a
  /// problem can name the field rather than the position.
  List<(TextEditingController, String)> get _labelled =>
      <(TextEditingController, String)>[
        (_kcal, 'kcal'),
        (_protein, 'Protein'),
        (_carbs, 'Carbs'),
        (_fat, 'Fat'),
        (_fiber, 'Fiber g'),
        (_sodium, 'Sodium mg'),
        (_cholesterol, 'Chol. mg'),
      ];

  /// Every field that cannot be saved, in the order they are read.
  ///
  /// A blank optional nutrient is not one of them: blank means the Daily
  /// Value, which is documented behaviour and must not become an error.
  List<FormProblem> _validate() => <FormProblem>[
    for (final (TextEditingController controller, String label) in _labelled)
      if (controller.text.trim().isNotEmpty)
        if (double.tryParse(controller.text.trim()) case final double? value
            when value == null || !value.isFinite || value < 0)
          FormProblem(
            // NaN and infinity parse: `double.tryParse('NaN')` returns a
            // double, not null. They are not numbers anybody can be asked
            // to eat, so they read as the same mistake as a word.
            message: value == null || !value.isFinite
                ? '$label needs a number. Leave an optional nutrient blank '
                      'to use its Daily Value.'
                : '$label must be zero or more.',
            fieldLabel: label,
            goTo: () => _focusFor(label).requestFocus(),
          ),
  ];

  Future<void> _save() async {
    if (!_canWrite(ongoing: _useOngoing)) return;
    final List<FormProblem> problems = _validate();
    if (problems.isNotEmpty) {
      setState(() {
        _problems = problems;
        _error = null;
      });
      // The first blocking field takes focus, which is also what scrolls it
      // into view. Working down from there is the reader's own order.
      problems.first.goTo();
      return;
    }
    setState(() => _problems = <FormProblem>[]);
    final MacroTargets targets = _enteredTargets();
    await _write(
      () => _useOngoing
          ? _repository.setOngoingTargets(_week, targets)
          : _repository.setTargets(_week, targets),
      error:
          'Targets could not be saved. Your changes are still here. '
          'Try again.',
    );
  }

  Future<void> _stop() async {
    if (!_canWrite(ongoing: true) || _dirty) return;
    await _write(
      () => _repository.stopOngoingTargets(_week),
      error:
          'Carry-forward could not be stopped. Your targets are still '
          'here. Try again.',
    );
  }

  Future<void> _write(
    Future<void> Function() action, {
    required String error,
  }) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
      if (!mounted) return;
      ref.invalidate(targetResolutionProvider);
      ref.invalidate(dayTargetResolutionProvider);
      ref.invalidate(dayTargetsProvider);
      Navigator.of(context).pop();
    } catch (_) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final bool sameAccount = ref.watch(currentUserIdProvider) == _userId;
    final AsyncValue<ResolvedTargets> loading = ref.watch(
      targetResolutionProvider(_week),
    );
    if (sameAccount) {
      if (loading.value case final ResolvedTargets resolution) {
        _seed(resolution);
      }
    }
    final bool editable = sameAccount && !_saving;
    final String? error = sameAccount
        ? _error
        : 'The account changed. Close this sheet and reopen targets for '
              'the current account.';

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Material(
        color: colors.background,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(HearthRadius.xl),
        ),
        child: SafeArea(
          child: ListView(
            key: const ValueKey<String>('macro-targets-editor'),
            shrinkWrap: true,
            padding: const EdgeInsets.all(HearthSpacing.lg),
            children: <Widget>[
              // "Daily targets", because that is what the numbers are
              // (review N15). "Weekly targets" described daily figures: the
              // week is the span they apply to, not the quantity they
              // measure, and the span now says so on its own line.
              Text('Daily targets', style: context.text.sectionHeader),
              const SizedBox(height: HearthSpacing.xs),
              Text('Applies to $_weekRange', style: context.text.body),
              const SizedBox(height: HearthSpacing.xxs),
              Text(
                'Private to you.',
                style: context.text.metadata.copyWith(color: colors.textMuted),
              ),
              if (_initial == null && sameAccount) ...<Widget>[
                const SizedBox(height: HearthSpacing.lg),
                if (loading.hasError) ...<Widget>[
                  const Text('Targets could not be loaded. Try again.'),
                  TextButton(
                    onPressed: () =>
                        ref.invalidate(targetResolutionProvider(_week)),
                    child: const Text('Retry'),
                  ),
                ] else
                  const Center(child: CircularProgressIndicator()),
              ],
              if (_initial != null && sameAccount) ...<Widget>[
                // Above the fields, which is the only place an explanation
                // of a refused save can be read — the old one sat under
                // them, below the fold on a phone (review N07, defect F01).
                if (_problems.isNotEmpty) ...<Widget>[
                  const SizedBox(height: HearthSpacing.lg),
                  FormErrorSummary(problems: _problems),
                ],
                const SizedBox(height: HearthSpacing.lg),
                if (_openedOnCurrentWeek && !_hasOngoing)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('Use these targets each new week'),
                    subtitle: const Text(
                      'Starts with these dates when you save.',
                    ),
                    value: _useOngoing,
                    onChanged: editable
                        ? (bool? value) =>
                              setState(() => _useOngoing = value ?? false)
                        : null,
                  )
                else if (_openedOnCurrentWeek) ...<Widget>[
                  Text(
                    _initial!.source == TargetSource.exactWeek
                        ? 'This week has its own targets. Ongoing targets are enabled.'
                        : 'Using ongoing targets.',
                    style: context.text.metadata.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                  RadioGroup<bool>(
                    groupValue: _useOngoing,
                    onChanged: (bool? value) {
                      if (editable && value != null) {
                        setState(() => _useOngoing = value);
                      }
                    },
                    child: Column(
                      children: <Widget>[
                        RadioListTile<bool>(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('This week only'),
                          value: false,
                          enabled: editable,
                        ),
                        RadioListTile<bool>(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('From this week onward'),
                          value: true,
                          enabled: editable,
                        ),
                      ],
                    ),
                  ),
                ] else
                  Text(
                    'Changes apply to these dates only. To change ongoing '
                    'targets, open the current week.',
                    style: context.text.metadata.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                const SizedBox(height: HearthSpacing.lg),
                _fields(<(TextEditingController, String)>[
                  (_kcal, 'kcal'),
                  (_protein, 'Protein'),
                  (_carbs, 'Carbs'),
                  (_fat, 'Fat'),
                ], editable: editable),
                const SizedBox(height: HearthSpacing.lg),
                Text('Fiber, sodium, cholesterol', style: context.text.body),
                const SizedBox(height: HearthSpacing.xxs),
                Text(
                  'Leave blank for the Daily Values — 28 g, 2,300 mg and '
                  '300 mg. Fiber is one to reach; the other two are budgets.',
                  style: context.text.metadata.copyWith(
                    color: colors.textMuted,
                  ),
                ),
                const SizedBox(height: HearthSpacing.sm),
                _fields(<(TextEditingController, String)>[
                  (_fiber, 'Fiber g'),
                  (_sodium, 'Sodium mg'),
                  (_cholesterol, 'Chol. mg'),
                ], editable: editable),
              ],
              if (error != null) ...<Widget>[
                const SizedBox(height: HearthSpacing.md),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: context.text.body.copyWith(color: colors.error),
                  ),
                ),
              ],
              const SizedBox(height: HearthSpacing.lg),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: HearthSpacing.sm,
                overflowSpacing: HearthSpacing.sm,
                children: <Widget>[
                  // `_dirty` was already tracked, for whether the ongoing
                  // boundary may be stopped — it just was not consulted on
                  // the way out, so seven typed targets went to one tap on
                  // Cancel or one back gesture (review N07, defect F01).
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () async {
                            if (!_dirty) {
                              Navigator.of(context).pop();
                              return;
                            }
                            if (await UnsavedWorkGuard.confirm(
                                  context,
                                  'these targets',
                                ) &&
                                context.mounted) {
                              Navigator.of(context).pop();
                            }
                          },
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: editable && _initial != null ? _save : null,
                    child: Text(_saving ? 'Saving…' : 'Save targets'),
                  ),
                ],
              ),
              if (sameAccount &&
                  _openedOnCurrentWeek &&
                  _hasOngoing) ...<Widget>[
                const SizedBox(height: HearthSpacing.xl),
                Text(
                  _dirty
                      ? 'Save your target changes before stopping carry-forward.'
                      : 'Keeps this week’s saved targets and any later '
                            'week-specific targets. Other later weeks will have no targets.',
                  style: context.text.metadata.copyWith(
                    color: colors.textMuted,
                  ),
                ),
                TextButton(
                  onPressed: editable && !_dirty ? _stop : null,
                  child: const Text('Stop carrying forward after this week'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _fields(
    List<(TextEditingController, String)> fields, {
    required bool editable,
  }) => LayoutBuilder(
    builder: (BuildContext context, BoxConstraints constraints) {
      final double scale = MediaQuery.textScalerOf(context).scale(16) / 16;
      final int columns = (constraints.maxWidth / (64 * scale)).floor().clamp(
        1,
        fields.length,
      );
      final double width =
          (constraints.maxWidth - HearthSpacing.sm * (columns - 1)) / columns;
      return Wrap(
        spacing: HearthSpacing.sm,
        runSpacing: HearthSpacing.md,
        children: <Widget>[
          for (final (TextEditingController controller, String label) in fields)
            SizedBox(
              width: width,
              child: _TargetField(
                controller: controller,
                label: label,
                focusNode: _focusFor(label),
                enabled: editable,
                onChanged: (_) => setState(() {
                  _error = null;
                  _problems = <FormProblem>[];
                }),
              ),
            ),
        ],
      );
    },
  );
}

class _TargetField extends StatelessWidget {
  const _TargetField({
    required this.controller,
    required this.label,
    required this.focusNode,
    required this.enabled,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final FocusNode focusNode;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      ExcludeSemantics(
        child: Text(
          label,
          style: context.text.metadata.copyWith(
            color: context.colors.textSecondary,
          ),
        ),
      ),
      const SizedBox(height: HearthSpacing.xs),
      Semantics(
        label: label,
        child: TextField(
          key: ValueKey<String>('target-$label'),
          controller: controller,
          focusNode: focusNode,
          enabled: enabled,
          onChanged: onChanged,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: context.text.body,
        ),
      ),
    ],
  );
}
