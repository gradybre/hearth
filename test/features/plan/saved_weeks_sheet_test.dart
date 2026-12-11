import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/providers.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/data/repositories/plan_repository.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/planning/week_template.dart';
import 'package:hearth/features/plan/week_template_sheet.dart';
import 'package:mocktail/mocktail.dart';

class _MockPlans extends Mock implements PlanRepository {}

/// The saved-week sheet tells the truth about three different states, and
/// a week you spent an evening on is not one tap from gone (review N06).
///
/// It read `.value ?? []`, so a failed read and an empty library were the
/// same screen: "No saved weeks yet", said by something that never managed
/// to ask. It did not scroll, so a dozen weeks at large text ran off the
/// bottom. Its delete had no confirmation and no recovery. And it pointed
/// at a bookmark button that no longer exists.
void main() {
  WeekTemplate week(String name, {int meals = 3}) => WeekTemplate(
    id: 'tpl-$name',
    name: name,
    entries: <TemplateEntry>[
      for (int i = 0; i < meals; i++)
        TemplateEntry(
          weekday: (i % 7) + 1,
          slot: MealSlot.dinner,
          refType: PlanRefType.recipe,
          refId: 'recipe-$i',
          servings: 1,
        ),
    ],
    updatedAt: DateTime.utc(2026, 12, 1),
  );

  late _MockPlans plans;

  setUp(() {
    plans = _MockPlans();
    registerFallbackValue(
      WeekTemplate(
        id: 'any',
        name: 'any',
        entries: const <TemplateEntry>[],
        updatedAt: DateTime.utc(2026),
      ),
    );
    when(() => plans.deleteTemplate(any())).thenAnswer((_) async {});
    when(() => plans.putTemplate(any())).thenAnswer(
      (Invocation i) async => i.positionalArguments.first as WeekTemplate,
    );
  });

  Future<void> open(
    WidgetTester tester, {
    required AsyncValue<List<WeekTemplate>> state,
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          planRepositoryProvider.overrideWithValue(plans),
          weekTemplatesProvider.overrideWith((Ref ref) async {
            return switch (state) {
              AsyncError(:final Object error) =>
                Future<List<WeekTemplate>>.error(error),
              AsyncValue<List<WeekTemplate>>(:final List<WeekTemplate>? value)
                  when value != null =>
                value,
              _ => Completer<List<WeekTemplate>>().future,
            };
          }),
        ],
        child: MaterialApp(
          theme: HearthTheme.light(),
          home: Builder(
            builder: (BuildContext context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => showApplyTemplateSheet(context),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('a failed read is not an empty library', (
    WidgetTester tester,
  ) async {
    await open(
      tester,
      state: AsyncError<List<WeekTemplate>>(
        StateError('busy'),
        StackTrace.empty,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('No saved weeks yet'), findsNothing);
    expect(find.textContaining('could not be read'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Try again'), findsOneWidget);
  });

  testWidgets('and says nothing was lost, because nothing was written', (
    WidgetTester tester,
  ) async {
    await open(
      tester,
      state: AsyncError<List<WeekTemplate>>(
        StateError('busy'),
        StackTrace.empty,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Nothing has been lost'), findsOneWidget);
  });

  testWidgets('an empty library says how to fill it, accurately', (
    WidgetTester tester,
  ) async {
    await open(
      tester,
      state: const AsyncData<List<WeekTemplate>>(<WeekTemplate>[]),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('No saved weeks yet'), findsOneWidget);
    expect(
      find.textContaining('bookmark'),
      findsNothing,
      reason: 'that button has not existed since saving moved to the menu',
    );
    expect(find.textContaining('Save this week to use again'), findsOneWidget);
  });

  testWidgets('each week says what it would put on the one you are on', (
    WidgetTester tester,
  ) async {
    await open(
      tester,
      state: AsyncData<List<WeekTemplate>>(<WeekTemplate>[week('Ordinary')]),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ordinary'), findsOneWidget);
    expect(find.textContaining('3 meals across 3 days'), findsOneWidget);
  });

  testWidgets('a dozen weeks at three times the text can all be reached', (
    WidgetTester tester,
  ) async {
    await open(
      tester,
      size: const Size(320, 568),
      textScale: 3,
      state: AsyncData<List<WeekTemplate>>(<WeekTemplate>[
        for (int i = 0; i < 12; i++) week('Week $i'),
      ]),
    );
    await tester.pumpAndSettle();

    final Finder last = find.text('Week 11');
    await tester.scrollUntilVisible(
      last,
      200,
      scrollable: find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Scrollable),
      ),
    );
    expect(last, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('forgetting one offers it back', (WidgetTester tester) async {
    await open(
      tester,
      state: AsyncData<List<WeekTemplate>>(<WeekTemplate>[week('Ordinary')]),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Forget Ordinary'));
    await tester.pumpAndSettle();

    expect(find.text('Undo'), findsOneWidget);
    expect(find.textContaining('Forgot'), findsOneWidget);
  });

  testWidgets('and renaming is offered beside forgetting', (
    WidgetTester tester,
  ) async {
    await open(
      tester,
      state: AsyncData<List<WeekTemplate>>(<WeekTemplate>[week('Ordinary')]),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Rename Ordinary'), findsOneWidget);

    await tester.tap(find.byTooltip('Rename Ordinary'));
    await tester.pumpAndSettle();

    expect(find.text('Rename this saved week'), findsOneWidget);
    expect(
      find.textContaining('meals in it do not change'),
      findsOneWidget,
      reason: 'a rename is not an edit of the week',
    );
  });
}
