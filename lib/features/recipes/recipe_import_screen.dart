import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/a11y/accessibility.dart';
import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/form_section.dart';
import '../../app/widgets/labelled_field.dart';
import '../../app/widgets/screen_title.dart';
import '../../data/adapters/photo_picker.dart';
import '../../data/adapters/recipe_ai.dart';
import '../../data/adapters/shared_content.dart';
import 'ai_recipe_mapper.dart';
import 'recipe_import_controller.dart';

/// Which source an import is reading from (screens S12 and S13).
///
/// One screen per method, chosen on S11 before any field is shown. The old
/// screen asked all three at once — a picture strip, a link box, a paste box
/// and a notes box down one page — which is F18's density finding in its
/// purest form: four questions where the answer to three of them is "not that
/// one", and nothing saying so.
enum RecipeImportMethod {
  /// A page on the web (S12).
  link,

  /// Screenshots or photographs of the recipe (S13).
  photos,

  /// A recipe that arrived as words — a message, a DM. Reached from the link
  /// screen when a page cannot be read, rather than offered up front, because
  /// pasting the text of a page is the fallback for the link failing.
  text,
}

/// Bringing a recipe in from screenshots, a photo, or a link (spec §5.3).
///
/// The migration path off MacrosFirst, where a recipe spans two or three
/// screens — so several pictures make *one* recipe, not several. What comes
/// back opens in the editor to be read before it is saved; nothing is written
/// on the strength of an extraction alone (CLAUDE.md rule 4).
class RecipeImportScreen extends ConsumerStatefulWidget {
  const RecipeImportScreen({
    this.shared,
    this.method = RecipeImportMethod.photos,
    super.key,
  });

  /// What another app handed over, when the screen was opened by a share
  /// rather than by tapping Import (spec §5.3).
  final SharedContent? shared;

  /// Which source this screen is collecting.
  final RecipeImportMethod method;

  @override
  ConsumerState<RecipeImportScreen> createState() => _RecipeImportScreenState();
}

class _RecipeImportScreenState extends ConsumerState<RecipeImportScreen> {
  late RecipeImportMethod _method = widget.method;

  /// Whether the instructions-for-the-import section is open.
  ///
  /// Shut by default. It is the rarest field on the screen and the hardest to
  /// explain, and leaving it open put two paragraphs of prose between the
  /// thing you came to do and the button that does it.
  bool _notesOpen = false;

  /// Whether the review screen is already open for this extraction.
  ///
  /// Belt and braces alongside listening for the transition rather than the
  /// state: opening the review twice saves the recipe twice, and this screen
  /// has already done that once.
  bool _reviewing = false;

  @override
  void initState() {
    super.initState();
    if (widget.shared case final SharedContent shared) {
      // A share picks the method from what was actually shared, because the
      // sharer chose the method by choosing what to share. Pictures win: a
      // share that carries both is a screenshot with the page's address
      // attached, and the picture is the thing with the recipe in it.
      _method = shared.images.isNotEmpty
          ? RecipeImportMethod.photos
          : shared.url.trim().isNotEmpty
          ? RecipeImportMethod.link
          : RecipeImportMethod.text;
      // After the first frame: the controller is a Riverpod notifier and
      // writing to it during initState would rebuild a widget that is still
      // being built.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(recipeImportProvider.notifier).addShared(shared);
      });
    }
  }

  /// Hands the extraction to the editor, which is the review screen.
  Future<void> _review(AiRecipe recipe) async {
    if (_reviewing) return;
    _reviewing = true;

    final RecipeImportController controller = ref.read(
      recipeImportProvider.notifier,
    );
    try {
      final String? saved = await context.push<String>(
        '/recipe/new',
        extra: RecipeImportResult(
          draft: AiRecipeMapper.toDraft(recipe),
          uncertain: recipe.uncertain,
        ),
      );
      if (!mounted) return;

      if (saved == null) {
        // Backed out of the review. Leave the pictures where they are so a
        // second look, or a different set, does not start from nothing.
        controller.clearResult();
        return;
      }

      controller.reset();
      if (mounted) Navigator.of(context).maybePop();
    } finally {
      _reviewing = false;
    }
  }

  /// What this screen is collecting, as a title and a one-line source.
  ///
  /// The picture count lives here rather than on a line of its own under the
  /// cards: at ten pictures that line is two screens down, which is no use to
  /// somebody wondering how many they have.
  (String, String, IconData) _heading(RecipeImportState state) =>
      switch (_method) {
        RecipeImportMethod.link => (
          'Import a recipe',
          'From a link',
          Icons.link_outlined,
        ),
        RecipeImportMethod.photos => (
          'Import photos',
          state.images.isEmpty
              ? 'Up to ${RecipeImportController.maxImages} images'
              : '${state.images.length} of '
                    '${RecipeImportController.maxImages} pictures',
          Icons.photo_library_outlined,
        ),
        RecipeImportMethod.text => (
          'Import a recipe',
          'From text you paste',
          Icons.notes_outlined,
        ),
      };

  /// Whether *this* method has what it needs.
  ///
  /// Method-scoped rather than the state's own [RecipeImportState
  /// .hasSomethingToRead], which answers for everything the controller holds:
  /// after switching from the link screen to the photo one, a leftover link
  /// would enable a button that reads "Read 0 images".
  bool _ready(RecipeImportState state) => switch (_method) {
    RecipeImportMethod.link =>
      state.url.trim().isNotEmpty && state.linkProblem == null,
    RecipeImportMethod.photos => state.images.isNotEmpty,
    RecipeImportMethod.text => state.text.trim().isNotEmpty,
  };

  String _readLabel(RecipeImportState state) => switch (_method) {
    RecipeImportMethod.link => 'Read recipe',
    RecipeImportMethod.photos =>
      state.images.length == 1
          ? 'Read 1 image'
          : 'Read ${state.images.length} images',
    RecipeImportMethod.text => 'Read the text',
  };

  void _switchTo(RecipeImportMethod method) => setState(() => _method = method);

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final RecipeImportState state = ref.watch(recipeImportProvider);
    final RecipeImportController controller = ref.read(
      recipeImportProvider.notifier,
    );
    final double gutter = MediaQuery.sizeOf(context).width >= 840
        ? HearthSpacing.gutterExpanded
        : HearthSpacing.gutterCompact;
    final bool reflow = A11y.scaleOf(context) >= A11y.reflowThreshold;

    // Listened for rather than read out of the state, because this navigates.
    //
    // Scheduling the push from build() meant every rebuild that happened while
    // the state was Done pushed another review — a keyboard dismissing during
    // the transition was enough — and importing two images once produced three
    // identical recipes. ref.listen fires on the *change* into Done, which
    // happens exactly once per reading.
    ref.listen<RecipeImportState>(recipeImportProvider, (
      RecipeImportState? previous,
      RecipeImportState next,
    ) {
      if (next is RecipeImportDone && previous is! RecipeImportDone) {
        _review(next.recipe);
      }
    });

    final bool busy = state is RecipeImportReading;
    final (String title, String source, IconData icon) = _heading(state);

    final List<Widget> body = <Widget>[
      ScreenTitle(title),
      const SizedBox(height: HearthSpacing.xs),
      // The source said as an icon *and* a word: which method you are on is
      // the one fact this screen must not leave to be inferred from which
      // fields happen to be below it.
      Row(
        children: <Widget>[
          Icon(icon, size: 18, color: colors.textSecondary),
          const SizedBox(width: HearthSpacing.sm),
          Expanded(
            child: Text(
              source,
              style: context.text.body.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ),
      const SizedBox(height: HearthSpacing.lg),
      ...switch (_method) {
        RecipeImportMethod.link => _link(context, state, controller, busy),
        RecipeImportMethod.photos => _photos(context, state, controller, busy),
        RecipeImportMethod.text => _text(context, state, controller, busy),
      },
      const SizedBox(height: HearthSpacing.md),
      FormSection(
        title: 'Instructions for the import',
        expanded: _notesOpen,
        onExpandedChanged: (bool open) => setState(() => _notesOpen = open),
        summary: state.notes.trim().isEmpty ? null : 'Added',
        children: <Widget>[
          Text(
            'Instructions for the reading itself, which win over what the '
            'source says. Fixing it afterwards is a conversation in the '
            'editor.',
            style: context.text.metadata.copyWith(color: colors.textMuted),
          ),
          const SizedBox(height: HearthSpacing.sm),
          LabelledField(
            label: 'Anything I should know?',
            value: state.notes,
            onChanged: controller.setNotes,
            enabled: !busy,
            maxLines: 3,
            keyboardType: TextInputType.multiline,
            fieldKey: const Key('import-notes'),
            hint: 'Take the higher number in any range. This serves 6, not 4.',
          ),
        ],
      ),
      const SizedBox(height: HearthSpacing.md),
      Divider(color: colors.outline, height: 1),
      const SizedBox(height: HearthSpacing.lg),
      // Said on the screen that starts the reading, not only on the one that
      // ends it: nothing an extraction produces is written without somebody
      // reading it first (CLAUDE.md rule 4).
      Text("You'll review the result", style: context.text.screenSection),
      const SizedBox(height: HearthSpacing.xs),
      Text(
        'Check ingredients, servings and directions. Uncertain amounts will '
        'be marked.',
        style: context.text.body.copyWith(color: colors.textSecondary),
      ),
      const SizedBox(height: HearthSpacing.lg),
      ..._otherWay(context),
      if (state is RecipeImportReading) ...<Widget>[
        const SizedBox(height: HearthSpacing.lg),
        _Reading(what: state.what),
      ],
      if (state is RecipeImportFailed) ...<Widget>[
        const SizedBox(height: HearthSpacing.lg),
        _Failed(
          message: state.message,
          onRetry: state.canRetry ? controller.retry : null,
          // §5.3's fail-soft with somewhere to go: a page that will not be
          // read is still a page whose text can be pasted, and the link and
          // the notes are both still here.
          onPasteText: _method == RecipeImportMethod.text
              ? null
              : () => _switchTo(RecipeImportMethod.text),
        ),
      ],
    ];

    final Widget action = SizedBox(
      height: HearthTouch.minTarget,
      child: FilledButton(
        key: const Key('import-read'),
        onPressed: busy || !_ready(state) ? null : controller.read,
        child: Text(busy ? 'Reading…' : _readLabel(state)),
      ),
    );

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        title: Text('Homemade recipe', style: context.text.sectionHeader),
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.all(gutter),
          children: <Widget>[
            ...body,
            // Past the reflow threshold a pinned footer leaves about two
            // lines of the screen for the thing it is asking about, so it
            // joins the scroll instead.
            if (reflow) ...<Widget>[
              const SizedBox(height: HearthSpacing.xl),
              action,
            ],
          ],
        ),
      ),
      bottomNavigationBar: reflow
          ? null
          : SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  gutter,
                  HearthSpacing.sm,
                  gutter,
                  HearthSpacing.md,
                ),
                child: action,
              ),
            ),
    );
  }

  /// A web address, and the clipboard button that saves typing one in.
  List<Widget> _link(
    BuildContext context,
    RecipeImportState state,
    RecipeImportController controller,
    bool busy,
  ) => <Widget>[
    LabelledField(
      label: 'Recipe link',
      value: state.url,
      onChanged: controller.setUrl,
      enabled: !busy,
      keyboardType: TextInputType.url,
      hint: 'https://…',
      fieldKey: const Key('import-link'),
    ),
    const SizedBox(height: HearthSpacing.sm),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        key: const Key('import-paste-link'),
        onPressed: busy
            ? null
            : () async {
                final ClipboardData? data = await Clipboard.getData(
                  Clipboard.kTextPlain,
                );
                final String pasted = data?.text?.trim() ?? '';
                if (pasted.isNotEmpty) controller.setUrl(pasted);
              },
        child: const Text('Paste link'),
      ),
    ),
    // Said before a round trip is spent finding out. Instagram and TikTok
    // serve a login wall to anything that is not a signed-in browser, so the
    // page comes back with no caption in it — and "that did not work" would
    // send someone to try it again.
    if (state.linkProblem case final String problem) ...<Widget>[
      const SizedBox(height: HearthSpacing.md),
      _CannotRead(problem: problem),
    ],
  ];

  /// The pictures, in the order they will be read.
  List<Widget> _photos(
    BuildContext context,
    RecipeImportState state,
    RecipeImportController controller,
    bool busy,
  ) => <Widget>[
    if (state.images.isEmpty)
      Text(
        'A recipe that runs over two screens is two pictures, not two '
        'recipes. Add them in reading order.',
        style: context.text.body.copyWith(color: context.colors.textSecondary),
      ),
    for (int i = 0; i < state.images.length; i++) ...<Widget>[
      _PictureCard(
        key: Key('import-picture-$i'),
        index: i,
        total: state.images.length,
        photo: state.images[i],
        enabled: !busy,
        onReplace: () => controller.replacePhoto(i, PhotoOrigin.library),
        onMoveUp: i == 0 ? null : () => controller.movePhoto(i, i - 1),
        onMoveDown: i == state.images.length - 1
            ? null
            : () => controller.movePhoto(i, i + 1),
        onRemove: () => controller.removePhoto(i),
      ),
      const SizedBox(height: HearthSpacing.sm),
    ],
    if (state.images.length < RecipeImportController.maxImages)
      Row(
        children: <Widget>[
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('import-add-picture'),
              onPressed: busy
                  ? null
                  : () => controller.addPhotos(PhotoOrigin.library),
              icon: const Icon(Icons.add),
              label: Text(
                state.images.isEmpty ? 'Choose pictures' : 'Add another image',
              ),
            ),
          ),
          if (ref.read(photoPickerProvider).canUseCamera) ...<Widget>[
            const SizedBox(width: HearthSpacing.sm),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () => controller.addPhotos(PhotoOrigin.camera),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Take one'),
              ),
            ),
          ],
        ],
      )
    else
      Text(
        'That is all ${RecipeImportController.maxImages} pictures. Remove one '
        'to add another.',
        style: context.text.metadata.copyWith(color: context.colors.textMuted),
      ),
  ];

  /// A recipe that arrived as words.
  List<Widget> _text(
    BuildContext context,
    RecipeImportState state,
    RecipeImportController controller,
    bool busy,
  ) => <Widget>[
    Text(
      'A recipe sent as a message, or the text of a page that would not '
      'open — paste the whole thing.',
      style: context.text.body.copyWith(color: context.colors.textSecondary),
    ),
    const SizedBox(height: HearthSpacing.md),
    LabelledField(
      label: 'Recipe text',
      value: state.text,
      onChanged: controller.setText,
      enabled: !busy,
      maxLines: 8,
      keyboardType: TextInputType.multiline,
      hint: '2 lb ground beef…',
      fieldKey: const Key('import-text'),
    ),
    if (state.url.trim().isNotEmpty) ...<Widget>[
      const SizedBox(height: HearthSpacing.sm),
      Text(
        'Your link is kept with it: ${state.url.trim()}',
        style: context.text.metadata.copyWith(color: context.colors.textMuted),
      ),
    ],
  ];

  /// The other way at the same recipe, offered rather than hidden.
  ///
  /// The link screen points at photos because a page behind a login is the
  /// commonest reason an import fails, and a screenshot of it goes through
  /// the same reader. The photo screen points back for symmetry: somebody who
  /// came here with a URL in the clipboard should not have to go back twice.
  List<Widget> _otherWay(BuildContext context) {
    final (
      String label,
      String blurb,
      RecipeImportMethod to,
    ) = switch (_method) {
      RecipeImportMethod.link => (
        'Use photos instead',
        'Helpful when a page cannot be read.',
        RecipeImportMethod.photos,
      ),
      RecipeImportMethod.photos => (
        'Use a link instead',
        'If the recipe has a web address.',
        RecipeImportMethod.link,
      ),
      RecipeImportMethod.text => (
        'Use photos instead',
        'A screenshot reads as well as text.',
        RecipeImportMethod.photos,
      ),
    };

    return <Widget>[
      Semantics(
        button: true,
        label: '$label. $blurb',
        excludeSemantics: true,
        child: InkWell(
          key: const Key('import-other-way'),
          onTap: () => _switchTo(to),
          child: Container(
            constraints: const BoxConstraints(minHeight: HearthTouch.minTarget),
            padding: const EdgeInsets.symmetric(vertical: HearthSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(label, style: context.text.sectionHeader),
                      const SizedBox(height: HearthSpacing.xs),
                      Text(
                        blurb,
                        style: context.text.body.copyWith(
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  size: MediaQuery.textScalerOf(context).scale(20),
                  color: context.colors.accent,
                ),
              ],
            ),
          ),
        ),
      ),
    ];
  }
}

/// One picture, numbered, with what can be done to it.
///
/// Numbered because the order is read: the pictures are sent as one document
/// in the order they sit here, so a directions screenshot above an
/// ingredients one produces a recipe that reads backwards. The old horizontal
/// strip showed a thumbnail and a remove cross, and no way to say which came
/// first.
class _PictureCard extends StatelessWidget {
  const _PictureCard({
    required this.index,
    required this.total,
    required this.photo,
    required this.enabled,
    required this.onReplace,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onRemove,
    super.key,
  });

  final int index;
  final int total;
  final PickedPhoto photo;
  final bool enabled;
  final VoidCallback onReplace;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceSunken,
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
              ClipRRect(
                borderRadius: BorderRadius.circular(HearthRadius.sm),
                child: Image.memory(
                  photo.bytes,
                  width: 56,
                  height: 72,
                  fit: BoxFit.cover,
                  // A format Flutter cannot decode — HEIC on desktop, say —
                  // is still a picture the reader may cope with. Showing a
                  // tile rather than throwing keeps the import available.
                  errorBuilder:
                      (BuildContext context, Object error, StackTrace? stack) =>
                          Container(
                            width: 56,
                            height: 72,
                            color: colors.surface,
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.image_outlined,
                              color: colors.textMuted,
                            ),
                          ),
                ),
              ),
              const SizedBox(width: HearthSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Picture ${index + 1} of $total',
                      style: context.text.sectionHeader,
                    ),
                    const SizedBox(height: HearthSpacing.xs),
                    Text(
                      index == 0 ? 'Read first' : 'Read after picture $index',
                      style: context.text.metadata.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: HearthSpacing.sm),
          // Wrap rather than Row: four actions in words do not fit one line
          // on a 320pt phone, and at three times the text they do not fit two.
          Wrap(
            spacing: HearthSpacing.md,
            runSpacing: HearthSpacing.xs,
            children: <Widget>[
              TextButton(
                onPressed: enabled ? onReplace : null,
                child: const Text('Replace'),
              ),
              if (onMoveUp != null)
                TextButton(
                  key: Key('import-picture-up-$index'),
                  onPressed: enabled ? onMoveUp : null,
                  child: const Text('Move up'),
                ),
              if (onMoveDown != null)
                TextButton(
                  key: Key('import-picture-down-$index'),
                  onPressed: enabled ? onMoveDown : null,
                  child: const Text('Move down'),
                ),
              TextButton(
                key: Key('import-picture-remove-$index'),
                onPressed: enabled ? onRemove : null,
                child: const Text('Remove'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Reading extends StatelessWidget {
  const _Reading({required this.what});

  final String what;

  @override
  Widget build(BuildContext context) => Row(
    children: <Widget>[
      const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      const SizedBox(width: HearthSpacing.md),
      Expanded(
        child: Semantics(
          liveRegion: true,
          child: Text(
            'Reading $what. This takes a few seconds.',
            style: context.text.body.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ),
      ),
    ],
  );
}

/// A failure that kept everything the user chose (spec §5.3's fail-soft).
class _Failed extends StatelessWidget {
  const _Failed({
    required this.message,
    required this.onRetry,
    required this.onPasteText,
  });

  final String message;
  final VoidCallback? onRetry;

  /// The way round a page that will not be read, when there is one.
  final VoidCallback? onPasteText;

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
          if (onRetry != null || onPasteText != null) ...<Widget>[
            const SizedBox(height: HearthSpacing.md),
            Wrap(
              spacing: HearthSpacing.sm,
              runSpacing: HearthSpacing.xs,
              children: <Widget>[
                if (onRetry != null)
                  FilledButton(
                    key: const Key('import-retry'),
                    onPressed: onRetry,
                    child: const Text('Try again'),
                  ),
                if (onPasteText != null)
                  TextButton(
                    key: const Key('import-paste-text'),
                    onPressed: onPasteText,
                    child: const Text('Paste the text instead'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// A link Hearth already knows it cannot read, and the way round it.
///
/// Not an error — nothing has failed yet, and nothing needs to. It is the one
/// piece of UI whose whole job is to be honest about a limit and then be
/// useful anyway: a screenshot of the caption goes through the same reader
/// that §5.3 already calls the primary migration path.
class _CannotRead extends StatelessWidget {
  const _CannotRead({required this.problem});

  final String problem;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceSunken,
        borderRadius: BorderRadius.circular(HearthRadius.md),
        border: Border.all(color: colors.outline),
      ),
      child: Padding(
        padding: const EdgeInsets.all(HearthSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // Never colour alone (§6.3) — and this is information rather than
            // a warning, so it says so with a camera rather than a triangle.
            Icon(
              Icons.photo_camera_outlined,
              size: 18,
              color: colors.textMuted,
            ),
            const SizedBox(width: HearthSpacing.sm),
            Expanded(
              child: Text(
                problem,
                style: context.text.metadata.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
