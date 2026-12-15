import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../data/adapters/recipe_ai.dart';
import '../../domain/models/food_profile.dart';
import 'ai_recipe_mapper.dart';
import 'recipe_chat_controller.dart';
import 'recipe_import_controller.dart';

/// Writing a recipe by talking about it (spec §5.4).
///
/// Private to you — the conversation is never a household surface, even though
/// the recipe becomes shared the moment it is saved. Saving goes through the
/// same editor as everything else, so a generated recipe is read before it
/// lands and its macros come from real data rather than the model's.
class RecipeChatScreen extends ConsumerStatefulWidget {
  const RecipeChatScreen({super.key});

  @override
  ConsumerState<RecipeChatScreen> createState() => _RecipeChatScreenState();
}

class _RecipeChatScreenState extends ConsumerState<RecipeChatScreen> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();

  /// One review screen at a time. Two taps on Save before the first route
  /// settles used to push two editors, and backing out of those left you on
  /// a second copy of a screen you thought you had finished with.
  bool _saving = false;

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final String text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    setState(() {});
    await ref.read(recipeChatProvider.notifier).send(text);
    _toBottom();
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  /// Into the editor, which is where a recipe is read before it is saved.
  ///
  /// The editor pops the new recipe's id when a save lands and nothing when
  /// it is backed out of, and that difference is the whole of what this needs
  /// to know. It used to ask for neither: `push<void>` threw the id away, so
  /// a save and a cancel came back indistinguishable and both left you on the
  /// conversation that produced the recipe. That reads exactly like a save
  /// that did not happen — the recipe *was* written, and the only evidence
  /// was a screen you had to go and look for. Worse, the obvious way out of
  /// it is backing out of the chat by hand, which lands on whatever was
  /// underneath with the chat's keyboard still up.
  ///
  /// So a saved recipe ends the conversation, which is what the import
  /// screen's review step already does with the same two outcomes.
  Future<void> _save(AiRecipe recipe) async {
    if (_saving) return;
    _saving = true;
    try {
      final String? saved = await context.push<String>(
        '/recipe/new',
        extra: RecipeImportResult(
          draft: AiRecipeMapper.toDraft(recipe),
          uncertain: recipe.uncertain,
          estimates: recipe.estimates,
        ),
      );
      if (!mounted) return;

      // Backed out of the review. The conversation stays exactly as it was,
      // so a second look, or another turn of it, does not start from nothing.
      if (saved == null) return;

      // The input holds focus across the push, so the keyboard comes back up
      // with the chat on the way out. Dropped before the route goes, or it
      // rides along over the screen underneath.
      FocusScope.of(context).unfocus();
      ref.read(recipeChatProvider.notifier).reset();
      await Navigator.of(context).maybePop();
    } finally {
      _saving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final RecipeChatState state = ref.watch(recipeChatProvider);
    final RecipeChatController controller = ref.read(
      recipeChatProvider.notifier,
    );
    final double gutter = MediaQuery.sizeOf(context).width >= 840
        ? HearthSpacing.gutterExpanded
        : HearthSpacing.gutterCompact;

    final bool busy = state is RecipeChatThinking;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        title: Text('Homemade recipe', style: context.text.sectionHeader),
        actions: <Widget>[
          if (state.messages.isNotEmpty)
            TextButton(
              onPressed: busy ? null : controller.reset,
              child: const Text('Start over'),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: state.messages.isEmpty
                  ? _Opening(gutter: gutter)
                  : ListView(
                      controller: _scroll,
                      padding: EdgeInsets.all(gutter),
                      children: <Widget>[
                        for (final ChatMessage message in state.messages)
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: HearthSpacing.md,
                            ),
                            child: _Bubble(
                              message: message,
                              onSave: message.recipe == null
                                  ? null
                                  : () => _save(message.recipe!),
                            ),
                          ),
                        if (busy) const _Thinking(),
                        if (state is RecipeChatFailed)
                          _Failed(
                            message: state.message,
                            onRetry: state.canRetry ? controller.retry : null,
                          ),
                      ],
                    ),
            ),
            _Composer(
              controller: _input,
              enabled: !busy,
              onChanged: (_) => setState(() {}),
              onSend: _send,
            ),
          ],
        ),
      ),
    );
  }
}

/// What to say first, and what Hearth already knows.
class _Opening extends ConsumerWidget {
  const _Opening({required this.gutter});

  final double gutter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final HearthColors colors = context.colors;
    final FoodProfile profile =
        ref.watch(foodProfileProvider).value ?? FoodProfile.empty('');

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(gutter),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('Create a recipe', style: context.text.recipeTitle),
              const SizedBox(height: HearthSpacing.xs),
              Text(
                "Describe what you'd like to make.",
                style: context.text.body.copyWith(color: colors.textSecondary),
              ),
              const SizedBox(height: HearthSpacing.sm),
              Text(
                '"A high-protein weeknight pasta for two." Then change your '
                'mind as often as you like — make it spicier, swap the '
                'chicken, cut the carbs.',
                style: context.text.body.copyWith(color: colors.textSecondary),
              ),
              const SizedBox(height: HearthSpacing.xl),
              // Says what is already known so it does not get restated, and
              // so nobody has to wonder whether an allergy was remembered.
              if (profile.isEmpty)
                const _Note(
                  icon: Icons.person_outline,
                  text:
                      'Your food profile is empty. Fill it in and Hearth '
                      'will be told your allergies and dislikes without you '
                      'saying them again.',
                )
              else ...<Widget>[
                // Told, not guaranteed. The restrictions go into the
                // generator's prompt and nothing afterwards checks the
                // recipe that comes back, so "never uses peanuts" was a
                // promise this pipeline cannot keep (review N08). Still
                // shown, because the half that was right is that nobody
                // should have to wonder whether the allergy was
                // remembered.
                if (profile.allergies.isNotEmpty)
                  _Note(
                    icon: Icons.block,
                    text:
                        'Told to avoid ${profile.allergies.join(', ')}. '
                        'Check the ingredients.',
                  ),
                if (profile.dislikes.isNotEmpty)
                  _Note(
                    icon: Icons.thumb_down_outlined,
                    text: 'Told to avoid ${profile.dislikes.join(', ')}.',
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: HearthSpacing.sm),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 16, color: context.colors.textMuted),
        const SizedBox(width: HearthSpacing.sm),
        Expanded(
          child: Text(
            text,
            style: context.text.metadata.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ),
      ],
    ),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.onSave});

  final ChatMessage message;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final AiRecipe? recipe = message.recipe;

    return Align(
      alignment: message.fromUser
          ? Alignment.centerRight
          : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.85,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: message.fromUser ? colors.surfaceSunken : colors.surface,
            borderRadius: BorderRadius.circular(HearthRadius.md),
            border: Border.all(color: colors.outline),
          ),
          padding: const EdgeInsets.all(HearthSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(message.text, style: context.text.body),
              if (recipe != null) ...<Widget>[
                const SizedBox(height: HearthSpacing.md),
                Text(recipe.title, style: context.text.sectionHeader),
                const SizedBox(height: HearthSpacing.xxs),
                Text(
                  _summarise(recipe),
                  style: context.text.metadata.copyWith(
                    color: colors.textMuted,
                  ),
                ),
                const SizedBox(height: HearthSpacing.sm),
                // The sentence that keeps a written-out calorie figure from
                // being read as nutrition. What the model says about macros
                // is prose; the numbers come from matching each ingredient
                // to a food, which happens in the review (spec §5.4).
                Text(
                  'Nutrition is matched to food data during review. '
                  "Suggested figures aren't confirmed nutrition.",
                  style: context.text.metadata.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: HearthSpacing.md),
                SizedBox(
                  height: HearthTouch.minTarget,
                  child: FilledButton(
                    onPressed: onSave,
                    child: const Text('Review recipe draft'),
                  ),
                ),
                const SizedBox(height: HearthSpacing.sm),
                // CLAUDE.md rule 4, where the hand-off actually happens.
                Text(
                  'Nothing enters your library until you review and save.',
                  style: context.text.metadata.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static String _summarise(AiRecipe recipe) {
    final int lines = recipe.sections.fold(
      0,
      (int total, AiSection section) =>
          total +
          section.ingredientsText
              .split('\n')
              .where((String l) => l.trim().isNotEmpty)
              .length,
    );
    return <String>[
      if (recipe.servings != null) 'serves ${recipe.servings!.round()}',
      '$lines ingredients',
      // "in the oven" was wrong the first time it was seen: a stir-fry is not
      // baked, and the model does not say which it is.
      if (recipe.cookMinutes != null) '${recipe.cookMinutes} min cooking',
    ].join(' · ');
  }
}

class _Thinking extends StatelessWidget {
  const _Thinking();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: HearthSpacing.md),
    child: Row(
      children: <Widget>[
        const SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: HearthSpacing.sm),
        Semantics(
          liveRegion: true,
          child: Text(
            'Writing…',
            style: context.text.metadata.copyWith(
              color: context.colors.textMuted,
            ),
          ),
        ),
      ],
    ),
  );
}

/// A failure that left the conversation exactly where it was (spec §5.4).
class _Failed extends StatelessWidget {
  const _Failed({required this.message, required this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(HearthRadius.md),
        border: Border.all(color: colors.outline),
      ),
      padding: const EdgeInsets.all(HearthSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              // Never colour alone (§6.3).
              Icon(Icons.error_outline, size: 18, color: colors.error),
              const SizedBox(width: HearthSpacing.sm),
              Expanded(child: Text(message, style: context.text.body)),
            ],
          ),
          if (onRetry != null) ...<Widget>[
            const SizedBox(height: HearthSpacing.md),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: onRetry,
                child: const Text('Try again'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.enabled,
    required this.onChanged,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool enabled;
  final ValueChanged<String> onChanged;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final bool canSend = enabled && controller.text.trim().isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.outline)),
      ),
      padding: const EdgeInsets.all(HearthSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Expanded(
            child: TextField(
              controller: controller,
              enabled: enabled,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              onChanged: onChanged,
              onSubmitted: (_) => canSend ? onSend() : null,
              style: context.text.body,
              decoration: const InputDecoration(
                hintText: 'What would you like?',
                isDense: false,
              ),
            ),
          ),
          const SizedBox(width: HearthSpacing.sm),
          Semantics(
            button: true,
            label: 'Send',
            onTap: canSend ? onSend : null,
            excludeSemantics: true,
            child: IconButton.filled(
              icon: const Icon(Icons.arrow_upward),
              onPressed: canSend ? onSend : null,
            ),
          ),
        ],
      ),
    );
  }
}
