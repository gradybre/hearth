import 'package:flutter/material.dart';

import '../../domain/recipes/recipe_artwork.dart';
import '../theme/hearth_colors.dart';
import '../theme/hearth_theme.dart';

/// The drawings that have actually been made.
///
/// All of them, as of 28 November 2026. The registry in
/// `recipe_artwork.dart` names every drawing the app knows how to ask for
/// and was allowed to run ahead of the artist; the set below used to be
/// the shorter list of the six that existed. The other hundred and
/// forty-four arrived together, and the two lists are now the same list.
///
/// Derived rather than retyped. A hand-kept copy of a hundred and fifty
/// ids is a hundred and fifty chances to mistype one, and a mistyped id
/// is a row that silently loses its picture.
/// `artwork_brief_matches_the_registry_test.dart` holds the other
/// direction: that every id here has a file on disk.
Set<String> get kArtworkShipped => <String>{
  for (final RecipeArtwork art in kRecipeArtwork) art.id,
};

/// The Home screen's own mark: a drawing of a room rather than of a dish.
///
/// Separate from [RecipeArt] because the rules are different. A recipe
/// icon is square, line work on transparency, and tinted to the text
/// colour so one file serves both themes. The room marks are painted —
/// the pot on board A1 carries a terracotta wash and a sprig of thyme
/// past its right edge — so they keep their own colour and their own
/// proportions, and they are not in the recipe registry.
class HearthMark extends StatelessWidget {
  const HearthMark({required this.asset, required this.width, super.key});

  /// A basename under `assets/art/`, without the extension.
  final String asset;

  /// The drawing runs to this width and takes whatever height it needs.
  final double width;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Image.asset(
      'assets/art/$asset.png',
      width: width,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      errorBuilder: (BuildContext _, Object _, StackTrace? _) =>
          const SizedBox.shrink(),
    ),
  );
}

/// A drawing of the *kind* of thing a recipe is (spec §5.2, §6.1).
///
/// Below a recipe's own photograph and above its own sketch: a photograph
/// is this dish, a sketch is this recipe's doodle of itself, and this is the
/// house's drawing of the category. Nothing at all when the category has no
/// drawing yet, which is most of them to begin with — the caller falls
/// through.
///
/// **Tinted, not painted.** The art is single-tone line work on
/// transparency, and the colour comes from the theme through a `srcIn`
/// blend. That is what makes one file correct in light and dark, and it is
/// the same bargain [HearthSketch] makes with vector marks: §6.1 ships both
/// themes from day one, so art with its own colours would be wrong in one
/// of them. Grain and shading survive it, because they live in the alpha.
///
/// Decorative. The recipe's name carries the meaning, and a screen reader
/// announcing "drawing of a stew pot" in front of "Weeknight chilli" reads
/// the decoration twice and the recipe once (spec §6.3).
class RecipeArt extends StatelessWidget {
  const RecipeArt({
    required this.artworkId,
    required this.size,
    this.color,
    this.shipped,
    super.key,
  });

  /// From `pickRecipeArtwork`, or null when nothing fitted.
  final String? artworkId;

  final double size;

  /// Defaults to the body text colour, like every other drawing in the app.
  final Color? color;

  /// Which drawings exist. Injectable so a test can stand one up without
  /// the app having to ship it.
  final Set<String>? shipped;

  /// Where a drawing lives once it has been made.
  ///
  /// PNG, and 256 points square. They arrived at 1024, which is 32MB of
  /// app for pictures drawn 72 points wide — 216 device pixels on the
  /// densest phone Hearth runs on. 256 is the smallest size that still
  /// covers that, and it costs 8.5MB. WebP would cost a third of it
  /// again; nothing on this machine encodes it.
  static String assetFor(String id) => 'assets/art/$id.png';

  /// Whether this would draw anything.
  ///
  /// For a caller deciding on layout before it builds — a row leaves no gap
  /// where a picture was never going to appear.
  bool get hasArt =>
      artworkId != null && (shipped ?? kArtworkShipped).contains(artworkId);

  @override
  Widget build(BuildContext context) {
    if (!hasArt) return const SizedBox.shrink();
    final HearthColors colors = context.colors;
    return ExcludeSemantics(
      child: Image.asset(
        assetFor(artworkId!),
        width: size,
        height: size,
        color: color ?? colors.textSecondary,
        // The art is line work on transparency, so the tint is the whole of
        // its colour and the alpha carries the drawing.
        colorBlendMode: BlendMode.srcIn,
        filterQuality: FilterQuality.medium,
        // Belt and braces. The set above is meant to make this unreachable;
        // if the two ever disagree, a recipe row loses its picture rather
        // than the screen losing a frame.
        errorBuilder: (BuildContext _, Object _, StackTrace? _) =>
            const SizedBox.shrink(),
      ),
    );
  }
}
