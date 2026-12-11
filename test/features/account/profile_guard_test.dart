import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/providers.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/domain/models/food_profile.dart';
import 'package:hearth/features/account/food_profile_screen.dart';

/// Leaving the food profile asks, when there is something to lose
/// (review N07, defect F01).
///
/// Cancel went straight to `Navigator.pop()`, and it sits in the corner a
/// back gesture lands in. An allergy list is the kind of thing somebody
/// fills in once, carefully.
///
/// The baseline is captured when the profile arrives, not in initState:
/// the fields are empty until then, and a baseline of empties makes every
/// loaded profile look edited — which would mean asking every time, which
/// teaches people to press Discard without reading it.
void main() {
  const FoodProfile saved = FoodProfile(
    userId: 'test-user',
    allergies: <String>['peanuts'],
  );

  Future<void> open(WidgetTester tester, {FoodProfile profile = saved}) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          foodProfileProvider.overrideWith(
            (Ref ref) => Stream<FoodProfile>.value(profile),
          ),
          currentUserIdProvider.overrideWithValue('test-user'),
        ],
        child: MaterialApp(
          theme: HearthTheme.light(),
          home: Builder(
            builder: (BuildContext context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const FoodProfileScreen(),
                    ),
                  ),
                  child: const Text('Open profile'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open profile'));
    await tester.pumpAndSettle();
  }

  testWidgets('a loaded profile nobody has touched closes on the first tap', (
    WidgetTester tester,
  ) async {
    // An editor that asks every time is a speed bump people learn to take
    // at speed.
    await open(tester);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    debugPrint(
      'FIELDS: ${tester.widgetList<TextField>(find.byType(TextField)).map((t) => t.controller?.text).toList()}',
    );
    debugPrint(
      'AFTER CANCEL: '
      '${find.byType(Text).evaluate().map((e) => (e.widget as Text).data).toList()}',
    );
    expect(find.text('Open profile'), findsOneWidget);
  });

  testWidgets('but a typed allergy is asked about', (
    WidgetTester tester,
  ) async {
    await open(tester);

    await tester.enterText(find.byType(TextField).first, 'peanuts, shellfish');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('Discard this profile?'), findsOneWidget);
    expect(
      find.text('Open profile'),
      findsNothing,
      reason: 'asking means not having left yet',
    );
  });

  testWidgets('keep editing stays on the form with the typing intact', (
    WidgetTester tester,
  ) async {
    await open(tester);

    await tester.enterText(find.byType(TextField).first, 'peanuts, sesame');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();

    expect(find.text('peanuts, sesame'), findsOneWidget);
  });

  testWidgets('and discard leaves', (WidgetTester tester) async {
    await open(tester);

    await tester.enterText(find.byType(TextField).first, 'peanuts, sesame');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    expect(find.text('Open profile'), findsOneWidget);
  });
}
