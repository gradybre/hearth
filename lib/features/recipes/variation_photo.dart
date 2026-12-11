import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/local/hearth_database.dart';
import '../../data/local/recipe_photo_store.dart';

/// Keeps a saved usual's picture on the variation made from it (spec §5.2).
///
/// A variation is a new recipe, so it starts with no photograph — and the
/// one thing somebody recognises an order by is the picture of it. Written
/// once here rather than in each screen that saves a variation: every line
/// below is a case that was got wrong at least once.
///
/// **A local file the variation already owns always wins.** A failed copy
/// leaves the saved variation available for a photo choice, and a retry must
/// not overwrite the choice that was made in between. A downloaded cache of
/// the inherited URL does not count as owned — it may be older than the
/// usual's current local image this retry is meant to retain.
///
/// **Then the source's own bytes**, independently owned by the new recipe: a
/// URL can describe an older uploaded image while a replacement is already
/// visible on this device.
///
/// **Then the URL**, and only if the variation has no photo at all.
Future<void> retainVariationPhoto(
  WidgetRef ref, {
  required String variationId,
  required String? sourceId,
  required String? photoUrl,
}) async {
  if (sourceId != null && sourceId != variationId) {
    final RecipePhotoStore photos = ref.read(recipePhotoStoreProvider);
    final bool hasIndependentPhoto = await photos
        .watchRow(variationId)
        .map(
          (RecipePhotoRow? row) =>
              row?.fileName != null &&
              (row!.remotePath == null || row.remotePath != photoUrl),
        )
        .first;
    if (hasIndependentPhoto && await photos.fileFor(variationId) != null) {
      return;
    }
    if (await photos.fileNameFor(sourceId) != null) {
      final File? source = await photos.fileFor(sourceId);
      if (source != null) {
        await photos.save(
          recipeId: variationId,
          bytes: await source.readAsBytes(),
          extension: source.path.split('.').last,
          now: DateTime.now(),
        );
        return;
      }
    }
  }
  if (photoUrl case final String fallback) {
    await ref
        .read(recipeRepositoryProvider)
        .setPhotoUrl(variationId, fallback, onlyIfMissing: true);
  }
}
