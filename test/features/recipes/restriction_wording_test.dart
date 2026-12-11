import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/providers.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/domain/models/food_profile.dart';
import 'package:hearth/features/account/food_profile_screen.dart';
import 'package:hearth/features/recipes/recipe_chat_screen.dart';

/// What the app promises about allergies is what it does (review N08).
///
/// The profile said "Never used, whatever a recipe is asked for" and the
/// chat said "Never uses peanuts". Neither is a thing this code can
/// guarantee: the allergy goes into the generator's prompt as a hard
/// constraint — `supabase/functions/recipe-ai/index.ts` — and nothing
/// afterwards checks the result. The model is instructed, not constrained.
///
/// That is a reasonable mechanism and a dangerous sentence. Somebody with a
/// real allergy reading "never used" has been told the output is safe
/// without being read, which is the opposite of what spec §5.3's
/// review-before-save exists to say. The restrictions still do their job
/// and still show while a recipe is being written; only the promise
/// changes, to the one the pipeline can keep.
void main() {
  const FoodProfile withAllergy = FoodProfile(
    userId: 'test-user',
    allergies: <String>['peanuts'],
    dislikes: <String>['mushrooms'],
  );

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          foodProfileProvider.overrideWith(
            (Ref ref) => Stream<FoodProfile>.value(withAllergy),
          ),
          currentUserIdProvider.overrideWithValue('test-user'),
        ],
        child: MaterialApp(theme: HearthTheme.light(), home: screen),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('the profile', () {
    testWidgets('does not promise an absolute it cannot keep', (
      WidgetTester tester,
    ) async {
      await pump(tester, const FoodProfileScreen());

      expect(find.textContaining('Never used'), findsNothing);
    });

    testWidgets('says what it does do, and what is still yours', (
      WidgetTester tester,
    ) async {
      await pump(tester, const FoodProfileScreen());

      expect(find.textContaining('told'), findsWidgets);
      expect(
        find.textContaining('Check the ingredients'),
        findsWidgets,
        reason: 'the reader is the last check, and should know it',
      );
    });

    testWidgets('and allergies still lead the form', (
      WidgetTester tester,
    ) async {
      // Honesty about the mechanism is not a reason to demote them: they
      // are still the first thing asked for and still described as the
      // hardest constraint (spec §5.4).
      await pump(tester, const FoodProfileScreen());

      final double allergies = tester.getRect(find.text('Allergies')).top;
      final double dislikes = tester.getRect(find.text('Dislikes')).top;
      expect(allergies, lessThan(dislikes));
    });
  });

  group('the chat', () {
    testWidgets('does not say it never uses them', (WidgetTester tester) async {
      await pump(tester, const RecipeChatScreen());

      expect(find.textContaining('Never uses'), findsNothing);
    });

    testWidgets('but still shows the restrictions it is working under', (
      WidgetTester tester,
    ) async {
      // The saved restrictions stay visible while a recipe is being
      // written, so nobody has to wonder whether the allergy was
      // remembered. That half was right and is kept.
      await pump(tester, const RecipeChatScreen());

      expect(find.textContaining('peanuts'), findsOneWidget);
      expect(find.textContaining('mushrooms'), findsOneWidget);
    });

    testWidgets('and says the ingredients are still worth reading', (
      WidgetTester tester,
    ) async {
      await pump(tester, const RecipeChatScreen());

      expect(find.textContaining('Check the ingredients'), findsWidgets);
    });
  });
}
