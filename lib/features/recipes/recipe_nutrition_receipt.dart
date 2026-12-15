import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/fact_pair.dart';
import '../../app/widgets/reading_column.dart';
import '../../domain/format/nutrition_qualification.dart';
import '../../domain/format/quantity_format.dart';
import '../../domain/models/food.dart';
import '../../domain/models/macros.dart';
import '../../domain/models/recipe.dart';
import '../../domain/planning/nutrient_coverage.dart';
import '../../domain/recipes/macro_calculator.dart';
import '../../domain/recipes/recipe_nutrition_receipt.dart';
import '../../domain/units/quantity.dart';
import 'macro_stats_row.dart';

/// The same nutrition basis, coverage and explanation entry in the reader
/// and the editor. Callers own the chosen basis and the displayed recipe.
class RecipeNutritionSummary extends StatelessWidget {
  const RecipeNutritionSummary({
    required this.recipe,
    required this.macros,
    required this.wholeDish,
    required this.onChanged,
    required this.foods,
    this.authoredRecipe,
    this.isDraft = false,
    super.key,
  });

  final Recipe recipe;
  final RecipeMacros macros;
  final bool wholeDish;
  final ValueChanged<bool> onChanged;
  final Map<String, Food> foods;
  final Recipe? authoredRecipe;
  final bool isDraft;

  void _explain(BuildContext context) => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (BuildContext context) => RecipeNutritionReceiptScreen(
        receipt: RecipeNutritionReceipt(
          recipe: recipe,
          authoredRecipe: authoredRecipe,
          calculation: macros,
          foods: foods,
          wholeDish: wholeDish,
        ),
        isDraft: isDraft,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final bool validYield = recipe.servings.isFinite && recipe.servings > 0;
    final Macros shown = wholeDish ? macros.total : macros.perServing;
    final int resolved = macros.ingredients
        .where((IngredientMacros i) => i.isResolved)
        .length;
    final int counted = macros.ingredients
        .where((IngredientMacros i) => i.isResolved || i.isDataGap)
        .length;
    final bool canShowNumbers = resolved > 0 && (wholeDish || validYield);
    final String yield = validYield
        ? '${_number(recipe.servings)} ${recipe.servings == 1 ? 'serving' : 'servings'}'
        : 'Recipe yield needs a positive number of servings';
    // "385 kcal each known" is not a sentence anybody says. This file had
    // its own word for partial and its own prefix for approximate, and
    // three others had different ones (review N03). One phrase now:
    // "about 385 kcal or more each".
    final Set<NutritionCaveat> caveats = <NutritionCaveat>{
      if (macros.isIncomplete) NutritionCaveat.partial,
      if (macros.usesApproximatePackageNutrition)
        NutritionCaveat.approximatePackage,
    };
    String kcal(double value) => Qualify.phrase(
      QualifiedFigure(value, caveats: caveats),
      digits: '${value.round()}',
      unit: 'kcal',
    );
    final String basis = validYield && resolved > 0
        ? '$yield · ${kcal(macros.perServing.kcal)} each · '
              '${kcal(macros.total.kcal)} whole dish'
        : yield;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Tooltip(
          message: 'How this is calculated',
          child: TextButton(
            key: const ValueKey<String>('recipe-nutrition-receipt'),
            onPressed: () => _explain(context),
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(
                HearthTouch.androidTarget,
                HearthTouch.androidTarget,
              ),
              alignment: Alignment.centerLeft,
            ),
            child: Wrap(
              spacing: HearthSpacing.sm,
              runSpacing: HearthSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  'Nutrition',
                  style: context.text.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'Review ›',
                  style: context.text.metadata.copyWith(
                    color: context.colors.accent,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: HearthSpacing.sm),
        Wrap(
          spacing: HearthSpacing.sm,
          runSpacing: HearthSpacing.xs,
          children: <Widget>[
            _NutritionBasisChip(
              label: 'Per serving',
              selected: !wholeDish,
              onSelected: (_) => onChanged(false),
            ),
            _NutritionBasisChip(
              label: 'Whole dish',
              selected: wholeDish,
              onSelected: (_) => onChanged(true),
            ),
          ],
        ),
        const SizedBox(height: HearthSpacing.sm),
        Text(
          basis,
          style: context.text.metadata.copyWith(
            color: context.colors.textMuted,
          ),
        ),
        const SizedBox(height: HearthSpacing.sm),
        if (canShowNumbers) ...<Widget>[
          // The count is a fact about the figure above it, so it is said
          // whether or not anything is missing (S15). It used to appear only
          // when something was — which meant a complete recipe and a recipe
          // nobody had checked looked exactly alike.
          TextButton(
            key: const ValueKey<String>('recipe-nutrition-coverage'),
            onPressed: () => _explain(context),
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(
                HearthTouch.androidTarget,
                HearthTouch.androidTarget,
              ),
              alignment: Alignment.centerLeft,
            ),
            child: Wrap(
              spacing: HearthSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  '$resolved of $counted ingredients counted',
                  style: context.text.metadata.copyWith(
                    color: macros.isIncomplete
                        ? context.colors.accent
                        : context.colors.textSecondary,
                  ),
                ),
                // Never colour alone (§6.3): the state that matters carries
                // an icon as well as a tint.
                if (macros.isIncomplete)
                  Icon(
                    Icons.error_outline,
                    size: 16,
                    color: context.colors.accent,
                  ),
              ],
            ),
          ),
          if (macros.isIncomplete)
            Text(
              counted - resolved == 1
                  ? 'One ingredient needs review. Known totals stay visible.'
                  : '${counted - resolved} ingredients need review. Known '
                        'totals stay visible.',
              style: context.text.metadata.copyWith(
                color: context.colors.textMuted,
              ),
            ),
          if (MediaQuery.textScalerOf(context).scale(14) <= 21)
            MacroStatsRow(macros: shown)
          else
            for (final (String label, double value) in <(String, double)>[
              ('kcal', shown.kcal),
              ('g protein', shown.proteinG),
              ('g carbs', shown.carbG),
              ('g fat', shown.fatG),
            ])
              Text('${value.round()} $label', style: context.text.ingredient),
          if (shown.knowsAnyMinor) ...<Widget>[
            const SizedBox(height: HearthSpacing.sm),
            MinorNutrientsLine(
              macros: shown,
              partialFor: (MinorNutrient nutrient) =>
                  macros.partialNoteFor(nutrient) ??
                  (macros.coverage.of(nutrient) == MinorCoverage.partial
                      ? 'Some ingredients are not counted'
                      : null),
            ),
          ],
        ] else
          Text(
            !wholeDish && !validYield
                ? 'Set a recipe yield to see nutrition per serving.'
                : counted == 0
                ? 'No nutrition-counting ingredients.'
                : 'Nutrition not available yet',
            style: context.text.body,
          ),
        if (macros.usesApproximatePackageNutrition) ...<Widget>[
          const SizedBox(height: HearthSpacing.xs),
          Text(
            'Uses approximate package servings',
            style: context.text.metadata,
          ),
        ],
        if (macros.incompleteReason case final String reason) ...<Widget>[
          const SizedBox(height: HearthSpacing.sm),
          Text(
            reason,
            style: context.text.metadata.copyWith(
              color: context.colors.textMuted,
            ),
          ),
        ],
      ],
    );
  }
}

/// A selected chip's built-in checkmark takes width away from a single-line
/// label. Keep the check and complete words together in a wrapping label.
class _NutritionBasisChip extends StatelessWidget {
  const _NutritionBasisChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (BuildContext context, BoxConstraints constraints) {
      const double horizontalPadding = HearthSpacing.sm * 4;
      final double labelWidth = constraints.maxWidth > horizontalPadding
          ? constraints.maxWidth - horizontalPadding
          : 0;
      return ChoiceChip(
        selected: selected,
        onSelected: onSelected,
        showCheckmark: false,
        padding: const EdgeInsets.all(HearthSpacing.sm),
        labelPadding: const EdgeInsets.symmetric(horizontal: HearthSpacing.sm),
        // Chip measures label height before subtracting its padding. Give
        // both measurements the same width so a wrapped check/label grows
        // the chip instead of painting below its tappable surface.
        label: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: labelWidth),
          child: Wrap(
            spacing: HearthSpacing.xs,
            runSpacing: HearthSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              if (selected)
                Builder(
                  builder: (BuildContext context) => Icon(
                    Icons.check,
                    size: 18,
                    color: DefaultTextStyle.of(context).style.color,
                  ),
                ),
              Text(label),
            ],
          ),
        ),
      );
    },
  );
}

/// A snapshot of the current calculation, not a log or a matching workflow.
class RecipeNutritionReceiptScreen extends StatelessWidget {
  const RecipeNutritionReceiptScreen({
    required this.receipt,
    this.isDraft = false,
    super.key,
  });

  final RecipeNutritionReceipt receipt;
  final bool isDraft;

  @override
  Widget build(BuildContext context) {
    final String basis = receipt.wholeDish ? 'Whole dish' : 'Per serving';
    final Recipe recipe = receipt.recipe;
    final RecipeMacros calculation = receipt.calculation;
    final Macros? shown = receipt.shown;
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        leading: const BackButton(key: ValueKey<String>('receipt-back')),
        title: const SizedBox.shrink(),
      ),
      body: SafeArea(
        child: ReadingColumn(
          child: ListView(
            key: const ValueKey<String>('recipe-nutrition-receipt-list'),
            padding: const EdgeInsets.all(HearthSpacing.lg),
            children: <Widget>[
              Semantics(
                header: true,
                child: Text(
                  'Nutrition details',
                  style: context.text.sectionHeader,
                ),
              ),
              const SizedBox(height: HearthSpacing.sm),
              Text(recipe.title, style: context.text.sectionHeader),
              const SizedBox(height: HearthSpacing.sm),
              Text(
                isDraft ? 'Current editor preview' : 'Current recipe facts',
                style: context.text.metadata,
              ),
              const SizedBox(height: HearthSpacing.lg),
              // Review N14: the basis and the yield as two labelled facts,
              // before any of the calculation's vocabulary. This screen used
              // to open with "Per serving" as a heading and then four
              // paragraphs about scaling, multipliers and approximate
              // packages — all true, none of it the question somebody
              // arrives with, which is what this number is and what is
              // missing from it.
              FactPairRow(
                pairs: <FactPair>[
                  FactPair(label: 'Basis', value: basis),
                  FactPair(
                    label: 'Recipe yield',
                    value: receipt.hasValidYield
                        ? '${_number(recipe.servings)} '
                              '${recipe.servings == 1 ? 'serving' : 'servings'}'
                        : 'Not set',
                  ),
                ],
              ),
              const SizedBox(height: HearthSpacing.lg),
              if (shown != null) ...<Widget>[
                Text(
                  calculation.isIncomplete
                      ? 'Known contributions, from '
                            '${receipt.resolvedCount} of '
                            '${receipt.requiredCount} ingredients'
                      : '${receipt.resolvedCount} ${receipt.resolvedCount == 1 ? 'ingredient' : 'ingredients'} counted',
                  style: context.text.label,
                ),
                _ReceiptNutrients(
                  macros: shown,
                  coverage: calculation.coverage,
                ),
              ] else
                Text(
                  !receipt.wholeDish && !receipt.hasValidYield
                      ? 'Per-serving nutrition is unavailable until the yield is set.'
                      : receipt.requiredCount == 0
                      ? 'No nutrition-counting ingredients.'
                      : 'Nutrition is not available yet. Missing ingredients are not zero-calorie ingredients.',
                  style: context.text.body,
                ),
              if (calculation.incompleteReason case final String reason)
                Text(reason, style: context.text.body),
              // The route to the fix, from the summary rather than from the
              // bottom of the page (review N14). Absent in the editor,
              // where the ingredient list it would open is already on
              // screen behind this sheet.
              if (!isDraft && receipt.missingCount > 0) ...<Widget>[
                const SizedBox(height: HearthSpacing.md),
                FilledButton.icon(
                  key: const ValueKey<String>('receipt-review-missing'),
                  onPressed: () => context.push('/recipe/${recipe.id}/edit'),
                  icon: const Icon(Icons.link_off),
                  label: Text(
                    receipt.missingCount == 1
                        ? '1 ingredient needs matching'
                        : '${receipt.missingCount} ingredients need matching',
                    semanticsLabel:
                        'Review missing information: '
                        '${receipt.missingCount} '
                        '${receipt.missingCount == 1 ? 'ingredient needs' : 'ingredients need'} '
                        'matching',
                  ),
                ),
              ],
              const SizedBox(height: HearthSpacing.xl),
              // The calculation's own vocabulary, folded away (review N14).
              // Every sentence here is worth having and none of it is the
              // first question, so it is one tap rather than four paragraphs
              // above the number.
              _HowThisWasWorkedOut(receipt: receipt, basis: basis),
              const SizedBox(height: HearthSpacing.lg),
              for (int i = 0; i < receipt.ingredients.length; i++) ...<Widget>[
                Divider(color: context.colors.outline),
                Padding(
                  key: ValueKey<String>('receipt-ingredient-$i'),
                  padding: const EdgeInsets.symmetric(
                    vertical: HearthSpacing.lg,
                  ),
                  child: _IngredientReceipt(row: receipt.ingredients[i]),
                ),
              ],
              const SizedBox(height: HearthSpacing.lg),
              Text(
                'These are current recipe facts. Past logs keep their saved nutrition.',
                style: context.text.metadata.copyWith(
                  color: context.colors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IngredientReceipt extends StatelessWidget {
  const _IngredientReceipt({required this.row});

  final IngredientNutritionReceipt row;

  @override
  Widget build(BuildContext context) {
    final IngredientMacros part = row.calculation;
    final Food? food = row.food;
    final ServingOption? serving = part.serving;
    final Quantity? authored = row.authored.quantity;
    final Quantity? displayed = part.ingredient.quantity;
    final Macros? contribution = row.contribution;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(row.authored.name, style: context.text.sectionHeader),
        ),
        const SizedBox(height: HearthSpacing.sm),
        Text(
          authored == null
              ? 'As written: amount not specified'
              : 'As written: ${QuantityFormat.formatAsAuthored(authored)}',
          style: context.text.body,
        ),
        if (authored != null &&
            displayed != null &&
            authored.canonicalAmount != displayed.canonicalAmount)
          Text(
            'Displayed amount: ${QuantityFormat.formatAsAuthored(displayed)}',
            style: context.text.body,
          ),
        Text(
          food != null
              ? 'Matched food: ${food.name}'
              : part.ingredient.foodId == null
              ? 'No food matched'
              : 'Matched food is unavailable',
          style: context.text.body,
        ),
        if (food != null)
          Text(
            'Source: ${switch (food.source) {
              FoodSource.openFoodFacts => 'Open Food Facts',
              FoodSource.usda => 'USDA FoodData Central',
              FoodSource.manual => 'Entered manually',
              FoodSource.aiEstimate => 'AI estimate',
              FoodSource.restaurant => 'Published restaurant nutrition',
            }}',
            style: context.text.body,
          ),
        if (serving != null && part.servingCount != null) ...<Widget>[
          // Two facts about the serving, each with its own label, rather
          // than one chained by a dot: the dot read as "and also" and left
          // the calories looking like part of the basis.
          Text(
            'Serving basis: ${_servingBasis(serving)}',
            style: context.text.body,
          ),
          Text(
            'That serving is ${_value(serving.macros.kcal)} kcal',
            style: context.text.body,
          ),
          Text(
            'Calculation amount: ${_multiplier(part.servingCount!, approximate: part.usesApproximatePackage)} × ${serving.label}',
            style: context.text.body,
          ),
        ],
        if (part.usesApproximatePackage)
          Text('Uses approximate package servings', style: context.text.body),
        const SizedBox(height: HearthSpacing.sm),
        if (contribution != null) ...<Widget>[
          // "Included, per serving" — the basis is what the figure below is
          // counted against, so it reads as a qualifier rather than as a
          // second item in a list.
          Text(
            '${contribution.isBelowNothing ? 'Included adjustment' : 'Included'}, '
            '${row.wholeDish ? 'whole dish' : 'per serving'}',
            style: context.text.label,
          ),
          _ReceiptNutrients(macros: contribution),
        ] else
          Text(_reason(part, food), style: context.text.body),
      ],
    );
  }

  static String _reason(IngredientMacros part, Food? food) =>
      switch (part.status) {
        IngredientMacroStatus.optionalExcluded =>
          'Optional ingredient — excluded from nutrition.',
        IngredientMacroStatus.noMatchNeeded =>
          'Excluded — marked as needing no nutrition match.',
        IngredientMacroStatus.noQuantity =>
          'Amount not specified — contribution is unknown, not zero.',
        IngredientMacroStatus.noFoodMatch =>
          food != null && food.servingOptions.isEmpty
              ? 'This food has no nutrition serving — contribution is unknown, not zero.'
              : part.ingredient.foodId == null
              ? 'No food match — contribution is unknown, not zero.'
              : 'The matched food is unavailable — contribution is unknown, not zero.',
        IngredientMacroStatus.unconvertible => 'No compatible serving for this amount and unit — contribution is unknown, not zero.',
        IngredientMacroStatus.needsPreparationChoice => 'More than one preparation is documented and the line does not say which — contribution is unknown, not zero.',
        IngredientMacroStatus.resolved => 'Included in the Whole dish. Per serving is unavailable until the yield is set.',
      };
}

class _ReceiptNutrients extends StatelessWidget {
  const _ReceiptNutrients({required this.macros, this.coverage});

  final Macros macros;
  final NutrientCoverage? coverage;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      for (final (String label, double value) in <(String, double)>[
        ('kcal', macros.kcal),
        ('g protein', macros.proteinG),
        ('g carbs', macros.carbG),
        ('g fat', macros.fatG),
      ])
        Text('${_value(value)} $label', style: context.text.body),
      for (final MinorNutrient nutrient in MinorNutrient.values)
        Text(
          macros.minor(nutrient) == null
              ? '${nutrient.label}: not stated'
              // "known so far" rather than "known · partial": the dot was
              // doing the work of a word, and the word is clearer to read
              // and to hear. The brief rules out centred-dot separators.
              : '${nutrient.label}: ${_value(macros.minor(nutrient)!)} ${nutrient.unit}'
                    '${coverage?.of(nutrient) == MinorCoverage.partial ? ', known so far' : ''}',
          style: context.text.body,
        ),
    ],
  );
}

String _servingBasis(ServingOption serving) {
  final String amount = QuantityFormat.formatAsAuthored(serving.amount);
  final String label = serving.label.trim();
  return label.isEmpty || label == amount ? amount : '$label ($amount)';
}

// This explains arithmetic, so kitchen-fraction snapping would change the
// stated calculation. Qualify any decimal shortening as an approximation.
String _multiplier(double value, {required bool approximate}) {
  final List<String> pieces = value.toStringAsPrecision(6).split('e');
  final String mantissa = pieces.first.contains('.')
      ? pieces.first.replaceFirst(RegExp(r'\.?0+$'), '')
      : pieces.first;
  final String number = pieces.length == 1
      ? mantissa
      : '${mantissa}e${pieces.last}';
  final bool rounded = double.tryParse(number) != value;
  // A multiplier has no unit, so this is the one place that wants the
  // prefix without a noun after it (review N03). It still comes from
  // `Qualify` rather than a tenth hand-written literal: `phrase` with an
  // empty unit, trimmed.
  return Qualify.phrase(
    QualifiedFigure(
      value,
      caveats: approximate || rounded
          ? const <NutritionCaveat>{NutritionCaveat.approximateConversion}
          : const <NutritionCaveat>{},
    ),
    digits: number.replaceFirst('-', '−'),
    unit: '',
  ).trim();
}

// Cooking fractions are useful for ordinary portions, but a receipt must
// never describe a small, nonzero contribution as zero servings.
String _number(double value) => value != 0 && value.abs() < 0.1
    ? _value(value)
    : QuantityFormat.count(value);

String _value(double value) {
  if (value < 0) return '−${_value(-value)}';
  if (value == value.roundToDouble()) return value.round().toString();
  final String formatted = value < 1
      ? value.toStringAsPrecision(2)
      : value.toStringAsFixed(1);
  return formatted.contains('.') && !formatted.contains('e')
      ? formatted.replaceFirst(RegExp(r'\.?0+$'), '')
      : formatted;
}

/// The calculation's own vocabulary, one tap away (review N14).
///
/// Scaling, serving multipliers and approximate package servings are all
/// worth saying and none of them is the first question. They used to sit in
/// four paragraphs between the heading and the number.
class _HowThisWasWorkedOut extends StatelessWidget {
  const _HowThisWasWorkedOut({required this.receipt, required this.basis});

  final RecipeNutritionReceipt receipt;
  final String basis;

  @override
  Widget build(BuildContext context) {
    final Recipe recipe = receipt.recipe;
    return Theme(
      // The divider the tile draws by default would read as a section rule
      // on a page that uses one between ingredients.
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: const ValueKey<String>('receipt-how-worked-out'),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: HearthSpacing.md),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        title: Text('How this was worked out', style: context.text.label),
        children: <Widget>[
          if (!receipt.hasValidYield)
            Text(
              'Yield is not set. Per serving needs a positive recipe yield.',
              style: context.text.body,
            ),
          if (receipt.isScaled) ...<Widget>[
            Text(
              'As written: ${_number(receipt.authoredRecipe.servings)} servings. '
              'Whole dish is scaled to ${_number(recipe.servings)} servings; '
              'Per serving is unchanged.',
              style: context.text.body,
            ),
            const SizedBox(height: HearthSpacing.sm),
          ],
          Text(
            'Ingredient amounts and serving multipliers describe the whole '
            'dish. Contributions below are '
            '${receipt.wholeDish ? 'for the Whole dish' : 'Per serving'}.',
            style: context.text.body,
          ),
          if (receipt.calculation.usesApproximatePackageNutrition) ...<Widget>[
            const SizedBox(height: HearthSpacing.sm),
            Text(
              'Uses approximate package servings.',
              style: context.text.body,
            ),
          ],
        ],
      ),
    );
  }
}
