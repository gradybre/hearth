import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/a11y/accessibility.dart';
import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/screen_title.dart';
import '../../domain/foods/food_concept.dart';
import '../../domain/models/food.dart';

/// What the household has decided about matching, in one place (screen S24,
/// spec §5.3; review F05, F17, Q2).
///
/// Two separate things that both answer "which food did you mean", and which
/// nothing in the app had ever shown side by side:
///
/// * a **preferred food** is what this household buys — the black beans in
///   the cupboard. It answers any recipe line naming that food.
/// * a **remembered wording** answers one particular form of words. "evoo"
///   means your extra virgin olive oil, and nothing else does.
///
/// Remembering became an opt-in tick in Phase 1, which is what made this
/// screen necessary: a decision somebody takes deliberately is a decision
/// they are entitled to see again, and to undo. Before this, the only route
/// to undoing a remembered wording was to match the line to something else
/// and hope — and a wording remembered by the other phone was invisible here
/// altogether.
class MatchingPreferencesScreen extends ConsumerStatefulWidget {
  const MatchingPreferencesScreen({super.key});

  @override
  ConsumerState<MatchingPreferencesScreen> createState() =>
      _MatchingPreferencesScreenState();
}

class _MatchingPreferencesScreenState
    extends ConsumerState<MatchingPreferencesScreen> {
  /// The remembered wordings, read once and re-read after a Forget.
  ///
  /// A future rather than a stream: the table has no live query, and the only
  /// thing that changes it from this screen is this screen.
  late Future<Map<String, String>> _remembered = _read();

  Future<Map<String, String>> _read() =>
      ref.read(ingredientMatchRepositoryProvider).allFor();

  Future<void> _forget(String wording) async {
    await ref.read(ingredientMatchRepositoryProvider).forget(wording);
    if (!mounted) return;
    // No confirmation toast. The row leaving the list is the feedback, and a
    // SnackBar here would be a four-second timer left running on a screen
    // somebody is about to leave — which in this app's widget tests is a
    // teardown that hangs rather than fails.
    // A block, not an arrow: an arrow body returns the assigned value, and
    // `setState` refuses a closure that returns a Future outright.
    setState(() {
      _remembered = _read();
    });
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final double gutter = MediaQuery.sizeOf(context).width >= 840
        ? HearthSpacing.gutterExpanded
        : HearthSpacing.gutterCompact;
    final AsyncValue<List<Food>> library = ref.watch(foodLibraryProvider);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        title: Text('Hearth Nutrition', style: context.text.sectionHeader),
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.all(gutter),
          children: <Widget>[
            const ScreenTitle('Household preferences'),
            const SizedBox(height: HearthSpacing.xs),
            Text(
              'Used for future recipes.',
              style: context.text.body.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: HearthSpacing.lg),
            // The distinction the whole screen rests on, said before either
            // list rather than left to be inferred from two headings.
            const _Note(
              title: 'Two different choices',
              body:
                  'A preferred food is what you buy. A remembered match '
                  'answers specific recipe wording.',
            ),
            const SizedBox(height: HearthSpacing.xl),
            Text('Foods you prefer', style: context.text.screenSection),
            const SizedBox(height: HearthSpacing.sm),
            library.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object error, StackTrace stack) =>
                  Text('Could not read your foods.', style: context.text.body),
              data: (List<Food> all) => _preferred(context, all),
            ),
            const SizedBox(height: HearthSpacing.xl),
            Text('Remembered wording', style: context.text.screenSection),
            const SizedBox(height: HearthSpacing.sm),
            FutureBuilder<Map<String, String>>(
              future: _remembered,
              builder:
                  (
                    BuildContext context,
                    AsyncSnapshot<Map<String, String>> snapshot,
                  ) {
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    return library.maybeWhen(
                      data: (List<Food> all) =>
                          _wordings(context, snapshot.data!, all),
                      orElse: () => const SizedBox.shrink(),
                    );
                  },
            ),
            const SizedBox(height: HearthSpacing.xl),
            // The two sentences somebody needs before they touch anything
            // here: which signal wins, and that neither rewrites history.
            Text(
              'Remembered wording wins over a general preference. Changing a '
              'preference will not rewrite saved recipes or past logs.',
              style: context.text.metadata.copyWith(color: colors.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  /// The household's preferred foods, grouped by what they are.
  ///
  /// Grouped because several can be preferred at once on purpose: whole, 2%
  /// and non-fat milk are three different things somebody buys, and a recipe
  /// line that names no type is answered by a short menu rather than a guess.
  /// A flat list would read as three competing answers to one question.
  Widget _preferred(BuildContext context, List<Food> all) {
    final List<Food> defaults = <Food>[
      for (final Food food in all)
        if (food.isDefault && !food.isDeleted) food,
    ];
    if (defaults.isEmpty) {
      return Text(
        'None yet. Mark a food as one you prefer from its own screen, and '
        'recipe lines naming it will use it.',
        style: context.text.body.copyWith(color: context.colors.textSecondary),
      );
    }

    // Keyed by the food's base words, which is what makes whole milk and 2%
    // milk one entry rather than two competing ones. `FoodConcept` already
    // draws this line for matching; grouping by the same key means the screen
    // and the matcher never disagree about what counts as "the same food".
    final Map<String, List<Food>> byConcept = <String, List<Food>>{};
    for (final Food food in defaults) {
      final List<String> base = FoodConcept.of(food.name).base.toList()..sort();
      final String key = base.isEmpty
          ? food.name.toLowerCase()
          : base.join(' ');
      byConcept.putIfAbsent(key, () => <Food>[]).add(food);
    }
    final List<String> concepts = byConcept.keys.toList()..sort();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final String concept in concepts)
          _PreferenceRow(
            key: Key('preferred-$concept'),
            concept: concept,
            foods: byConcept[concept]!,
          ),
      ],
    );
  }

  Widget _wordings(
    BuildContext context,
    Map<String, String> remembered,
    List<Food> all,
  ) {
    if (remembered.isEmpty) {
      return Text(
        'None yet. When you match an ingredient you can tick "Remember this '
        'choice", and the wording will appear here.',
        style: context.text.body.copyWith(color: context.colors.textSecondary),
      );
    }

    final Map<String, Food> byId = <String, Food>{
      for (final Food food in all) food.id: food,
    };
    final List<String> wordings = remembered.keys.toList()..sort();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final String wording in wordings)
          _WordingRow(
            key: Key('remembered-$wording'),
            wording: wording,
            // A food the other phone deleted leaves a wording pointing at
            // nothing. Said plainly rather than hidden: a rule that answers
            // with a food nobody has is still a rule, and the way to be rid
            // of it is the same Forget.
            food: byId[remembered[wording]],
            onForget: () => _forget(wording),
          ),
      ],
    );
  }
}

/// An inset note with an accent edge — the review's standing shape for a
/// sentence somebody needs before they act.
class _Note extends StatelessWidget {
  const _Note({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(left: BorderSide(color: colors.accent, width: 3)),
      ),
      padding: const EdgeInsets.all(HearthSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: context.text.body.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: HearthSpacing.xxs),
          Text(
            body,
            style: context.text.body.copyWith(color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// One thing the household prefers, and how many foods answer for it.
class _PreferenceRow extends StatelessWidget {
  const _PreferenceRow({required this.concept, required this.foods, super.key});

  final String concept;
  final List<Food> foods;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final bool several = foods.length > 1;
    final Food first = foods.first;
    final bool reflow = A11y.scaleOf(context) >= A11y.reflowThreshold;

    final Widget facts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          // The concept is a key — lower-cased base words — so it is
          // sentence-cased for the heading it becomes.
          several ? _sentenceCase(concept) : first.name,
          style: context.text.sectionHeader,
        ),
        const SizedBox(height: HearthSpacing.xxs),
        if (several) ...<Widget>[
          Text(
            '${foods.map((Food food) => food.name).join(' and ')} '
            'both preferred',
            style: context.text.body.copyWith(color: colors.textSecondary),
          ),
          Text(
            'Recipes without a type will ask.',
            style: context.text.body.copyWith(color: colors.textSecondary),
          ),
        ] else if (first.brand case final String brand)
          Text(
            brand,
            style: context.text.body.copyWith(color: colors.textSecondary),
          ),
      ],
    );

    final Widget action = TextButton(
      key: Key('preferred-action-$concept'),
      // One food to change, or several to look through: the word says which
      // it is before the tap rather than after it.
      onPressed: () => context.push('/food/${first.id}'),
      child: Text(several ? 'Manage' : 'Change'),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: HearthSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (reflow) ...<Widget>[
            facts,
            Align(alignment: Alignment.centerLeft, child: action),
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(child: facts),
                const SizedBox(width: HearthSpacing.sm),
                action,
              ],
            ),
          Divider(color: colors.outline, height: HearthSpacing.lg),
        ],
      ),
    );
  }
}

/// One remembered form of words, and what it answers with.
String _sentenceCase(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

class _WordingRow extends StatelessWidget {
  const _WordingRow({
    required this.wording,
    required this.food,
    required this.onForget,
    super.key,
  });

  final String wording;
  final Food? food;
  final VoidCallback onForget;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final bool reflow = A11y.scaleOf(context) >= A11y.reflowThreshold;

    final Widget facts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('"$wording"', style: context.text.sectionHeader),
        const SizedBox(height: HearthSpacing.xxs),
        Row(
          children: <Widget>[
            if (food == null) ...<Widget>[
              // Never colour alone (§6.3).
              Icon(Icons.error_outline, size: 16, color: colors.error),
              const SizedBox(width: HearthSpacing.xs),
            ],
            Expanded(
              child: Text(
                food == null
                    ? 'The food this answered with is no longer here.'
                    : food!.brand == null
                    ? food!.name
                    : '${food!.name} · ${food!.brand}',
                style: context.text.body.copyWith(color: colors.textSecondary),
              ),
            ),
          ],
        ),
      ],
    );

    final Widget action = TextButton(
      key: Key('forget-$wording'),
      onPressed: onForget,
      child: const Text('Forget'),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: HearthSpacing.sm),
      child: Semantics(
        container: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (reflow) ...<Widget>[
              facts,
              Align(alignment: Alignment.centerLeft, child: action),
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(child: facts),
                  const SizedBox(width: HearthSpacing.sm),
                  action,
                ],
              ),
            Divider(color: colors.outline, height: HearthSpacing.lg),
          ],
        ),
      ),
    );
  }
}
