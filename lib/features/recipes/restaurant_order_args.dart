import 'package:flutter/foundation.dart';

import '../plan/logging_intent.dart';
import 'recipe_draft.dart';

/// What the order review was opened with (S20).
@immutable
class RestaurantOrderArgs {
  const RestaurantOrderArgs({
    required this.draft,
    required this.restaurant,
    this.intent,
    this.variationOf,
    this.variationPhotoUrl,
    this.variationSourceRecipeId,
  });

  final RecipeDraft draft;
  final String restaurant;
  final LoggingIntent? intent;
  final String? variationOf;
  final String? variationPhotoUrl;
  final String? variationSourceRecipeId;
}
