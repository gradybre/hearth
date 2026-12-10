import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/a11y/accessibility.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/labelled_field.dart';
import '../../domain/parsing/amount_parser.dart';
import '../../domain/units/unit.dart';
import 'food_draft.dart';

/// One serving size of a food, with its nutrition (spec §5.6).
///
/// Lives in its own file because two screens edit servings now: the focused
/// editor shows the one the numbers describe, and "Serving & package" (S07)
/// holds the rest. Both rows have to behave identically — the same unit
/// grouping, the same minor-nutrient disclosure, the same anchor for a
/// refused save — and the surest way to keep them identical is for there to
/// be one of them.
/// Units offered for a serving size, in groups.
///
/// Grouped rather than listed flat because the third group is the reason it
/// grew: a tub of protein powder is sold by the scoop and a cereal box by
/// the bar, and a packet word buried below `fl oz` is a packet word nobody
/// finds. Weights first — most labels lead with one.
final Map<String, List<Unit>> servingUnitsByGroup = <String, List<Unit>>{
  'Weight': <Unit>[Units.gram, Units.kilogram, Units.ounce, Units.pound],
  'Volume': <Unit>[
    Units.millilitre,
    Units.litre,
    Units.tsp,
    Units.tbsp,
    Units.cup,
    Units.flOz,
  ],
  'Packets and pieces': <Unit>[
    Units.item,
    Units.slice,
    Units.piece,
    Units.scoop,
    Units.bar,
    Units.patty,
    Units.square,
    Units.stick,
    Units.tortilla,
    Units.package,
    Units.packet,
    Units.container,
    Units.bottle,
    Units.can,
  ],
};

class ServingRow extends StatefulWidget {
  const ServingRow({
    super.key,
    required this.serving,
    required this.units,
    required this.canRemove,
    required this.onChanged,
    required this.onRemove,
    this.amountKey,
    this.amountFocus,
    this.amountError,
  });

  final ServingDraft serving;
  final Map<String, List<Unit>> units;
  final bool canRemove;
  final ValueChanged<ServingDraft> onChanged;
  final VoidCallback onRemove;

  /// Where this row's amount is, and what is wrong with it (review F01/F02).
  ///
  /// Owned by the editor rather than by the row, because the thing that needs
  /// to reach into a row is the save that just refused — and a row cannot
  /// scroll itself into view from inside a parent that has not finished
  /// laying out.
  final GlobalKey? amountKey;
  final FocusNode? amountFocus;
  final String? amountError;

  @override
  State<ServingRow> createState() => _ServingRowState();
}

class _ServingRowState extends State<ServingRow> {
  /// Whether the three minor nutrients are showing (spec §5.6).
  ///
  /// Open whenever any of them has a value, so a food that knows its sodium
  /// never hides the fact behind a tap — and closed otherwise, costing no
  /// height at all, because the toggle lives in a row that already exists.
  late bool _minorOpen = _hasMinor;

  bool get _hasMinor =>
      widget.serving.fiber.trim().isNotEmpty ||
      widget.serving.sodium.trim().isNotEmpty ||
      widget.serving.cholesterol.trim().isNotEmpty;

  @override
  void didUpdateWidget(ServingRow old) {
    super.didUpdateWidget(old);
    // A label read into this serving fills them in from underneath.
    if (_hasMinor && !_minorOpen) _minorOpen = true;
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final ServingDraft serving = widget.serving;
    final Map<String, List<Unit>> units = widget.units;
    final bool canRemove = widget.canRemove;
    final ValueChanged<ServingDraft> onChanged = widget.onChanged;
    final VoidCallback onRemove = widget.onRemove;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(HearthRadius.md),
        border: Border.all(color: colors.outline),
      ),
      child: Padding(
        padding: const EdgeInsets.all(HearthSpacing.md),
        child: Column(
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Expanded(
                  flex: 2,
                  child: LabelledField(
                    label: 'Amount',
                    value: serving.amount,
                    fieldKey: widget.amountKey,
                    focusNode: widget.amountFocus,
                    errorText: widget.amountError,
                    // A plain number pad on iOS offers digits and nothing
                    // else — no "." and no "/" — so a serving of 2/3 cup or
                    // 1.5 tsp simply could not be typed. There is no numeric
                    // keyboard carrying both, so this takes the full one and
                    // filters it down to what an amount can contain.
                    keyboardType: TextInputType.text,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.allow(amountCharacters),
                    ],
                    onChanged: (String v) =>
                        onChanged(serving.copyWith(amount: v)),
                  ),
                ),
                const SizedBox(width: HearthSpacing.md),
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Unit',
                        style: context.text.metadata.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: HearthSpacing.xs),
                      DropdownButtonFormField<String>(
                        // Re-seeded when the row's unit changes underneath
                        // it: initialValue is read once per field state, so
                        // without this a row filled in from a photo could go
                        // on displaying the unit it used to have.
                        key: ValueKey<String>(
                          'unit-${serving.id ?? ''}-${serving.unitId}',
                        ),
                        initialValue: serving.unitId,
                        isExpanded: true,
                        style: context.text.body.copyWith(
                          color: colors.textPrimary,
                        ),
                        dropdownColor: colors.surfaceElevated,
                        items: <DropdownMenuItem<String>>[
                          for (final MapEntry<String, List<Unit>> group
                              in units.entries) ...<DropdownMenuItem<String>>[
                            // A heading, not a choice — disabled so it cannot
                            // be picked, and skipped by the keyboard for the
                            // same reason.
                            DropdownMenuItem<String>(
                              enabled: false,
                              child: Text(
                                group.key,
                                style: context.text.metadata.copyWith(
                                  color: colors.textMuted,
                                ),
                              ),
                            ),
                            for (final Unit unit in group.value)
                              DropdownMenuItem<String>(
                                value: unit.id,
                                child: Text(
                                  unit.label.isEmpty ? 'item' : unit.label,
                                ),
                              ),
                          ],
                        ],
                        onChanged: (String? value) {
                          if (value == null) return;
                          onChanged(serving.copyWith(unitId: value));
                        },
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() => _minorOpen = !_minorOpen),
                  tooltip: _minorOpen
                      ? 'Hide fiber, sodium and cholesterol'
                      : 'Add fiber, sodium and cholesterol',
                  icon: Icon(
                    _minorOpen ? Icons.expand_less : Icons.expand_more,
                    color: _hasMinor ? colors.accent : colors.textMuted,
                  ),
                ),
                if (canRemove)
                  IconButton(
                    onPressed: onRemove,
                    tooltip: 'Remove this serving size',
                    icon: Icon(Icons.close, color: colors.textMuted),
                  ),
              ],
            ),
            const SizedBox(height: HearthSpacing.md),
            // Two across, not four (F18, S06).
            //
            // Four fitted at ordinary text and stopped fitting well before
            // the accessibility sizes: "Protein" over a box three characters
            // wide is a label you read by guessing. Two columns give every
            // figure room for its label and a three-digit value, and past
            // the reflow threshold they become one column rather than four
            // slivers.
            ..._NutrientGrid(
              serving: serving,
              onChanged: onChanged,
            ).rows(context),
            if (_minorOpen) ...<Widget>[
              const SizedBox(height: HearthSpacing.md),
              // Their own rows rather than beside the four: seven fields
              // across overflows at 3x text, which is how the export sheet
              // broke.
              Row(
                children: <Widget>[
                  Expanded(
                    child: LabelledField(
                      label: 'Fiber (g)',
                      value: serving.fiber,
                      keyboardType: decimalKeyboard,
                      onChanged: (String v) =>
                          onChanged(serving.copyWith(fiber: v)),
                    ),
                  ),
                  const SizedBox(width: HearthSpacing.sm),
                  Expanded(
                    child: LabelledField(
                      label: 'Sodium (mg)',
                      value: serving.sodium,
                      keyboardType: decimalKeyboard,
                      onChanged: (String v) =>
                          onChanged(serving.copyWith(sodium: v)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: HearthSpacing.sm),
              LabelledField(
                label: 'Cholesterol (mg)',
                value: serving.cholesterol,
                keyboardType: decimalKeyboard,
                onChanged: (String v) =>
                    onChanged(serving.copyWith(cholesterol: v)),
              ),
              const SizedBox(height: HearthSpacing.xs),
              Text(
                'Leave blank if you do not know. A 0 says it has none.',
                style: context.text.metadata.copyWith(color: colors.textMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The four major nutrients, laid out so each has room for its label.
///
/// A helper rather than a widget so the rows sit directly in the row's own
/// Column: wrapping them would add a layout boundary between the fields and
/// the card that holds them, and the spacing between them is the card's to
/// decide.
class _NutrientGrid {
  const _NutrientGrid({required this.serving, required this.onChanged});

  final ServingDraft serving;
  final ValueChanged<ServingDraft> onChanged;

  List<Widget> rows(BuildContext context) {
    final List<Widget> fields = <Widget>[
      LabelledField(
        label: 'kcal',
        value: serving.kcal,
        keyboardType: decimalKeyboard,
        onChanged: (String v) => onChanged(serving.copyWith(kcal: v)),
      ),
      LabelledField(
        label: 'Protein',
        value: serving.protein,
        keyboardType: decimalKeyboard,
        onChanged: (String v) => onChanged(serving.copyWith(protein: v)),
      ),
      LabelledField(
        label: 'Carbs',
        value: serving.carbs,
        keyboardType: decimalKeyboard,
        onChanged: (String v) => onChanged(serving.copyWith(carbs: v)),
      ),
      LabelledField(
        label: 'Fat',
        value: serving.fat,
        keyboardType: decimalKeyboard,
        onChanged: (String v) => onChanged(serving.copyWith(fat: v)),
      ),
    ];

    // One column past the reflow threshold (§6.3). Half a 320-point phone at
    // three times the text is not a column, it is a sliver.
    if (A11y.scaleOf(context) >= A11y.reflowThreshold) {
      return <Widget>[
        for (int i = 0; i < fields.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(height: HearthSpacing.sm),
          fields[i],
        ],
      ];
    }

    return <Widget>[
      for (int i = 0; i < fields.length; i += 2) ...<Widget>[
        if (i > 0) const SizedBox(height: HearthSpacing.sm),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(child: fields[i]),
            const SizedBox(width: HearthSpacing.sm),
            Expanded(child: fields[i + 1]),
          ],
        ),
      ],
    ];
  }
}
