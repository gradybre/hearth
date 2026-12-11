import 'package:flutter/material.dart';

import '../../app/a11y/accessibility.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/fact_pair.dart';
import '../../app/widgets/nutrition_line.dart';
import '../../domain/format/nutrition_qualification.dart';
import '../../domain/format/quantity_format.dart';
import '../../domain/models/macros.dart';
import '../../domain/parsing/amount_parser.dart';
import '../../domain/units/quantity.dart';
import 'food_draft.dart';

/// What a save does about an unconfirmed package relationship (S34).
///
/// Three answers, and two of them save. The screen exists because the fourth
/// — refusing, with the reason somewhere below the fold — is what F01 found
/// the editor doing.
enum PackageReviewChoice {
  /// Use the conversion, then save.
  confirm,

  /// Save the food and drop the relationship. The fields stay as typed; only
  /// the conversion goes.
  saveWithout,

  /// Back to the package fields to change something.
  edit,
}

/// One last look at a package conversion before it is used (spec R10, R13;
/// screen S34).
///
/// Pressing Save with an unconfirmed relationship used to refuse, set
/// `_showErrors` and leave the explanation far below the viewport — F01, the
/// review's first finding. The save never dead-ends now: it comes here, says
/// what the conversion claims in facts rather than in a formula, and offers
/// both ways on. Confirming is still an explicit act (CLAUDE.md rule 4);
/// what changed is that declining is one too, rather than a wall.
class PackageReviewScreen extends StatelessWidget {
  const PackageReviewScreen({required this.draft, super.key});

  final FoodDraft draft;

  /// Whether the two amounts describe different food (S09, spec R9).
  ///
  /// A panel that says "drained" against a net weight that includes the
  /// packing liquid is not an unconfirmed relationship — it is two claims
  /// about different things, and confirming it would write a figure that is
  /// wrong by however much liquid was in the can. So this state offers no
  /// Confirm. The serving's own nutrition is unaffected and still saves,
  /// which is the sentence somebody needs to read here.
  bool get conflicts => draft.packageNutritionError != null;

  /// The conflict in the draft's own words, which name the actual mismatch.
  String get _conflict =>
      draft.packageNutritionError ?? 'These amounts cannot be related.';

  /// The relationship's own figures, for the whole package.
  ///
  /// Shown because "about 3½ servings" is not a thing anybody can check,
  /// and "≈385 calories in the can" is: it is wrong by a factor of ten if a
  /// serving was entered in the wrong unit, and obviously so.
  Macros? get _wholePackage {
    final double? count = parseAmount(draft.servingsPerPackage);
    if (count == null || count <= 0) return null;
    final ServingDraft? serving = _anchor;
    if (serving == null) return null;
    return serving.macros.scaledBy(count);
  }

  /// The serving the relationship is measured against, if it still exists.
  ServingDraft? get _anchor {
    final String? id = draft.packageServingId;
    if (id == null) return null;
    for (final ServingDraft serving in draft.servings) {
      if (serving.id == id) return serving;
    }
    return null;
  }

  String get _packageLabel {
    final Quantity? pack = draft.resolvedPackSize;
    return pack == null ? 'Not stated' : QuantityFormat.formatAsAuthored(pack);
  }

  String get _servingLabel => _anchor?.label ?? 'Not chosen';

  String get _countLabel {
    final String count = draft.servingsPerPackage.trim();
    if (count.isEmpty) return 'Not stated';
    return draft.packageServingsApproximate ? 'About $count' : count;
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final Macros? whole = _wholePackage;
    final bool reflow = A11y.scaleOf(context) >= A11y.reflowThreshold;
    final double gutter = MediaQuery.sizeOf(context).width >= 840
        ? HearthSpacing.gutterExpanded
        : HearthSpacing.gutterCompact;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'Review package servings',
          style: context.text.sectionHeader,
        ),
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: SingleChildScrollView(
                key: const Key('package-review-scroll'),
                padding: EdgeInsets.all(gutter),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Container(
                      decoration: BoxDecoration(
                        color: colors.surfaceSunken,
                        border: Border(
                          left: BorderSide(color: colors.accent, width: 3),
                        ),
                      ),
                      padding: const EdgeInsets.all(HearthSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            conflicts
                                ? 'These amounts describe different food'
                                : draft.hasStalePackageNutrition
                                ? 'The package or serving has changed'
                                : 'Package servings are not confirmed yet',
                            style: context.text.body.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: HearthSpacing.xxs),
                          Text(
                            conflicts
                                ? '$_conflict Your serving nutrition can '
                                      'still be saved.'
                                : 'Check the relationship below, then save '
                                      'in one action.',
                            style: context.text.metadata.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: HearthSpacing.lg),
                    _Fact(label: 'One package', value: _packageLabel),
                    const Divider(height: HearthSpacing.lg),
                    _Fact(label: 'One label serving', value: _servingLabel),
                    const Divider(height: HearthSpacing.lg),
                    _Fact(label: 'Servings per package', value: _countLabel),
                    // Not in the conflict state. That figure is computed
                    // through the very relationship this screen is saying
                    // does not hold — it is wrong by however much liquid was
                    // in the can, and printing it under "these amounts
                    // describe different food" invites somebody to believe
                    // it anyway.
                    if (whole != null && !conflicts) ...<Widget>[
                      const Divider(height: HearthSpacing.lg),
                      NutritionLine(
                        // This was the call site that said it twice: the
                        // marker written into the string, the flag passed
                        // beside it, and the basis saying
                        // "(approximate)" a third time (review N03). One
                        // statement now, and the basis says what the
                        // figure is of rather than what is wrong with it.
                        figure: '${whole.kcal.round()}',
                        basis: 'for the whole package',
                        qualification: QualifiedFigure(
                          whole.kcal,
                          caveats: draft.packageServingsApproximate
                              ? const <NutritionCaveat>{
                                  NutritionCaveat.approximatePackage,
                                }
                              : const <NutritionCaveat>{},
                        ),
                      ),
                      const SizedBox(height: HearthSpacing.sm),
                      FactPairRow(
                        pairs: <FactPair>[
                          FactPair(
                            label: 'Protein',
                            value: '${_round(whole.proteinG)} g',
                          ),
                          FactPair(
                            label: 'Carbs',
                            value: '${_round(whole.carbG)} g',
                          ),
                          FactPair(
                            label: 'Fat',
                            value: '${_round(whole.fatG)} g',
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: HearthSpacing.lg),
                    // The quiet way back to the fields. In the conflict
                    // state the same destination is the prominent action
                    // below, and two of them would be two answers to one
                    // question.
                    if (!conflicts)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          key: const Key('package-review-edit'),
                          onPressed: () =>
                              Navigator.of(context)
                                  .pop(PackageReviewChoice.edit),
                          child: const Text('Edit package details'),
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

  /// The two answers.
  ///
  /// Pinned to the bottom at ordinary text, where they are one line each and
  /// being always reachable is worth the room. Past the reflow threshold they
  /// scroll with everything else: two three-line buttons pinned to a 320-point
  /// phone left about two lines for the conversion they are asking about,
  /// which is the one thing on the screen that has to be read.
  Widget _actions(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      // The declining answer first and quieter when there is something to
      // confirm, because the conversion is usually right and confirming is
      // usually what somebody came here to do. In the conflict state it is
      // the only answer that saves, so it leads instead.
      SizedBox(
        width: double.infinity,
        child: conflicts
            ? OutlinedButton(
                key: const Key('package-review-edit-amounts'),
                onPressed: () =>
                    Navigator.of(context).pop(PackageReviewChoice.edit),
                child: const Text('Correct the package or serving'),
              )
            : OutlinedButton(
                key: const Key('package-review-without'),
                onPressed: () =>
                    Navigator.of(context).pop(PackageReviewChoice.saveWithout),
                child: const Text('Save without this conversion'),
              ),
      ),
      const SizedBox(height: HearthSpacing.sm),
      SizedBox(
        width: double.infinity,
        child: conflicts
            ? FilledButton(
                key: const Key('package-review-without'),
                onPressed: () =>
                    Navigator.of(context).pop(PackageReviewChoice.saveWithout),
                child: const Text('Save without package conversion'),
              )
            : FilledButton(
                key: const Key('package-review-confirm'),
                onPressed: () =>
                    Navigator.of(context).pop(PackageReviewChoice.confirm),
                child: const Text('Confirm & save food'),
              ),
      ),
      const SizedBox(height: HearthSpacing.xs),
      Text(
        'Package details stay in a draft for later.',
        textAlign: TextAlign.center,
        style: context.text.metadata.copyWith(
          color: context.colors.textSecondary,
        ),
      ),
    ],
  );

  Widget _footer(BuildContext context) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      color: context.colors.surface,
      border: Border(top: BorderSide(color: context.colors.outline)),
    ),
    padding: const EdgeInsets.all(HearthSpacing.md),
    child: _actions(context),
  );

  /// One decimal place, and no trailing ".0" on a whole number.
  static String _round(double value) {
    final String text = value.toStringAsFixed(1);
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }
}

/// One claim and what it says: the label at the reading edge, the figure
/// opposite it.
///
/// Both ends right-aligned put the label where nothing scans it. Past the
/// reflow threshold they stack instead, because a long label and a long
/// value on one line is two words each and a lot of guessing.
class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final TextStyle labelStyle = context.text.body.copyWith(
      fontWeight: FontWeight.w600,
    );
    final TextStyle valueStyle = context.text.body.copyWith(
      fontWeight: FontWeight.w600,
      color: context.colors.textPrimary,
    );
    if (A11y.scaleOf(context) >= A11y.reflowThreshold) {
      return Semantics(
        label: '$label: $value',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(label, style: labelStyle),
            Text(value, style: valueStyle),
          ],
        ),
      );
    }
    return Semantics(
      label: '$label: $value',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(child: Text(label, style: labelStyle)),
          const SizedBox(width: HearthSpacing.md),
          // Expanded rather than Flexible: a shrink-wrapped value has no room
          // to align within, so `TextAlign.end` would do nothing and the
          // figures would sit in a ragged column somewhere in the middle.
          Expanded(
            child: Text(value, style: valueStyle, textAlign: TextAlign.end),
          ),
        ],
      ),
    );
  }
}
