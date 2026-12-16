/// Documented portions fetched once, cached, and never at the cost of search.
///
/// The three rules the packet sets for enrichment are all about *when* it
/// asks, not what it parses — so these tests count calls as much as they
/// check values.
library;

import 'package:hearth/data/adapters/usda_portion_lookup.dart';
import 'package:hearth/domain/units/portion_measure.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:test/test.dart';

class _MockClient extends Mock implements SupabaseClient {}

class _MockFunctions extends Mock implements FunctionsClient {}

/// Records every call, so "asked once" is testable rather than asserted.
class _Server {
  _Server({this.failing = false});

  final List<List<int>> calls = <List<int>>[];
  bool failing;
  Map<String, Object?> payload = const <String, Object?>{};

  late final _MockClient client = _MockClient();
  late final _MockFunctions functions = _MockFunctions();

  UsdaPortionLookup build() {
    when(() => client.functions).thenReturn(functions);
    when(() => functions.invoke(any(), body: any(named: 'body')))
        .thenAnswer((Invocation call) async {
          final Map<String, Object?> body =
              call.namedArguments[#body]! as Map<String, Object?>;
          calls.add(<int>[...(body['fdcIds']! as List<Object?>).cast<int>()]);
          if (failing) throw Exception('429 Too Many Requests');
          return FunctionResponse(data: payload, status: 200);
        });
    return UsdaPortionLookup(client);
  }
}

/// The iceberg record's two cup rows, in the function's narrowed shape.
Map<String, Object?> icebergPayload(int id) => <String, Object?>{
  'portions': <String, Object?>{
    '$id': <Object?>[
      <String, Object?>{
        'amount': 1,
        'gram_weight': 57,
        'modifier': 'cup, chopped (1/2" pieces, loosely packed)',
        'measure_unit': 'undetermined',
      },
      <String, Object?>{
        'amount': 1,
        'gram_weight': 72,
        'modifier': 'cup shredded',
        'measure_unit': 'undetermined',
      },
      <String, Object?>{
        'amount': 1,
        'gram_weight': 755,
        'modifier': 'head, large',
        'measure_unit': 'undetermined',
      },
    ],
  },
};

void main() {
  test('parses portions and files them under the exact FDC identity', () async {
    final _Server server = _Server()..payload = icebergPayload(169248);
    final UsdaPortionLookup lookup = server.build();

    final Map<int, List<PortionMeasure>> found = await lookup.measuresFor(<int>[
      169248,
    ]);

    final List<PortionMeasure> measures = found[169248]!;
    // The head is rejected by the parser's density window, in the one place
    // that rule lives. Two cup rows survive.
    expect(measures, hasLength(2));
    expect(measures.first.grams, 57);
    expect(measures.first.statesUnit(Units.cup), isTrue);
    // Not the display name: two records can read the same and mean different
    // foods.
    expect(measures.first.source.locator, 'fdc:169248');
  });

  test('asks once — a second call is answered from the cache', () async {
    final _Server server = _Server()..payload = icebergPayload(1);
    final UsdaPortionLookup lookup = server.build();

    await lookup.measuresFor(<int>[1]);
    await lookup.measuresFor(<int>[1]);
    await lookup.measuresFor(<int>[1]);

    expect(server.calls, hasLength(1));
  });

  test('two lines on the same food share one request in flight', () async {
    final _Server server = _Server()..payload = icebergPayload(1);
    final UsdaPortionLookup lookup = server.build();

    // Not awaited in turn: this is the concurrent case, which is the one
    // that produces two requests if the register is only written on return.
    await Future.wait<Object?>(<Future<Object?>>[
      lookup.measuresFor(<int>[1]),
      lookup.measuresFor(<int>[1]),
    ]);

    expect(server.calls, hasLength(1));
  });

  test('a batch is bounded at twenty, which is FDC\'s own limit', () async {
    final _Server server = _Server();
    final UsdaPortionLookup lookup = server.build();

    await lookup.measuresFor(<int>[for (int i = 1; i <= 25; i++) i]);

    // Twenty-one ids in one request fails the whole request rather than the
    // twenty-first, so the split is not a nicety.
    expect(server.calls, hasLength(2));
    expect(server.calls.first, hasLength(20));
    expect(server.calls.last, hasLength(5));
  });

  test('the same id twice in one call is asked for once', () async {
    final _Server server = _Server();
    final UsdaPortionLookup lookup = server.build();

    await lookup.measuresFor(<int>[7, 7, 7, -3, 0]);

    expect(server.calls.single, <int>[7]);
  });

  group('three absences that are not the same absence', () {
    test('unasked, before anything happens', () {
      final UsdaPortionLookup lookup = _Server().build();
      expect(lookup.stateOf(1), PortionLookupState.unasked);
    });

    test('answered-with-none, when USDA states no usable portion', () async {
      final _Server server = _Server()
        ..payload = <String, Object?>{
          'portions': <String, Object?>{'1': <Object?>[]},
        };
      final UsdaPortionLookup lookup = server.build();

      final Map<int, List<PortionMeasure>> found = await lookup.measuresFor(
        <int>[1],
      );

      expect(lookup.stateOf(1), PortionLookupState.answered);
      // Present and empty, which is the difference from never having asked.
      expect(found.containsKey(1), isTrue);
      expect(found[1], isEmpty);
    });

    test('unavailable, when the source could not be reached', () async {
      final _Server server = _Server(failing: true);
      final UsdaPortionLookup lookup = server.build();

      final Map<int, List<PortionMeasure>> found = await lookup.measuresFor(
        <int>[1],
      );

      expect(lookup.stateOf(1), PortionLookupState.unavailable);
      // Absent rather than empty: the caller must not read "could not find
      // out" as "there are none".
      expect(found.containsKey(1), isFalse);
    });
  });

  test('a failure never escapes — the search keeps its results', () async {
    final _Server server = _Server(failing: true);
    final UsdaPortionLookup lookup = server.build();

    // The whole rule in one line. Standing in a shop having the list of foods
    // vanish because a weight lookup got rate limited is the worse bug.
    await expectLater(lookup.measuresFor(<int>[1, 2, 3]), completes);
  });

  test('and a failed id can be asked again, and then succeed', () async {
    final _Server server = _Server(failing: true);
    final UsdaPortionLookup lookup = server.build();

    await lookup.measuresFor(<int>[169248]);
    expect(lookup.stateOf(169248), PortionLookupState.unavailable);

    server
      ..failing = false
      ..payload = icebergPayload(169248);
    final Map<int, List<PortionMeasure>> found = await lookup.measuresFor(<int>[
      169248,
    ]);

    expect(server.calls, hasLength(2));
    expect(lookup.stateOf(169248), PortionLookupState.answered);
    expect(found[169248], hasLength(2));
  });

  test('a reply that lands after a clear is dropped', () async {
    final _Server server = _Server()..payload = icebergPayload(1);
    final UsdaPortionLookup lookup = server.build();

    final Future<Object?> pending = lookup.measuresFor(<int>[1]);
    // The household switched while USDA was still thinking. Answers from
    // before the switch belong to somebody else's session.
    lookup.clear();
    await pending;

    expect(lookup.stateOf(1), PortionLookupState.unasked);
    expect(lookup.cached(1), isEmpty);
  });

  test(
    'an envelope that is not the contract reads as none, not a crash',
    () async {
      final _Server server = _Server()
        ..payload = <String, Object?>{'something': 'else'};
      final UsdaPortionLookup lookup = server.build();

      final Map<int, List<PortionMeasure>> found = await lookup.measuresFor(
        <int>[1],
      );

      expect(lookup.stateOf(1), PortionLookupState.answered);
      expect(found[1], isEmpty);
    },
  );
}
