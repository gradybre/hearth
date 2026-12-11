import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../app/a11y/accessibility.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/identity_line.dart';
import '../../app/widgets/labelled_field.dart';
import '../../app/widgets/nutrition_line.dart';
import '../../domain/format/nutrition_qualification.dart';
import '../../domain/format/quantity_format.dart';
import '../../domain/models/package_nutrition.dart';
import '../../domain/parsing/amount_parser.dart';
import '../../domain/units/quantity.dart';
import '../../domain/units/unit.dart';
import 'food_draft.dart';
import 'serving_row.dart';

/// A box of six pots, said in the two facts it actually is (screen S35,
/// spec §4 contract 2, R9–R13).
///
/// Asked here rather than as three more fields on S07 because a multipack is
/// a different question with a different shape. Every other relationship
/// relates one measured package to one measured serving: *this much, divided
/// this many ways*. A multipack relates a **count** to a serving — one outer
/// pack holds six inner containers, and the inner container is the thing
/// anybody eats. S07's package-amount field asks "how much is in here", and
/// for a multipack there is no useful answer to that question in grams.
///
/// The review's own words are the rule the screen is built to: *distinguish
/// one pot from the outer pack; never call six pots one ordinary portion.*
/// So the two are separated on screen — "One inner container" above, "One
/// outer package" below — and the preview states both figures with their own
/// basis, rather than one number that could be read as either.
///
/// Like S07, it edits a copy and hands it back, and saves nothing. The
/// footer says so, because somebody who opened this to check a figure must
/// not discover later that they committed a conversion (CLAUDE.md rule 4).
class MultipackScreen extends StatefulWidget {
  const MultipackScreen({required this.draft, super.key});

  final FoodDraft draft;

  @override
  State<MultipackScreen> createState() => _MultipackScreenState();
}

class _MultipackScreenState extends State<MultipackScreen> {
  late FoodDraft _draft = _opened(widget.draft);

  /// The draft as this screen needs it: stated as a multipack, and with an
  /// inner container already picked when there is only one it could be.
  ///
  /// Preselecting the single eligible row is the handoff's rule — *never
  /// make the person choose from a dropdown with one item in it, and never
  /// from an empty one* — and here it also means somebody arriving from S07
  /// with an ordinary one-serving food sees the pack question straight away
  /// rather than a chooser answering itself.
  static FoodDraft _opened(FoodDraft draft) {
    FoodDraft next = draft.packageEquivalence == PackageEquivalence.multipack
        ? draft
        : draft.withPackageField(
            packageEquivalence: PackageEquivalence.multipack,
          );
    if (next.packageServingId == null) {
      final List<ServingDraft> eligible = next.eligiblePackageServings;
      if (eligible.length == 1) {
        next = next.withPackageField(packageServingId: eligible.single.id);
      }
    }
    return next;
  }

  /// The row standing for one inner container, if one has been named.
  ServingDraft? get _inner {
    for (final ServingDraft serving in _draft.servings) {
      if (serving.id != null && serving.id == _draft.packageServingId) {
        return serving;
      }
    }
    return null;
  }

  /// How many inner containers the outer pack holds, when that has been
  /// typed as something usable.
  double? get _count {
    final double? count = parseAmount(_draft.servingsPerPackage);
    return count != null && count.isFinite && count > 0 ? count : null;
  }

  /// The unit the outer pack is counted in.
  ///
  /// Generic on purpose. The pack holds six *of something*, and the word for
  /// that something is on the inner row, where somebody typed it. A pack
  /// counted in one of the five container words would be ambiguous in a
  /// recipe — "2 containers" could mean two pots or two boxes of six, and
  /// [Unit.namesAPackage] is what decides which — so the outer count stays a
  /// plain piece, and only a line written in packs reaches the relationship.
  Unit get _outerUnit {
    final Quantity? pack = _draft.resolvedPackSize;
    return pack != null && pack.kind == UnitKind.count
        ? (pack.preferredUnit ?? Units.piece)
        : Units.piece;
  }

  /// Writes the count, and the outer pack amount it implies.
  ///
  /// Both, because they are one fact. The relationship's package side is a
  /// count of inner containers, and S07's "package amount" field — which
  /// asks how much is in there, in grams — has nothing sensible to ask for a
  /// multipack. Typing six here is the whole of the answer.
  void _setCount(String text) {
    final double? count = parseAmount(text);
    final String packText = count == null || !count.isFinite || count <= 0
        ? ''
        : QuantityFormat.formatIn(Quantity.of(count, _outerUnit), _outerUnit);
    setState(() {
      _draft = _draft
          .withPackageField(servingsPerPackage: text)
          .copyWith(packSize: packText);
    });
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    // Past the reflow threshold the pinned footer stops being a footer and
    // starts being the screen: at three times the text on a 320pt phone it
    // left about two lines for the pack it was asking somebody to confirm.
    // So it joins the scroll instead, the same answer S34 reached.
    final bool reflow = A11y.scaleOf(context) >= A11y.reflowThreshold;
    final double gutter = MediaQuery.sizeOf(context).width >= 840
        ? HearthSpacing.gutterExpanded
        : HearthSpacing.gutterCompact;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        title: Text('Set up a multipack', style: context.text.sectionHeader),
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: SingleChildScrollView(
                key: const Key('multipack-scroll'),
                padding: EdgeInsets.all(gutter),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (_draft.name.trim().isNotEmpty) ...<Widget>[
                      IdentityLine(
                        icon: Icons.inventory_2_outlined,
                        name: _draft.name.trim(),
                      ),
                      const SizedBox(height: HearthSpacing.lg),
                    ],
                    ..._innerSection(context),
                    const SizedBox(height: HearthSpacing.xl),
                    ..._outerSection(context),
                    const SizedBox(height: HearthSpacing.lg),
                    ..._preview(context),
                    const SizedBox(height: HearthSpacing.lg),
                    // The sentence that keeps a multipack from becoming a
                    // way of logging six portions as one. It is the review's
                    // behaviour note said to the person doing it.
                    Text(
                      'A container and a whole pack are separate portions. A '
                      'different recipe or flavor needs its own food.',
                      style: context.text.metadata.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                    if (reflow) ...<Widget>[
                      const SizedBox(height: HearthSpacing.lg),
                      _actions(context),
                    ],
                  ],
                ),
              ),
            ),
            if (!reflow) _footer(context),
          ],
        ),
      ),
    );
  }

  /// One inner container: what it is, and what is in it.
  List<Widget> _innerSection(BuildContext context) {
    final List<ServingDraft> eligible = _draft.eligiblePackageServings;
    final ServingDraft? inner = _inner;
    return <Widget>[
      Text('One inner container', style: context.text.sectionHeader),
      const SizedBox(height: HearthSpacing.xs),
      Text(
        'The pot, bar or can somebody actually opens. Its nutrition is this '
        "food's nutrition.",
        style: context.text.metadata.copyWith(color: context.colors.textMuted),
      ),
      const SizedBox(height: HearthSpacing.sm),
      // Only asked when there is a real choice. One row and the question
      // answers itself; none and the answer is to add one, which the button
      // below does.
      if (eligible.length > 1) ...<Widget>[
        Text('Which serving is one container', style: context.text.label),
        const SizedBox(height: HearthSpacing.xs),
        DropdownButtonFormField<String>(
          key: ValueKey<String>('multipack-inner-${_draft.packageServingId}'),
          initialValue: inner?.id,
          isExpanded: true,
          style: context.text.body.copyWith(color: context.colors.textPrimary),
          dropdownColor: context.colors.surfaceElevated,
          hint: const Text('Choose a serving'),
          items: <DropdownMenuItem<String>>[
            for (final ServingDraft serving in eligible)
              DropdownMenuItem<String>(
                value: serving.id,
                child: Text(serving.label.isEmpty ? 'serving' : serving.label),
              ),
          ],
          onChanged: (String? id) => setState(
            () => _draft = _draft.withPackageField(packageServingId: id),
          ),
        ),
        const SizedBox(height: HearthSpacing.md),
      ],
      if (inner != null)
        ..._container(context, inner)
      else
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonal(
            key: const Key('multipack-add-container'),
            onPressed: () => setState(() {
              final String id = const Uuid().v4();
              _draft = _draft
                  .copyWith(
                    servings: <ServingDraft>[
                      ..._draft.servings,
                      ServingDraft(id: id),
                    ],
                  )
                  .withPackageField(packageServingId: id);
            }),
            child: const Text('Add the container'),
          ),
        ),
    ];
  }

  /// The container's own two facts and its calories, and only those.
  ///
  /// Not the whole serving row. The rest of a label's nutrition is entered
  /// on the food's own screen, where the label is being read from; repeating
  /// six fields here pushed the thing this screen exists to show — the two
  /// figures, side by side — below the fold on an ordinary phone, which is
  /// the defect the mockup avoided by asking for calories alone.
  List<Widget> _container(BuildContext context, ServingDraft inner) {
    final bool reflow = A11y.scaleOf(context) >= A11y.reflowThreshold;
    void edit(ServingDraft updated) => setState(() {
      _draft = _draft.copyWith(
        servings: <ServingDraft>[
          for (final ServingDraft s in _draft.servings)
            if (s.id == inner.id) updated else s,
        ],
      );
    });

    final Widget amount = LabelledField(
      label: 'One container is',
      value: inner.amount,
      hint: '170',
      keyboardType: TextInputType.text,
      errorText: inner.isTouched ? inner.amountProblem : null,
      onChanged: (String v) => edit(inner.copyWith(amount: v)),
    );
    final Widget unit = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('Measured in', style: context.text.label),
        const SizedBox(height: HearthSpacing.xs),
        DropdownButtonFormField<String>(
          key: const Key('multipack-unit'),
          initialValue: inner.unitId,
          isExpanded: true,
          style: context.text.body.copyWith(color: context.colors.textPrimary),
          dropdownColor: context.colors.surfaceElevated,
          items: <DropdownMenuItem<String>>[
            for (final MapEntry<String, List<Unit>> group
                in servingUnitsByGroup.entries)
              for (final Unit option in group.value)
                DropdownMenuItem<String>(
                  value: option.id,
                  child: Text(option.label.isEmpty ? 'item' : option.label),
                ),
          ],
          onChanged: (String? id) {
            if (id == null) return;
            edit(inner.copyWith(unitId: id));
          },
        ),
      ],
    );

    return <Widget>[
      if (reflow) ...<Widget>[
        amount,
        const SizedBox(height: HearthSpacing.md),
        unit,
      ] else
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(child: amount),
            const SizedBox(width: HearthSpacing.md),
            Expanded(child: unit),
          ],
        ),
      const SizedBox(height: HearthSpacing.md),
      LabelledField(
        label: 'Calories in one container',
        value: inner.kcal,
        hint: '100',
        keyboardType: TextInputType.text,
        onChanged: (String v) => edit(inner.copyWith(kcal: v)),
      ),
      const SizedBox(height: HearthSpacing.xs),
      Text(
        "The rest of the label's nutrition is entered on the food itself.",
        style: context.text.metadata.copyWith(color: context.colors.textMuted),
      ),
    ];
  }

  /// One outer package: how many of those it holds.
  List<Widget> _outerSection(BuildContext context) {
    final bool reflow = A11y.scaleOf(context) >= A11y.reflowThreshold;
    final Widget contains = _CountField(
      value: _draft.servingsPerPackage,
      onChanged: _setCount,
    );
    final Widget each = _EachIs(label: _inner?.label);
    return <Widget>[
      Text('One outer package', style: context.text.sectionHeader),
      const SizedBox(height: HearthSpacing.sm),
      if (reflow) ...<Widget>[
        contains,
        const SizedBox(height: HearthSpacing.md),
        each,
      ] else
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(child: contains),
            const SizedBox(width: HearthSpacing.md),
            Expanded(child: each),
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
    ];
  }

  /// What the two facts come to, stated as two figures with their own bases
  /// rather than one that could be read as either.
  List<Widget> _preview(BuildContext context) {
    final String? problem = _draft.hasEnteredPackageFields
        ? _draft.packageNutritionError
        : null;
    if (problem != null) {
      return <Widget>[
        Text(
          problem,
          key: const Key('multipack-problem'),
          style: context.text.metadata.copyWith(color: context.colors.error),
        ),
      ];
    }
    final ServingDraft? inner = _inner;
    final double? count = _count;
    final double? each = inner?.amountValue;
    if (inner == null || count == null || each == null) {
      return <Widget>[
        Text(
          'Fill in one container and how many the pack holds, and the two '
          'figures appear here.',
          style: context.text.metadata.copyWith(
            color: context.colors.textMuted,
          ),
        ),
      ];
    }
    final double perContainer = parseAmount(inner.kcal) ?? 0;
    final double whole = count * each;
    final String wholeAmount = whole.isFinite
        ? QuantityFormat.formatIn(Quantity.of(whole, inner.unit), inner.unit)
        : '';
    final bool approximate = _draft.packageServingsApproximate;
    return <Widget>[
      Container(
        key: const Key('multipack-preview'),
        decoration: BoxDecoration(
          color: context.colors.surfaceElevated,
          border: Border(
            left: BorderSide(color: context.colors.accent, width: 3),
          ),
        ),
        padding: const EdgeInsets.all(HearthSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '1 pack = ${writeAmount(count)} × ${inner.label}',
              style: context.text.body.copyWith(
                color: context.colors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: HearthSpacing.sm),
            NutritionLine(
              figure: _round(perContainer),
              basis: 'per ${inner.label}',
              emphasis: NutritionEmphasis.quiet,
            ),
            const SizedBox(height: HearthSpacing.xs),
            NutritionLine(
              // The digits, plain. The `≈` used to be written in here by
              // hand *and* declared again through `approximate:` — one
              // fact in two places (review N03).
              figure: _round(perContainer * count),
              basis: wholeAmount.isEmpty
                  ? 'per whole pack'
                  : 'per whole pack ($wholeAmount)',
              qualification: QualifiedFigure(
                perContainer * count,
                caveats: approximate
                    ? const <NutritionCaveat>{
                        NutritionCaveat.approximatePackage,
                      }
                    : const <NutritionCaveat>{},
              ),
              emphasis: NutritionEmphasis.quiet,
            ),
          ],
        ),
      ),
    ];
  }

  Widget _footer(BuildContext context) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      color: context.colors.surface,
      border: Border(top: BorderSide(color: context.colors.outline)),
    ),
    padding: const EdgeInsets.all(HearthSpacing.md),
    child: _actions(context),
  );

  Widget _actions(BuildContext context) {
    final bool ready =
        _draft.hasEnteredPackageFields && _draft.packageNutritionError == null;
    return SizedBox(
      width: double.infinity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          FilledButton(
            key: const Key('multipack-use'),
            // The review this screen *is* (spec R10, CLAUDE.md rule 4). The
            // whole body above states the relationship in facts; pressing
            // this is somebody saying those facts are right, so it confirms
            // and hands back rather than leaving a second button to press
            // that would read the same.
            onPressed: ready
                ? () =>
                      Navigator.of(context)
                          .pop(_draft.confirmPackageNutrition())
                : null,
            child: const Text('Use these portions'),
          ),
          const SizedBox(height: HearthSpacing.xs),
          Text(
            ready
                ? 'Reviewing portions does not save the food yet.'
                : 'Fill in the container and the pack count to use them.',
            style: context.text.metadata.copyWith(
              color: context.colors.textMuted,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  static String _round(double value) {
    if (!value.isFinite) return '--';
    final double rounded = value.roundToDouble();
    return (rounded - value).abs() < 0.05
        ? rounded.toStringAsFixed(0)
        : value.toStringAsFixed(1);
  }
}

/// How many inner containers the outer pack holds.
class _CountField extends StatelessWidget {
  const _CountField({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Text('Contains', style: context.text.label),
      const SizedBox(height: HearthSpacing.xs),
      TextFormField(
        key: const Key('multipack-count'),
        initialValue: value,
        keyboardType: TextInputType.text,
        style: context.text.body.copyWith(color: context.colors.textPrimary),
        decoration: const InputDecoration(hintText: '6'),
        onChanged: onChanged,
      ),
    ],
  );
}

/// What each one of them is — read from the container above rather than
/// typed again, so the two can never disagree.
class _EachIs extends StatelessWidget {
  const _EachIs({required this.label});

  final String? label;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Text('Each is', style: context.text.label),
      const SizedBox(height: HearthSpacing.xs),
      // A fact, not a field. It is read from the container above and cannot
      // be typed here, and a box around it would say otherwise.
      Text(
        label == null || label!.isEmpty ? 'one container' : label!,
        style: context.text.body.copyWith(
          color: label == null || label!.isEmpty
              ? context.colors.textMuted
              : context.colors.textPrimary,
        ),
      ),
    ],
  );
}
