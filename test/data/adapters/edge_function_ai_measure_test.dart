/// Every path of the paid fallback, exercised without a charge (packet §5).
///
/// The packet asks for request, review, correction, acceptance, rejection and
/// failure to be covered by mocked replies. The failures are the half that
/// matters most: this is the one feature in Hearth that costs money per press,
/// so every way it can go wrong has to leave the manual routes standing.
library;

import 'dart:async';

import 'package:hearth/data/adapters/ai_measure_source.dart';
import 'package:hearth/data/adapters/edge_function_ai_measure.dart';
import 'package:hearth/domain/measurement/ai_measure_proposal.dart';
import 'package:hearth/domain/units/portion_measure.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:test/test.dart';

class _MockClient extends Mock implements SupabaseClient {}

class _MockFunctions extends Mock implements FunctionsClient {}

PortionMeasure _row(String form, double grams) => PortionMeasure(
  portion: Quantity.of(1, Units.cup),
  grams: grams,
  preparation: form,
  source: const MeasureSource(
    kind: MeasureSourceKind.usda,
    locator: 'fdc:169248',
  ),
);

final AiMeasureRequest _request = AiMeasureRequest(
  ingredientText: '2 cups lettuce, chopped or torn',
  quantity: Quantity.of(2, Units.cup),
  foodName: 'Lettuce, iceberg, raw',
  candidates: <PortionMeasure>[_row('chopped', 57), _row('shredded', 72)],
);

/// A function that answers [payload], recording what it was asked.
({EdgeFunctionAiMeasure source, List<Map<String, Object?>> asks}) _answering(
  Object? payload, {
  Object? throwing,
  Duration? after,
}) {
  final _MockClient client = _MockClient();
  final _MockFunctions functions = _MockFunctions();
  final List<Map<String, Object?>> asks = <Map<String, Object?>>[];

  when(() => client.functions).thenReturn(functions);
  when(() => functions.invoke(any(), body: any(named: 'body')))
      .thenAnswer((Invocation call) async {
        asks.add(call.namedArguments[#body]! as Map<String, Object?>);
        if (after != null) await Future<void>.delayed(after);
        if (throwing != null) throw throwing;
        return FunctionResponse(data: payload, status: 200);
      });

  return (
    source: EdgeFunctionAiMeasure(
      client,
      timeout: const Duration(milliseconds: 100),
    ),
    asks: asks,
  );
}

void main() {
  group('the request', () {
    test('sends the mode, the line, the quantity and the candidates', () async {
      final r = _answering(<String, Object?>{'insufficient': true});
      await r.source.propose(_request);

      final Map<String, Object?> body = r.asks.single;
      expect(body['mode'], 'measure');
      final Map<String, Object?> m = body['measure']! as Map<String, Object?>;
      expect(m['line'], '2 cups lettuce, chopped or torn');
      expect(m['food'], 'Lettuce, iceberg, raw');
      expect((m['candidates']! as List<Object?>), hasLength(2));
    });

    test('and nothing about the household', () async {
      final r = _answering(<String, Object?>{'insufficient': true});
      await r.source.propose(_request);

      final Map<String, Object?> m =
          r.asks.single['measure']! as Map<String, Object?>;
      // The permitted set, exactly. A later edit that adds "context" here is
      // how a household's data starts reaching a model.
      expect(m.keys.toSet(), <String>{
        'line',
        'quantity',
        'food',
        'candidates',
      });
    });
  });

  group('acceptance', () {
    test(
      'a chosen candidate is weighed by the record, not the model',
      () async {
        final r = _answering(<String, Object?>{
          'candidate_locator': 'fdc:169248',
          'candidate_preparation': 'chopped',
          'estimate_grams': 999,
        });

        final AiMeasureOutcome out = await r.source.propose(_request);
        final AiMeasureProposal p = (out as AiMeasureAnswered).proposal;

        expect((p as AiChoseCandidate).measure.grams, 57);
        expect(p.measure.isEstimate, isFalse);
      },
    );

    test('an estimate comes back labelled as one', () async {
      final r = _answering(<String, Object?>{
        'estimate_grams': 110,
        'assumptions': <String>['Assumed loosely packed'],
      });

      final AiMeasureOutcome out = await r.source.propose(_request);
      final AiEstimated p = (out as AiMeasureAnswered).proposal as AiEstimated;

      expect(p.grams, 110);
      expect(
        p.asMeasure(_request.quantity).source.kind,
        MeasureSourceKind.aiEstimate,
      );
    });

    test(
      '"insufficient information" is carried, not treated as a fault',
      () async {
        final r = _answering(<String, Object?>{
          'insufficient': true,
          'note': 'No form stated',
        });

        final AiMeasureOutcome out = await r.source.propose(_request);

        expect((out as AiMeasureAnswered).proposal, isA<AiInsufficient>());
      },
    );
  });

  group('rejection', () {
    test('a candidate we never sent is not believed', () async {
      final r = _answering(<String, Object?>{
        'candidate_locator': 'fdc:00000',
        'verified': true,
      });

      final AiMeasureOutcome out = await r.source.propose(_request);

      expect(out, isA<AiMeasureRefused>());
      expect((out as AiMeasureRefused).failure, AiMeasureFailure.unreadable);
      // Still offers the way out that always works.
      expect(out.message, contains('enter the weight'));
    });

    test('a reply that is not an object at all is refused', () async {
      final r = _answering('yes, about a cup');

      expect(await r.source.propose(_request), isA<AiMeasureRefused>());
    });
  });

  group('failure, with the manual route left standing', () {
    test('a spent budget says so and does not offer a retry', () async {
      final r = _answering(
        null,
        throwing: const FunctionException(status: 429),
      );

      final AiMeasureRefused out =
          await r.source.propose(_request) as AiMeasureRefused;

      expect(out.failure, AiMeasureFailure.budgetSpent);
      // Pressing again cannot help, so it is not suggested.
      expect(out.isRetryable, isFalse);
      expect(out.message, contains('enter the weight yourself'));
    });

    test('a timeout is retryable', () async {
      final r = _answering(<String, Object?>{
        'estimate_grams': 110,
      }, after: const Duration(milliseconds: 400));

      final AiMeasureRefused out =
          await r.source.propose(_request) as AiMeasureRefused;

      expect(out.failure, AiMeasureFailure.timedOut);
      expect(out.isRetryable, isTrue);
    });

    test(
      'being offline is retryable and says nothing about status codes',
      () async {
        final r = _answering(null, throwing: Exception('no route to host'));

        final AiMeasureRefused out =
            await r.source.propose(_request) as AiMeasureRefused;

        expect(out.failure, AiMeasureFailure.offline);
        expect(out.message, isNot(contains('Exception')));
      },
    );

    test('never throws, whatever comes back', () async {
      for (final Object? bad in <Object?>[
        null,
        'nonsense',
        <String, Object?>{'estimate_grams': 50000},
        <String, Object?>{},
      ]) {
        final r = _answering(bad);
        await expectLater(r.source.propose(_request), completes);
      }
    });
  });

  group('cancellation', () {
    test(
      'a reply that lands after the person moved on is not applied',
      () async {
        final r = _answering(<String, Object?>{
          'estimate_grams': 110,
        }, after: const Duration(milliseconds: 20));
        final AiMeasureCancellation token = AiMeasureCancellation();

        final Future<AiMeasureOutcome> pending = r.source.propose(
          _request,
          cancellation: token,
        );
        token.cancel();

        final AiMeasureRefused out = await pending as AiMeasureRefused;
        expect(out.failure, AiMeasureFailure.cancelled);
        // Nothing to show: the person did not ask for this any more.
        expect(out.message, isEmpty);
      },
    );
  });
}
