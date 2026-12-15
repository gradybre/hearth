import 'dart:async';

import 'package:supabase/supabase.dart';

import '../../domain/format/quantity_format.dart';
import '../../domain/measurement/ai_measure_proposal.dart';
import '../../domain/units/portion_measure.dart';
import 'ai_measure_source.dart';

/// [AiMeasureSource] over the existing `recipe-ai` function (spec §5.3).
///
/// The ninth mode on a function that already holds the key, the budget and
/// the caller check. A tenth function would have needed its own copy of all
/// three, and the budget above all has to be one counter or it is not a
/// ceiling.
///
/// Nothing here decides anything. The server narrows the reply, this turns it
/// into a request/response pair, and [AiMeasureValidator] decides whether any
/// of it may be believed — against the candidates *this* call sent, which is
/// why the request is passed back into the check rather than remembered.
class EdgeFunctionAiMeasure implements AiMeasureSource {
  EdgeFunctionAiMeasure(this._client, {Duration? timeout})
    : _timeout = timeout ?? const Duration(seconds: 25);

  static const String functionName = 'recipe-ai';

  final SupabaseClient _client;
  final Duration _timeout;

  @override
  Future<AiMeasureOutcome> propose(
    AiMeasureRequest request, {
    AiMeasureCancellation? cancellation,
  }) async {
    final Object? data;
    try {
      final FunctionResponse response = await _client.functions
          .invoke(functionName, body: _body(request))
          .timeout(_timeout);
      data = response.data;
    } on TimeoutException {
      return const AiMeasureRefused(
        AiMeasureFailure.timedOut,
        'That took too long. You can try again, or enter the weight.',
      );
    } on FunctionException catch (error) {
      // 429 is the budget, and the function means it: asking again this month
      // cannot help, so it is not offered.
      if (error.status == 429) {
        return const AiMeasureRefused(
          AiMeasureFailure.budgetSpent,
          'This month\'s AI allowance is used up. You can still enter the '
          'weight yourself.',
        );
      }
      return AiMeasureRefused(
        error.status >= 500
            ? AiMeasureFailure.timedOut
            : AiMeasureFailure.unreadable,
        'That did not go through. You can enter the weight instead.',
      );
    } on Object {
      return const AiMeasureRefused(
        AiMeasureFailure.offline,
        'Could not reach the service. You can still enter the weight.',
      );
    }

    // After the await, deliberately. A reply that lands once the person has
    // moved on is not applied to whatever they moved on to.
    if (cancellation?.isCancelled ?? false) {
      return const AiMeasureRefused(AiMeasureFailure.cancelled, '');
    }

    final (AiMeasureProposal? proposal, AiMeasureRejection? why) =
        AiMeasureValidator.validate(data, against: request);
    if (proposal == null) {
      // The reason is for the logs. "The reply failed validation" is not a
      // sentence anybody can act on, and the actions are the same either way.
      return AiMeasureRefused(
        AiMeasureFailure.unreadable,
        'That came back in a shape Hearth cannot trust (${why?.name}). '
        'You can enter the weight instead.',
      );
    }
    return AiMeasureAnswered(proposal);
  }

  /// Only what the packet permits: the line, the quantity, the food, and the
  /// candidates. No other ingredient, nothing about the household.
  Map<String, Object?> _body(AiMeasureRequest request) => <String, Object?>{
    'mode': 'measure',
    'measure': <String, Object?>{
      'line': request.ingredientText,
      'quantity': QuantityFormat.formatAsAuthored(request.quantity),
      'food': request.foodName,
      if (request.foodBrand case final String brand) 'brand': brand,
      'candidates': <Map<String, Object?>>[
        for (final PortionMeasure c in request.candidates)
          if (c.source.locator case final String locator)
            <String, Object?>{
              'locator': locator,
              'preparation': c.preparation,
              'portion': QuantityFormat.formatAsAuthored(c.portion),
              'grams': c.grams,
            },
      ],
    },
  };
}
