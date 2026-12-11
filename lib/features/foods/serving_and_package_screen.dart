import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/identity_line.dart';
import '../../app/widgets/labelled_field.dart';
import '../../domain/models/package_nutrition.dart';
import '../../domain/units/mass_display_mode.dart';
import '../../domain/units/unit.dart';
import 'food_draft.dart';
import 'multipack_screen.dart';
import 'serving_row.dart';

/// Serving sizes and what a package holds (spec §5.6, R9–R11; screens S07,
/// S32, S34).
///
/// Its own screen rather than two more sections on the editor, for the reason
/// S06 exists at all: the editor's job is the nutrition on the label, and a
/// package relationship is a different question asked at a different time —
/// usually once, when the food is first entered, and never again. F14's
/// finding was that setup came before the task; this is where the setup went.
///
/// It edits a copy and hands it back. Nothing here saves the food, which the
/// footer says in as many words: somebody who opened this to check a figure
/// and backed out must not discover later that they committed a conversion
/// (CLAUDE.md rule 4).
class ServingAndPackageScreen extends ConsumerStatefulWidget {
  const ServingAndPackageScreen({
    required this.draft,
    this.showErrors = false,
    super.key,
  });

  final FoodDraft draft;

  /// Whether a save has already been refused, which is what turns "confirm
  /// these to use them" into "confirm these before saving".
  final bool showErrors;

  @override
  ConsumerState<ServingAndPackageScreen> createState() =>
      _ServingAndPackageScreenState();
}

class _ServingAndPackageScreenState
    extends ConsumerState<ServingAndPackageScreen> {
  late FoodDraft _draft = widget.draft;

  /// Where a refused save sends somebody, when what refused it was an
  /// unconfirmed package relationship rather than a field.
  final GlobalKey _packageKey = GlobalKey();

  /// Starts as the caller's answer and is this screen's from then on:
  /// confirming the relationship here settles what the refused save was
  /// complaining about, so the wording should stop insisting.
  late bool _showErrors = widget.showErrors;

  Map<String, List<Unit>> get _units => servingUnitsByGroup;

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
        title: Text('Serving & package', style: context.text.sectionHeader),
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              // The same reason the editor gives: a lazy list has no element
              // for a row below the fold, and nothing can scroll to a widget
              // that does not exist.
              child: SingleChildScrollView(
                key: const Key('serving-package-scroll'),
                padding: EdgeInsets.all(gutter),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (_draft.name.trim().isNotEmpty) ...<Widget>[
                      IdentityLine(
                        icon: Icons.restaurant_outlined,
                        name: _draft.name.trim(),
                      ),
                      const SizedBox(height: HearthSpacing.lg),
                    ],
                    ..._servings(context),
                    const SizedBox(height: HearthSpacing.xl),
                    ..._leadWith(context),
                    const SizedBox(height: HearthSpacing.xl),
                    ..._package(context),
                  ],
                ),
              ),
            ),
            _footer(context),
          ],
        ),
      ),
    );
  }

  List<Widget> _servings(BuildContext context) => <Widget>[
    Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: HearthSpacing.sm,
      children: <Widget>[
        Text('Serving sizes', style: context.text.sectionHeader),
        TextButton.icon(
          onPressed: () => setState(
            () => _draft = _draft.copyWith(
              servings: <ServingDraft>[
                ..._draft.servings,
                // A stable id from the moment the row exists: a package
                // relationship points at it, and so can the lead-with
                // choice below.
                ServingDraft(id: const Uuid().v4()),
              ],
            ),
          ),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Add'),
        ),
      ],
    ),
    const SizedBox(height: HearthSpacing.sm),
    for (int i = 0; i < _draft.servings.length; i++)
      Padding(
        padding: const EdgeInsets.only(bottom: HearthSpacing.md),
        child: ServingRow(
          key: ValueKey<String>(_draft.servings[i].id ?? 'row-$i'),
          serving: _draft.servings[i],
          units: _units,
          amountError: _draft.servings[i].isTouched
              ? _draft.servings[i].amountProblem
              : null,
          canRemove: _draft.servings.length > 1,
          onChanged: (ServingDraft updated) => setState(() {
            final List<ServingDraft> next = <ServingDraft>[..._draft.servings];
            next[i] = updated;
            _draft = _draft.copyWith(servings: next);
          }),
          onRemove: () => setState(() {
            final String? gone = _draft.servings[i].id;
            final List<ServingDraft> next = <ServingDraft>[..._draft.servings]
              ..removeAt(i);
            _draft = _draft.copyWith(
              servings: next,
              // A choice that pointed at this row goes with it, rather than
              // becoming an id naming nothing.
              preferredServingId: _draft.preferredServingId == gone
                  ? null
                  : _draft.preferredServingId,
            );
          }),
        ),
      ),
  ];

  /// Which serving a screen leads with (spec §5.6, F08).
  ///
  /// Never by reordering the rows: the first one is the baseline every
  /// recorded portion was divided by, and moving it would restate meals
  /// already logged. This changes the display and nothing else.
  List<Widget> _leadWith(BuildContext context) {
    final List<ServingDraft> choosable = <ServingDraft>[
      for (final ServingDraft s in _draft.servings)
        if ((s.id ?? '').isNotEmpty && s.amountValue != null) s,
    ];
    if (choosable.length < 2) return const <Widget>[];
    final String? value =
        choosable.any((ServingDraft s) => s.id == _draft.preferredServingId)
        ? _draft.preferredServingId
        : null;
    return <Widget>[
      Text('Show nutrition first for', style: context.text.label),
      const SizedBox(height: HearthSpacing.xs),
      DropdownButtonFormField<String?>(
        key: const Key('preferred-serving'),
        initialValue: value,
        isExpanded: true,
        style: context.text.body.copyWith(color: context.colors.textPrimary),
        dropdownColor: context.colors.surfaceElevated,
        items: <DropdownMenuItem<String?>>[
          DropdownMenuItem<String?>(
            child: Text('${choosable.first.label} (as entered)'),
          ),
          for (final ServingDraft s in choosable.skip(1))
            DropdownMenuItem<String?>(value: s.id, child: Text(s.label)),
        ],
        onChanged: (String? id) =>
            setState(() => _draft = _draft.copyWith(preferredServingId: id)),
      ),
      const SizedBox(height: HearthSpacing.xs),
      Text(
        'Changes what this food leads with. The first serving stays the one '
        'portions are measured against, so nothing already logged moves.',
        style: context.text.metadata.copyWith(color: context.colors.textMuted),
      ),
    ];
  }

  /// What a package holds, and how that relates to a serving
  /// (spec R9-R11, screens S09, S32, S34).
  List<Widget> _package(BuildContext context) => <Widget>[
    // Shared with shopping and nutrition (spec R10): one field for
    // how much comes in a package, not a copy each screen edits
    // independently.
    Text('Package & nutrition', style: context.text.sectionHeader),
    const SizedBox(height: HearthSpacing.xs),
    Text(
      'How much a package holds and how that '
      'relates to a nutrition serving above. Package and serving '
      'labels keep their own printed units either way.',
      style: context.text.metadata.copyWith(color: context.colors.textMuted),
    ),
    const SizedBox(height: HearthSpacing.sm),
    ..._relationChooser(context),
    const SizedBox(height: HearthSpacing.md),
    ..._basisChooser(context),
    const SizedBox(height: HearthSpacing.md),
    if (_draft.packageEquivalence == PackageEquivalence.multipack)
      ..._multipackLink(context)
    else
      ..._packageFields(context),
    const SizedBox(height: HearthSpacing.xxl),
    const SizedBox(height: HearthSpacing.lg),
    ..._weightDisplay(context),
  ];

  /// Which of the five relationships the package fields are describing
  /// (spec §4, contract 2; review F10).
  ///
  /// F10's finding was that this screen looked general and was not: it could
  /// state a weighed package against a volume serving and nothing else, so a
  /// 16 oz bag of 28 g servings met an empty dropdown and no way to say what
  /// the bag held. Asking which shape first is what lets every field below
  /// ask for the right thing.
  List<Widget> _relationChooser(BuildContext context) => <Widget>[
    Text('What this package holds', style: context.text.label),
    const SizedBox(height: HearthSpacing.xs),
    DropdownButtonFormField<PackageEquivalence>(
      key: const Key('package-equivalence'),
      initialValue: _draft.packageEquivalence,
      isExpanded: true,
      style: context.text.body.copyWith(color: context.colors.textPrimary),
      dropdownColor: context.colors.surfaceElevated,
      items: <DropdownMenuItem<PackageEquivalence>>[
        for (final PackageEquivalence relation in PackageEquivalence.values)
          DropdownMenuItem<PackageEquivalence>(
            value: relation,
            child: Text(FoodDraft.labelForEquivalence(relation)),
          ),
      ],
      onChanged: (PackageEquivalence? relation) {
        if (relation == null) return;
        setState(
          () => _draft = _draft.withPackageField(packageEquivalence: relation),
        );
      },
    ),
  ];

  /// What state the two amounts were measured in (spec R9).
  ///
  /// Here rather than buried in a review note, because it is a fact about the
  /// label somebody is holding. Saying "drained" records a true thing and
  /// deliberately does not make it convert: the front weight includes the
  /// liquid, and no amount of confirming changes that.
  List<Widget> _basisChooser(BuildContext context) => <Widget>[
    Text('Measured', style: context.text.label),
    const SizedBox(height: HearthSpacing.xs),
    DropdownButtonFormField<PackageNutritionBasis>(
      key: const Key('package-basis'),
      initialValue: _draft.packageBasis,
      isExpanded: true,
      style: context.text.body.copyWith(color: context.colors.textPrimary),
      dropdownColor: context.colors.surfaceElevated,
      items: const <DropdownMenuItem<PackageNutritionBasis>>[
        DropdownMenuItem<PackageNutritionBasis>(
          value: PackageNutritionBasis.asPackaged,
          child: Text('As packaged'),
        ),
        DropdownMenuItem<PackageNutritionBasis>(
          value: PackageNutritionBasis.drained,
          child: Text('Drained'),
        ),
        DropdownMenuItem<PackageNutritionBasis>(
          value: PackageNutritionBasis.cooked,
          child: Text('Cooked, from a package sold dry'),
        ),
        DropdownMenuItem<PackageNutritionBasis>(
          value: PackageNutritionBasis.dry,
          child: Text('Dry, from a package sold cooked'),
        ),
      ],
      onChanged: (PackageNutritionBasis? basis) {
        if (basis == null) return;
        setState(() => _draft = _draft.withPackageField(packageBasis: basis));
      },
    ),
    if (_draft.packageBasis != PackageNutritionBasis.asPackaged) ...<Widget>[
      const SizedBox(height: HearthSpacing.xs),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            Icons.info_outline,
            size: 16,
            color: context.colors.textSecondary,
          ),
          const SizedBox(width: HearthSpacing.xs),
          Expanded(
            child: Text(
              'Kept and shown as you measured it. A package weight that '
              'includes liquid cannot state this amount, so it is not used '
              'to work out other portions.',
              style: context.text.metadata.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    ],
  ];

  /// The way into S35, for the one shape whose questions are different
  /// enough to be asked somewhere else.
  List<Widget> _multipackLink(BuildContext context) => <Widget>[
    Text(
      'A multipack is asked about separately: one inner container, and how '
      'many of them the outer pack holds.',
      style: context.text.metadata.copyWith(color: context.colors.textMuted),
    ),
    const SizedBox(height: HearthSpacing.sm),
    Align(
      alignment: Alignment.centerLeft,
      child: FilledButton.tonal(
        key: const Key('open-multipack'),
        onPressed: () async {
          final FoodDraft? next = await Navigator.of(context).push<FoodDraft>(
            MaterialPageRoute<FoodDraft>(
              builder: (BuildContext _) => MultipackScreen(draft: _draft),
            ),
          );
          if (next != null && mounted) setState(() => _draft = next);
        },
        child: Text(
          _draft.originalPackageNutrition?.relation ==
                  PackageEquivalence.multipack
              ? 'Edit the multipack'
              : 'Set up the multipack',
        ),
      ),
    ),
    if (_draft.packageNutritionPreview case final String preview) ...<Widget>[
      const SizedBox(height: HearthSpacing.xs),
      Text(
        preview,
        style: context.text.body.copyWith(color: context.colors.textSecondary),
      ),
    ],
    // Said here as well as on S35. Somebody who switched an existing weighed
    // package to "a multipack" leaves a pack size in ounces behind it, and
    // without this the only sign would be Save refusing later.
    if (_draft.hasEnteredPackageFields)
      if (_draft.packageNutritionError case final String message)
        Padding(
          padding: const EdgeInsets.only(top: HearthSpacing.xs),
          child: Text(
            message,
            style: context.text.metadata.copyWith(color: context.colors.error),
          ),
        ),
    if (_draft.originalPackageNutrition != null ||
        _draft.hasEnteredPackageFields)
      Padding(
        padding: const EdgeInsets.only(top: HearthSpacing.xs),
        child: TextButton(
          onPressed: () =>
              setState(() => _draft = _draft.clearPackageNutrition()),
          child: const Text('Remove package/nutrition link'),
        ),
      ),
  ];

  List<Widget> _packageFields(BuildContext context) => <Widget>[
    LabelledField(
      label: 'Package amount',
      value: _draft.packSize,
      hint: _draft.packageAmountHint,
      onChanged: (String v) =>
          setState(() => _draft = _draft.copyWith(packSize: v)),
    ),
    const SizedBox(height: HearthSpacing.md),
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        LabelledField(
          label: _draft.packageEquivalence == PackageEquivalence.namedCount
              ? 'Pieces per package'
              : 'Servings per package',
          value: _draft.servingsPerPackage,
          hint: '2',
          keyboardType: TextInputType.text,
          onChanged: (String v) => setState(
            () => _draft = _draft.withPackageField(servingsPerPackage: v),
          ),
        ),
        const SizedBox(height: HearthSpacing.md),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Nutrition serving',
              style: context.text.metadata.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
            const SizedBox(height: HearthSpacing.xs),
            // The rows this relationship can actually anchor to, which is
            // F10 stated as code: the list used to be volume-only whatever
            // the package was, so a bag of 28 g servings met an empty
            // dropdown -- not a hard question, a question with no answers.
            DropdownButtonFormField<String>(
              key: ValueKey('package-serving-${_draft.packageServingId}'),
              initialValue:
                  _draft.eligiblePackageServings.any(
                    (ServingDraft s) => s.id == _draft.packageServingId,
                  )
                  ? _draft.packageServingId
                  : null,
              isExpanded: true,
              style: context.text.body.copyWith(
                color: context.colors.textPrimary,
              ),
              dropdownColor: context.colors.surfaceElevated,
              hint: const Text('Choose a serving'),
              items: <DropdownMenuItem<String>>[
                for (final ServingDraft serving
                    in _draft.eligiblePackageServings)
                  DropdownMenuItem<String>(
                    value: serving.id,
                    child: Text(
                      serving.label.isEmpty ? 'serving' : serving.label,
                    ),
                  ),
              ],
              onChanged: (String? value) => setState(
                () => _draft = _draft.withPackageField(packageServingId: value),
              ),
            ),
            // Said rather than left as an empty list. A food with only
            // weighed rows and a volume-serving relationship selected has
            // nothing to offer here, and the fix is a serving row or a
            // different relationship -- neither of which an empty dropdown
            // suggests.
            if (_draft.eligiblePackageServings.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: HearthSpacing.xs),
                child: Text(
                  'No serving above is measured the way this relationship '
                  'needs. Add one, or choose a different relationship.',
                  style: context.text.metadata.copyWith(
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
    const SizedBox(height: HearthSpacing.sm),
    CheckboxListTile.adaptive(
      value: _draft.packageServingsApproximate,
      onChanged: (bool? on) => setState(
        () => _draft = _draft.withPackageField(
          packageServingsApproximate: on ?? false,
        ),
      ),
      title: Text(
        'About (an approximate printed count)',
        style: context.text.body,
      ),
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
    ),
    if (_draft.packageNutritionPreview case final String preview) ...<Widget>[
      const SizedBox(height: HearthSpacing.xs),
      Text(
        _draft.packageServingsApproximate
            ? '$preview  ·  approximate conversion from package '
                  'label'
            : preview,
        style: context.text.body.copyWith(color: context.colors.textSecondary),
      ),
    ],
    if (_draft.packageNutritionUnitPreview case final String equivalence)
      Text(
        equivalence,
        style: context.text.body.copyWith(color: context.colors.textSecondary),
      ),
    // Not held back until Save: a field nobody can act on is
    // worth saying so about while it is still on screen.
    if (_draft.packageNutritionError case final String message)
      Padding(
        padding: const EdgeInsets.only(top: HearthSpacing.xs),
        child: Text(
          message,
          style: context.text.metadata.copyWith(color: context.colors.error),
        ),
      ),
    // The review step, said plainly and done here rather than as a
    // side effect of Save (spec R10). Until it is pressed, what is
    // typed is not what the food uses.
    if (_draft.packageNutritionNeedsConfirmation ||
        (_draft.hasStalePackageNutrition &&
            _draft.packageNutritionError == null)) ...<Widget>[
      const SizedBox(height: HearthSpacing.xs),
      Text(
        key: _packageKey,
        _showErrors
            ? 'Not used yet - confirm these package servings, or '
                  'remove the link, before saving.'
            : 'Not used yet - confirm these package servings to '
                  'use them.',
        style: context.text.metadata.copyWith(color: context.colors.error),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.tonal(
          onPressed: () {
            final FoodDraft confirmed = _draft.confirmPackageNutrition();
            if (identical(confirmed, _draft)) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'These package details cannot form a conversion. Correct the amounts or remove the link.',
                  ),
                ),
              );
              return;
            }
            setState(() {
              _draft = confirmed;
              _showErrors = false;
            });
          },
          child: Text(
            _draft.originalPackageNutrition == null
                ? 'Use package servings'
                : 'Confirm package servings',
          ),
        ),
      ),
    ] else if (_draft.originalPackageNutrition?.isValid == true &&
        !_draft.hasStalePackageNutrition)
      Padding(
        padding: const EdgeInsets.only(top: HearthSpacing.xs),
        child: Text(
          (_draft != widget.draft)
              ? 'Package servings confirmed. Save to apply.'
              : 'Package servings in use.',
          style: context.text.metadata.copyWith(
            color: context.colors.textMuted,
          ),
        ),
      ),
    if (_draft.packageNutritionNeedsConfirmation)
      Text(
        'Confirm here, then Save the food to apply changes.',
        style: context.text.metadata.copyWith(color: context.colors.textMuted),
      ),
    // Both facts are kept as entered; this only says they differ.
    if (_draft.packageDensityConflictNote case final String note)
      Padding(
        padding: const EdgeInsets.only(top: HearthSpacing.xs),
        child: Text(
          note,
          style: context.text.metadata.copyWith(
            color: context.colors.textSecondary,
          ),
        ),
      ),
    if (_draft.hasStalePackageNutrition) ...<Widget>[
      const SizedBox(height: HearthSpacing.xs),
      Text(
        'Check package servings -- the package or serving has '
        'changed since this was confirmed.',
        style: context.text.metadata.copyWith(color: context.colors.error),
      ),
    ],
    for (final String note in _draft.packageReviewNotes)
      Padding(
        padding: const EdgeInsets.only(top: HearthSpacing.xs),
        child: Text(
          note,
          style: context.text.metadata.copyWith(
            color: context.colors.textMuted,
          ),
        ),
      ),
    if (_draft.packageReviewNotes.any(
      (String n) => n.contains('needs manual confirmation'),
    ))
      CheckboxListTile.adaptive(
        value: _draft.packageBasisAcknowledged,
        onChanged: (bool? on) => setState(
          () => _draft = _draft.copyWith(packageBasisAcknowledged: on ?? false),
        ),
        title: Text(
          'The package and this serving describe the same '
          'preparation',
          style: context.text.body,
        ),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
      ),
    if (_draft.originalPackageNutrition != null ||
        _draft.hasEnteredPackageFields)
      Padding(
        padding: const EdgeInsets.only(top: HearthSpacing.xs),
        child: TextButton(
          onPressed: () =>
              setState(() => _draft = _draft.clearPackageNutrition()),
          child: const Text('Remove package/nutrition link'),
        ),
      ),
  ];

  List<Widget> _weightDisplay(BuildContext context) => <Widget>[
    Text(
      'Weight display',
      style: context.text.metadata.copyWith(
        color: context.colors.textSecondary,
      ),
    ),
    const SizedBox(height: HearthSpacing.xs),
    DropdownButtonFormField<MassDisplayMode>(
      initialValue: _draft.massDisplayMode,
      isExpanded: true,
      style: context.text.body.copyWith(color: context.colors.textPrimary),
      dropdownColor: context.colors.surfaceElevated,
      items: const <DropdownMenuItem<MassDisplayMode>>[
        DropdownMenuItem<MassDisplayMode>(
          value: MassDisplayMode.automatic,
          child: Text('Automatic'),
        ),
        DropdownMenuItem<MassDisplayMode>(
          value: MassDisplayMode.ounces,
          child: Text('Ounces'),
        ),
        DropdownMenuItem<MassDisplayMode>(
          value: MassDisplayMode.weight,
          child: Text('Weight (oz/lb)'),
        ),
      ],
      onChanged: (MassDisplayMode? value) {
        if (value == null) return;
        setState(() => _draft = _draft.copyWith(massDisplayMode: value));
      },
    ),
    const SizedBox(height: HearthSpacing.xs),
    Text(
      'Used for recipe and shopping totals. Package labels keep '
      'their own units.',
      style: context.text.metadata.copyWith(color: context.colors.textMuted),
    ),
    const SizedBox(height: HearthSpacing.lg),
  ];

  Widget _footer(BuildContext context) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      color: context.colors.surface,
      border: Border(top: BorderSide(color: context.colors.outline)),
    ),
    padding: const EdgeInsets.all(HearthSpacing.md),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_draft),
          child: const Text('Use these portions'),
        ),
        const SizedBox(height: HearthSpacing.xs),
        // Said out loud, because the alternative is somebody discovering it
        // afterwards. Nothing on this screen writes a food.
        Text(
          'Reviewing portions does not save the food yet.',
          style: context.text.metadata.copyWith(
            color: context.colors.textMuted,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );
}
