import 'package:flutter/material.dart';

import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../data/adapters/label_reader.dart';
import 'food_draft.dart';
import '../plan/logging_intent.dart';

/// The recipe line a temporary food search or capture belongs to.
/// This is route context only; it is never a food field or a saved draft.
@immutable
class IngredientFoodCapture {
  const IngredientFoodCapture({
    required this.ingredientName,
    required this.authoredLine,
    this.recipeLineCount = 1,
  });

  final String ingredientName;
  final String authoredLine;
  final int recipeLineCount;
}

/// The existing food-route payload, accompanied by its ingredient context.
/// The router still accepts standalone [FoodDraft] and [LabelReading] extras.
@immutable
class IngredientFoodRouteExtra {
  const IngredientFoodRouteExtra({
    this.capture,
    this.draft,
    this.label,
    this.intent,
  });

  /// Nullable since the extra gained [intent].
  ///
  /// A food created from a meal has a draft and an intent and no ingredient
  /// capture at all — there is no recipe line it came from. Before, the only
  /// way to carry two things was to also have a capture, and the bare
  /// `draft ?? label` fallback could carry exactly one.
  final IngredientFoodCapture? capture;
  final FoodDraft? draft;
  final LabelReading? label;

  /// The meal this food is being created for, when it is being created from
  /// one (spec §5.2, S01–S05).
  ///
  /// Carried through the route rather than left to the calling sheet staying
  /// mounted. Before this, `external_food_results.dart` pushed `/food/new`
  /// and got back a bare food id: the date, the slot and plan-vs-log survived
  /// only because the sheet underneath happened to still be there. Anything
  /// that re-derived them at the far end would have recovered *today's*, so a
  /// breakfast added for last Tuesday would quietly have become this
  /// morning's — the exact failure `LoggingIntent` was written for on the
  /// restaurant path.
  final LoggingIntent? intent;

  /// The intent an extra carries, if any.
  ///
  /// A bare `LoggingIntent` is accepted too, so a caller with nothing to
  /// capture need not wrap one.
  static LoggingIntent? intentFrom(Object? extra) => switch (extra) {
    IngredientFoodRouteExtra(:final intent) => intent,
    LoggingIntent() => extra,
    _ => null,
  };

  static FoodDraft? draftFrom(Object? extra) => switch (extra) {
    IngredientFoodRouteExtra(:final draft) => draft,
    FoodDraft() => extra,
    _ => null,
  };

  static LabelReading? labelFrom(Object? extra) => switch (extra) {
    IngredientFoodRouteExtra(:final label) => label,
    LabelReading() => extra,
    _ => null,
  };

  /// Puts whatever the extra carries in scope for the screen it wraps, and
  /// for anything that screen pushes.
  ///
  /// Both scopes, independently: a barcode scan opened from a meal has an
  /// intent and no capture, and one opened from a recipe line has a capture
  /// and no intent.
  static Widget wrapRoute(Object? extra, Widget child) {
    Widget wrapped = child;
    if (intentFrom(extra) case final LoggingIntent intent) {
      wrapped = LoggingIntentScope(intent: intent, child: wrapped);
    }
    if (extra is IngredientFoodRouteExtra && extra.capture != null) {
      wrapped = IngredientFoodCaptureScope(
        capture: extra.capture!,
        child: wrapped,
      );
    }
    return wrapped;
  }
}

class IngredientFoodCaptureScope extends InheritedWidget {
  const IngredientFoodCaptureScope({
    required this.capture,
    required super.child,
    super.key,
  });

  final IngredientFoodCapture capture;

  static IngredientFoodCapture? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<IngredientFoodCaptureScope>()
      ?.capture;

  /// Carry context through a nested capture, preserving legacy payloads for
  /// every standalone food route.
  /// The extra for a push out of [context], carrying everything that screen
  /// was given.
  ///
  /// [intent] defaults to whatever is in scope, so a screen pushing onward
  /// does not have to know a meal is involved. That is the point: food
  /// creation runs three or four screens deep, and an intent threaded by hand
  /// is an intent one of those screens can forget — silently, because the
  /// food still saves and only the meal goes missing.
  static Object? routeExtra(
    BuildContext context, {
    FoodDraft? draft,
    LabelReading? label,
    LoggingIntent? intent,
  }) {
    intent ??= LoggingIntentScope.of(context);
    final capture = of(context);
    // One thing and no capture goes bare, exactly as it always did, so every
    // existing caller and every test that reads a bare extra is unaffected.
    if (capture == null && intent == null) return draft ?? label;
    if (capture == null && draft == null && label == null) return intent;
    return IngredientFoodRouteExtra(
      capture: capture,
      draft: draft,
      label: label,
      intent: intent,
    );
  }

  @override
  bool updateShouldNotify(IngredientFoodCaptureScope oldWidget) =>
      capture != oldWidget.capture;
}

/// Kept in scroll content so large text can wrap without stealing the whole
/// viewport from the editor or the actions below it.
class IngredientFoodBanner extends StatelessWidget {
  const IngredientFoodBanner({required this.capture, super.key});

  final IngredientFoodCapture capture;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(HearthSpacing.md),
    decoration: BoxDecoration(
      color: context.colors.surfaceSunken,
      border: Border.all(color: context.colors.outline),
      borderRadius: BorderRadius.circular(HearthRadius.md),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          capture.recipeLineCount > 1
              ? 'Applies to ${capture.recipeLineCount} recipe lines'
              : 'For this ingredient',
          style: context.text.metadata,
        ),
        const SizedBox(height: HearthSpacing.xxs),
        Text(capture.authoredLine, style: context.text.ingredient),
      ],
    ),
  );
}
