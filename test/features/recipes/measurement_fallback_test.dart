/// The paid fallback, driven through the screen (packet §5).
///
/// A deliberately unsupported line — parsley by the cup, which neither USDA's
/// portions nor the curated library covers — taken through offer, ask,
/// review, correction, acceptance, rejection and failure. The AI source is a
/// fake throughout: no path here costs anything.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/providers.dart';
import 'package:hearth/data/adapters/ai_measure_source.dart';
import 'package:hearth/domain/measurement/ai_measure_proposal.dart';
import 'package:hearth/domain/models/recipe.dart';

import '../../support/app_harness.dart';
import '../../support/salad.dart';

/// Answers whatever it is told to, and records that it was asked.
class _FakeAi implements AiMeasureSource {
  _FakeAi(this.outcome);

  final AiMeasureOutcome outcome;
  int asks = 0;
  AiMeasureRequest? lastRequest;

  @override
  Future<AiMeasureOutcome> propose(
    AiMeasureRequest request, {
    AiMeasureCancellation? cancellation,
  }) async {
    asks++;
    lastRequest = request;
    return outcome;
  }
}

Future<void> _openTheRow(WidgetTester tester) async {
  await tapTab(tester, '/recipes');
  await tester.tap(find.text('Herb salad'));
  await pumpFrames(tester, frames: 12);
  await tester.tap(find.byKey(const Key('recipe-measurement-prompt')));
  await pumpFrames(tester, frames: 12);
  await tester.tap(find.byKey(const Key('measurement-row-line-parsley')));
  await pumpFrames(tester, frames: 12);
}

Future<void> _pump(WidgetTester tester, _FakeAi ai) => pumpHearthApp(
  tester,
  recipes: <Recipe>[herbSalad()],
  foods: herbSaladFoods(),
  extraOverrides: <Object>[aiMeasureProvider.overrideWithValue(ai)],
).then((_) => pumpFrames(tester, frames: 12));

void main() {
  testWidgets('the offer names the cost before anything is spent', (
    WidgetTester tester,
  ) async {
    final _FakeAi ai = _FakeAi(const AiMeasureAnswered(AiEstimated(grams: 60)));
    await _pump(tester, ai);
    await _openTheRow(tester);

    expect(find.text('Enter weight'), findsOneWidget);
    expect(find.text('Ask AI for an estimate'), findsOneWidget);
    expect(
      find.textContaining('Uses your monthly AI allowance'),
      findsOneWidget,
    );
    // Nothing has been asked yet. The offer is not the ask.
    expect(ai.asks, 0);
  });

  testWidgets('and nothing is asked unless the cook asks it', (
    WidgetTester tester,
  ) async {
    final _FakeAi ai = _FakeAi(const AiMeasureAnswered(AiEstimated(grams: 60)));
    await _pump(tester, ai);
    // Opening the recipe, opening the review, and reading the row: three
    // things that must never spend money (packet §5).
    await tapTab(tester, '/recipes');
    await tester.tap(find.text('Herb salad'));
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.byKey(const Key('recipe-measurement-prompt')));
    await pumpFrames(tester, frames: 12);

    expect(ai.asks, 0);
  });

  testWidgets('an estimate is shown as a guess, with its assumptions', (
    WidgetTester tester,
  ) async {
    final _FakeAi ai = _FakeAi(
      const AiMeasureAnswered(
        AiEstimated(
          grams: 60,
          assumptions: <String>['Assumed loosely packed', 'Stems removed'],
        ),
      ),
    );
    await _pump(tester, ai);
    await _openTheRow(tester);

    await tester.tap(find.byKey(const Key('measurement-ask-ai')));
    await pumpFrames(tester, frames: 20);

    expect(ai.asks, 1);
    expect(find.text('AI estimate'), findsOneWidget);
    // Never colour alone: it says so in words as well.
    expect(find.text('A guess, not a measurement'), findsOneWidget);
    expect(find.text('• Assumed loosely packed'), findsOneWidget);
    expect(find.text('• Stems removed'), findsOneWidget);
  });

  testWidgets('a guess is never offered as a household rule', (
    WidgetTester tester,
  ) async {
    final _FakeAi ai = _FakeAi(const AiMeasureAnswered(AiEstimated(grams: 60)));
    await _pump(tester, ai);
    await _openTheRow(tester);
    await tester.tap(find.byKey(const Key('measurement-ask-ai')));
    await pumpFrames(tester, frames: 20);

    // The hard rule of this phase. A guess must not become a kitchen rule,
    // and the way to be sure of that is for the option not to exist.
    expect(find.byKey(const Key('measurement-remember')), findsNothing);
    expect(find.text('Use estimate for this recipe'), findsOneWidget);
  });

  testWidgets('the weight can be corrected before it is accepted', (
    WidgetTester tester,
  ) async {
    final _FakeAi ai = _FakeAi(const AiMeasureAnswered(AiEstimated(grams: 60)));
    await _pump(tester, ai);
    await _openTheRow(tester);
    await tester.tap(find.byKey(const Key('measurement-ask-ai')));
    await pumpFrames(tester, frames: 20);

    await tester.enterText(
      find.byKey(const Key('measurement-estimate-grams')),
      '48',
    );
    await tester.tap(find.byKey(const Key('measurement-use-estimate')));
    await pumpFrames(tester, frames: 20);

    // The sheet is gone — the editable field with it.
    expect(find.byKey(const Key('measurement-estimate-grams')), findsNothing);
    // And the provenance survived being accepted, which the packet asks for
    // explicitly: a confirmed guess is still a guess, and the row keeps
    // saying so rather than quietly becoming a measurement.
    expect(find.text('AI estimate'), findsOneWidget);
  });

  testWidgets('an edited guess is still a guess, not a measurement', (
    WidgetTester tester,
  ) async {
    final _FakeAi ai = _FakeAi(const AiMeasureAnswered(AiEstimated(grams: 60)));
    await _pump(tester, ai);
    await _openTheRow(tester);
    await tester.tap(find.byKey(const Key('measurement-ask-ai')));
    await pumpFrames(tester, frames: 20);

    await tester.enterText(
      find.byKey(const Key('measurement-estimate-grams')),
      '48',
    );
    await tester.tap(find.byKey(const Key('measurement-use-estimate')));
    await pumpFrames(tester, frames: 20);

    // Correcting the number by hand does not promote it. The row still reads
    // as an AI estimate, because the person edited a guess rather than
    // weighing anything.
    expect(find.text('AI estimate'), findsOneWidget);
    expect(find.text('You weighed it'), findsNothing);
  });

  testWidgets('a spent budget still leaves the scale', (
    WidgetTester tester,
  ) async {
    final _FakeAi ai = _FakeAi(
      const AiMeasureRefused(
        AiMeasureFailure.budgetSpent,
        'This month\'s AI allowance is used up.',
      ),
    );
    await _pump(tester, ai);
    await _openTheRow(tester);

    await tester.tap(find.byKey(const Key('measurement-ask-ai')));
    await pumpFrames(tester, frames: 20);

    // Told what happened, and handed the route that always works rather than
    // being sent back to the start.
    expect(find.text('What did it weigh?'), findsOneWidget);
    expect(find.byKey(const Key('measurement-weight-grams')), findsOneWidget);
  });

  testWidgets('"insufficient information" is not treated as a failure', (
    WidgetTester tester,
  ) async {
    final _FakeAi ai = _FakeAi(
      const AiMeasureAnswered(AiInsufficient(note: 'No form stated')),
    );
    await _pump(tester, ai);
    await _openTheRow(tester);

    await tester.tap(find.byKey(const Key('measurement-ask-ai')));
    await pumpFrames(tester, frames: 20);

    expect(find.text('What did it weigh?'), findsOneWidget);
  });

  testWidgets('skipping spends nothing and leaves the line saying so', (
    WidgetTester tester,
  ) async {
    final _FakeAi ai = _FakeAi(const AiMeasureAnswered(AiEstimated(grams: 60)));
    await _pump(tester, ai);
    await _openTheRow(tester);

    await tester.tap(find.byKey(const Key('measurement-skip')));
    await pumpFrames(tester, frames: 20);

    expect(ai.asks, 0);
    expect(
      find.byKey(const Key('measurement-row-line-parsley')),
      findsOneWidget,
    );
  });

  testWidgets('the ask carries the line and the food, and no other line', (
    WidgetTester tester,
  ) async {
    final _FakeAi ai = _FakeAi(const AiMeasureAnswered(AiEstimated(grams: 60)));
    await _pump(tester, ai);
    await _openTheRow(tester);
    await tester.tap(find.byKey(const Key('measurement-ask-ai')));
    await pumpFrames(tester, frames: 20);

    final AiMeasureRequest sent = ai.lastRequest!;
    expect(sent.foodName, 'Parsley, fresh');
    expect(sent.ingredientText, contains('parsley'));
    // This path exists because nothing published covers the line, so there is
    // nothing to scope the reply to — and the validator will therefore refuse
    // any candidate the model names.
    expect(sent.candidates, isEmpty);
  });
}
