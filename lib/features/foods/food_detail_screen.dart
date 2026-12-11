import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/theme/hearth_typography.dart';
import '../../app/widgets/centred_message.dart';
import '../../app/widgets/context_strip.dart';
import '../../domain/format/quantity_format.dart';
import '../../domain/models/food.dart';
import '../../domain/models/macros.dart';
import '../../domain/planning/portion_unit.dart';

/// A read-only destination for the current library food behind a planned meal.
/// A removed planned serving is explained, never silently changed on the plan.
class FoodDetailScreen extends ConsumerWidget {
  const FoodDetailScreen({
    required this.foodId,
    this.servingOptionId,
    super.key,
  });

  final String foodId;
  final String? servingOptionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<Food?> food = ref.watch(foodByIdProvider(foodId));
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        top: false,
        child: food.when(
          skipLoadingOnRefresh: false,
          loading: () => const Center(
            child: CircularProgressIndicator(semanticsLabel: 'Loading food'),
          ),
          error: (Object error, StackTrace stack) => _FoodMessage(
            title: 'Could not open this food',
            message: 'Try loading it again.',
            onRetry: () => ref.invalidate(foodByIdProvider(foodId)),
          ),
          data: (Food? loaded) => loaded == null || loaded.isDeleted
              ? const _FoodMessage(
                  title: 'Food unavailable',
                  message:
                      'This food is no longer available in the library. '
                      'Your plan and saved logs have not changed.',
                )
              : _FoodSummary(food: loaded, servingOptionId: servingOptionId),
        ),
      ),
    );
  }
}

class _FoodSummary extends StatefulWidget {
  const _FoodSummary({required this.food, required this.servingOptionId});

  final Food food;
  final String? servingOptionId;

  @override
  State<_FoodSummary> createState() => _FoodSummaryState();
}

class _FoodSummaryState extends State<_FoodSummary> {
  /// Which portion the figures below are *of*.
  ///
  /// The screen used to state one serving and stop (S23). A food is bought
  /// as a can, cooked by the cup and weighed in grams, and checking it meant
  /// opening the editor — where the figures are fields, and a glance is one
  /// slip away from an edit.
  String? _unitId;

  Food get food => widget.food;
  String? get servingOptionId => widget.servingOptionId;

  static bool _usable(ServingOption serving) =>
      !serving.isReference &&
      serving.amount.canonicalAmount.isFinite &&
      serving.amount.canonicalAmount > 0 &&
      (serving.amount.preferredUnit == null ||
          serving.amount.preferredUnit!.kind == serving.amount.kind);

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final HearthTextStyles text = context.text;
    final ServingOption? requested = servingOptionId == null
        ? null
        : food.servingOptions
              .where((ServingOption serving) => serving.id == servingOptionId)
              .firstOrNull;
    final ServingOption? serving = requested != null && _usable(requested)
        ? requested
        : food.servingOptions.where(_usable).firstOrNull;
    final bool missingPlannedServing =
        servingOptionId != null && requested == null;
    final bool unusablePlannedServing =
        requested != null && !_usable(requested);
    final String basis = serving == null
        ? 'Current serving'
        : serving.id == food.defaultServing?.id
        ? 'Current default serving'
        : 'Current serving';
    final String? brand = food.brand?.trim();

    // Every way this food's portion can be read, and which one is on show.
    // The same list the log sheet offers, so what you check here is what you
    // can then log — a detail screen that invented its own units would be
    // answering a question nobody can act on.
    final List<PortionUnit> units = portionUnitsFor(food, standard: serving);
    final PortionUnit? shown =
        PortionUnit.withId(units, _unitId) ??
        (serving == null
            ? null
            : PortionUnit.withId(units, PortionUnit.serving(serving).id)) ??
        units.firstOrNull;
    // One of the shown unit, as a count of the serving the macros are stated
    // against. `toDefaultServings` returns its input unchanged when the two
    // cannot be compared without a density nobody stated (§5.5), which reads
    // here as "one serving" — the figures the screen showed before.
    final double factor = shown == null || serving == null
        ? 1
        : shown.toDefaultServings(1, standard: serving.amount, food: food);
    final Macros figures = serving?.macros.scaledBy(factor) ?? const Macros();
    final bool showingLabelServing =
        shown == null ||
        serving == null ||
        shown.id == PortionUnit.serving(serving).id;

    return SingleChildScrollView(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: HearthLayout.launcherWidth,
          ),
          child: Padding(
            padding: const EdgeInsets.all(HearthSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Semantics(
                  header: true,
                  child: Text(food.name, style: text.recipeTitle),
                ),
                if (brand != null && brand.isNotEmpty) ...<Widget>[
                  const SizedBox(height: HearthSpacing.sm),
                  Text(brand, style: text.body),
                ],
                const SizedBox(height: HearthSpacing.sm),
                Text(
                  'Source: ${_sourceLabel(food.source)}',
                  style: text.body.copyWith(color: colors.textSecondary),
                ),
                if (food.macrosOverridden)
                  Text(
                    'Nutrition corrected in your household.',
                    style: text.body.copyWith(color: colors.textSecondary),
                  ),
                // What is in the package, before what is in a portion of it
                // (S23). A can and the number of servings in it are the two
                // facts somebody standing at a cupboard actually has.
                if (food.packSize != null) ...<Widget>[
                  const SizedBox(height: HearthSpacing.lg),
                  ContextStrip(
                    facts: <ContextFact>[
                      ContextFact(
                        icon: Icons.inventory_2_outlined,
                        label: 'Package',
                        value: QuantityFormat.formatAsAuthored(food.packSize!),
                      ),
                      if (food.packageNutrition?.servingsPerPackage
                          case final double count)
                        ContextFact(
                          icon: Icons.restaurant,
                          label: 'Servings',
                          value: 'About ${_trim(count)}',
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: HearthSpacing.lg),
                Text(
                  'Current library values, not a past log.',
                  style: text.body.copyWith(color: colors.textSecondary),
                ),
                if (missingPlannedServing ||
                    unusablePlannedServing) ...<Widget>[
                  const SizedBox(height: HearthSpacing.lg),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      missingPlannedServing
                          ? 'The serving selected in your plan is no longer '
                                'available. Your plan has not changed.'
                          : 'The serving selected in your plan cannot be read. '
                                'Your plan has not changed.',
                      style: text.body,
                    ),
                  ),
                ],
                const SizedBox(height: HearthSpacing.xl),
                if (serving == null) ...<Widget>[
                  Semantics(
                    header: true,
                    child: Text('No usable serving', style: text.sectionHeader),
                  ),
                  const SizedBox(height: HearthSpacing.sm),
                  Text(
                    'This food has no usable serving size yet, so a nutrition '
                    'summary is not available.',
                    style: text.body,
                  ),
                ] else ...<Widget>[
                  // Which portion the figures are of, before the figures.
                  // One serving stated and nothing else meant opening the
                  // editor to read a can in grams, and the editor's figures
                  // are fields: a glance one slip away from an edit (S23).
                  if (units.length > 1) ...<Widget>[
                    Text(
                      'Show nutrition for',
                      style: text.metadata.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: HearthSpacing.xs),
                    DropdownButtonFormField<String>(
                      key: const Key('detail-portion'),
                      initialValue: shown?.id,
                      isExpanded: true,
                      style: text.body.copyWith(color: colors.textPrimary),
                      dropdownColor: colors.surfaceElevated,
                      items: <DropdownMenuItem<String>>[
                        for (final PortionUnit option in units)
                          DropdownMenuItem<String>(
                            value: option.id,
                            child: Text(option.label),
                          ),
                      ],
                      onChanged: (String? picked) =>
                          setState(() => _unitId = picked),
                    ),
                    const SizedBox(height: HearthSpacing.lg),
                  ],
                  Semantics(
                    header: true,
                    child: Text(
                      // `basis` says whether this is the food's *default*
                      // serving, which is a different claim from which
                      // portion is on show and a claim the screen must not
                      // make loosely. It stands while the label serving is
                      // what is shown; picking another portion replaces it
                      // with what that portion is, rather than letting
                      // "default" drift onto a reading of grams.
                      showingLabelServing ? basis : 'Per ${shown.label}',
                      style: text.sectionHeader,
                    ),
                  ),
                  const SizedBox(height: HearthSpacing.sm),
                  // What the figures are stated against stays on screen even
                  // when another portion is on show: a cup read in grams is
                  // still a claim about this label, and R12 is that a reading
                  // never silently becomes its own source.
                  if (serving.label.trim().isNotEmpty)
                    Text('Label serving: ${serving.label}', style: text.body),
                  Text(
                    'Per ${QuantityFormat.formatAsAuthored(serving.amount)}',
                    style: text.body,
                  ),
                  if (food.needsAttention) ...<Widget>[
                    const SizedBox(height: HearthSpacing.sm),
                    Text(
                      'Nutrition may be incomplete. Zero calories have not '
                      'been confirmed for this food.',
                      style: text.body.copyWith(color: colors.textSecondary),
                    ),
                  ],
                  const SizedBox(height: HearthSpacing.lg),
                  _Nutrient(
                    label: 'Calories',
                    value: figures.kcal,
                    unit: 'kcal',
                  ),
                  _Nutrient(
                    label: 'Protein',
                    value: figures.proteinG,
                    unit: 'g',
                  ),
                  _Nutrient(
                    label: 'Carbohydrate',
                    value: figures.carbG,
                    unit: 'g',
                  ),
                  _Nutrient(label: 'Fat', value: figures.fatG, unit: 'g'),
                  for (final MinorNutrient nutrient in MinorNutrient.values)
                    _Nutrient(
                      label: nutrient.label,
                      value: figures.minor(nutrient),
                      unit: nutrient.unit,
                    ),
                ],
                const SizedBox(height: HearthSpacing.xl),
                // The way on to the figures as fields, named rather than
                // implied. Opening the editor used to be the only way to
                // read a portion in another unit, which put every such
                // glance one slip from an edit; now it is the way to make
                // one deliberately.
                OutlinedButton(
                  key: const Key('detail-edit-food'),
                  onPressed: () => context.push('/food/${food.id}'),
                  child: const Text('Edit food'),
                ),
                const SizedBox(height: HearthSpacing.sm),
                OutlinedButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('Go back'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A count with no trailing ".0", which is how a person says it.
  static String _trim(double value) {
    final String text = value.toStringAsFixed(1);
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }

  static String _sourceLabel(FoodSource source) => switch (source) {
    FoodSource.openFoodFacts => 'Open Food Facts',
    FoodSource.usda => 'USDA',
    FoodSource.manual => 'Entered by hand',
    FoodSource.aiEstimate => 'AI estimate',
    FoodSource.restaurant => 'Restaurant nutrition',
  };
}

class _Nutrient extends StatelessWidget {
  const _Nutrient({
    required this.label,
    required this.value,
    required this.unit,
  });

  final String label;
  final double? value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final double? amount = value;
    final String reading = amount == null || !amount.isFinite
        ? 'Unknown'
        : '${_number(amount)} $unit';
    return Semantics(
      label: '$label: $reading',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: HearthSpacing.sm),
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final Widget name = Text(label, style: context.text.body);
            final Widget number = Text(reading, style: context.text.ingredient);
            if (MediaQuery.textScalerOf(context).scale(16) > 24) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[name, number],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(child: name),
                const SizedBox(width: HearthSpacing.md),
                Flexible(child: number),
              ],
            );
          },
        ),
      ),
    );
  }

  static String _number(double value) {
    final String number = value
        .abs()
        .toStringAsFixed(1)
        .replaceFirst(RegExp(r'\.0$'), '');
    return value < 0 ? '−$number' : number;
  }
}

class _FoodMessage extends StatelessWidget {
  const _FoodMessage({
    required this.title,
    required this.message,
    this.onRetry,
  });

  final String title;
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => CentredMessage(
    children: <Widget>[
      Semantics(
        header: true,
        child: Text(
          title,
          style: context.text.sectionHeader,
          textAlign: TextAlign.center,
        ),
      ),
      const SizedBox(height: HearthSpacing.sm),
      Text(message, style: context.text.body, textAlign: TextAlign.center),
      const SizedBox(height: HearthSpacing.lg),
      if (onRetry != null) ...<Widget>[
        FilledButton(onPressed: onRetry, child: const Text('Retry')),
        const SizedBox(height: HearthSpacing.sm),
      ],
      OutlinedButton(
        onPressed: () => Navigator.of(context).maybePop(),
        child: const Text('Go back'),
      ),
    ],
  );
}
