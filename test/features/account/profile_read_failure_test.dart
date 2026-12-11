import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/providers.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/data/repositories/food_profile_repository.dart';
import 'package:hearth/domain/models/food_profile.dart';
import 'package:hearth/features/account/food_profile_screen.dart';
import 'package:mocktail/mocktail.dart';

/// A profile that could not be read is not an empty profile (review N07).
///
/// The screen asked the provider for a value, drew a spinner while it was
/// loading, and filled its fields when one arrived. A *failure* is neither:
/// it fell through both branches into a form with six empty boxes, which
/// reads exactly like a profile nobody has filled in — and Save wrote those
/// six empty boxes over the real one.
///
/// The allergies field is the one that makes this more than an annoyance.
/// Silent data loss, not a validation nicety.
class _MockProfiles extends Mock implements FoodProfileRepository {}

void main() {
  late _MockProfiles repository;

  setUp(() {
    repository = _MockProfiles();
    registerFallbackValue(FoodProfile.empty('someone'));
  });

  Future<void> open(
    WidgetTester tester, {
    required Stream<FoodProfile> profile,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          foodProfileProvider.overrideWith((Ref ref) => profile),
          foodProfileRepositoryProvider.overrideWithValue(repository),
          currentUserIdProvider.overrideWithValue('test-user'),
        ],
        child: MaterialApp(
          theme: HearthTheme.light(),
          home: const FoodProfileScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a read failure is not drawn as an empty form', (
    WidgetTester tester,
  ) async {
    await open(
      tester,
      profile: Stream<FoodProfile>.error(StateError('the database is busy')),
    );

    expect(
      find.byType(TextField),
      findsNothing,
      reason:
          'six empty boxes read as a profile nobody filled in — and Save '
          'writes them over the real one',
    );
    expect(find.textContaining('could not'), findsOneWidget);
  });

  testWidgets('and offers a way to try again', (WidgetTester tester) async {
    await open(
      tester,
      profile: Stream<FoodProfile>.error(StateError('the database is busy')),
    );

    expect(find.widgetWithText(FilledButton, 'Try again'), findsOneWidget);
  });

  testWidgets('Save cannot run over a profile that was never read', (
    WidgetTester tester,
  ) async {
    await open(
      tester,
      profile: Stream<FoodProfile>.error(StateError('the database is busy')),
    );

    final Finder save = find.widgetWithText(FilledButton, 'Save');
    if (save.evaluate().isNotEmpty) {
      expect(
        tester.widget<FilledButton>(save).onPressed,
        isNull,
        reason: 'there is nothing read to save over',
      );
    }
    verifyNever(() => repository.save(any()));
  });

  testWidgets('an empty profile that really is empty still edits', (
    WidgetTester tester,
  ) async {
    // The other half of the distinction: nobody has filled this in, which is
    // a perfectly good profile and must stay editable (spec §5.8).
    await open(
      tester,
      profile: Stream<FoodProfile>.value(FoodProfile.empty('test-user')),
    );

    expect(find.byType(TextField), findsWidgets);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('a profile that was read is shown, not blanked', (
    WidgetTester tester,
  ) async {
    await open(
      tester,
      profile: Stream<FoodProfile>.value(
        const FoodProfile(userId: 'test-user', allergies: <String>['peanuts']),
      ),
    );

    expect(find.text('peanuts'), findsOneWidget);
  });
}
