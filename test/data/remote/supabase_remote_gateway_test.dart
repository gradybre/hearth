import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/remote/supabase_remote_gateway.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('which tables go through a function', () {
    test('the two aggregates do, and nothing else', () {
      // A recipe is four tables underneath and a food is two. Pushing either
      // as separate client calls means a dropped connection can leave half
      // the old children and half the new — a record that never existed on
      // either device.
      expect(
        SupabaseRemoteGateway.aggregateFunctions.keys,
        containsAll(<String>['recipes', 'foods']),
      );
      expect(
        SupabaseRemoteGateway.aggregateFunctions.containsKey(
          'meal_plan_entries',
        ),
        isFalse,
      );
    });

    test('each names its parameter explicitly', () {
      // Deriving "p_recipe" from "recipes" works right up until a table whose
      // singular is not "drop the s", and then fails as a runtime error
      // nobody would connect to the derivation.
      expect(SupabaseRemoteGateway.aggregateFunctions['recipes'], (
        function: 'upsert_recipe',
        parameter: 'p_recipe',
      ));
      expect(SupabaseRemoteGateway.aggregateFunctions['foods'], (
        function: 'upsert_food',
        parameter: 'p_food',
      ));
    });
  });

  group('what identifies a row for a delete', () {
    test('the join tables are keyed by their pair, not by an id', () {
      // They have no id column. A delete that fell back to `id` would match
      // nothing at best, and at worst match on a column meaning something
      // else entirely.
      expect(SupabaseRemoteGateway.deleteKeys['recipe_favorites'], <String>[
        'user_id',
        'recipe_id',
      ]);
      expect(SupabaseRemoteGateway.deleteKeys['recipe_collections'], <String>[
        'collection_id',
        'recipe_id',
      ]);
    });

    test('everything else falls back to id', () {
      expect(
        SupabaseRemoteGateway.deleteKeys.containsKey('meal_plan_entries'),
        isFalse,
        reason: 'no entry means the id fallback, which is what these want',
      );
    });
  });

  group('what a table is paged by (spec §7.1)', () {
    test('ordinary tables page by when they changed, then by id', () {
      // Ascending, so a row written during the pull sorts to the end — where
      // the loop is still heading — rather than shifting a page boundary
      // under rows already read.
      expect(SupabaseRemoteGateway.pageOrderFor('meal_plan_entries'), <String>[
        'updated_at',
        'id',
      ]);
    });

    test('and one keyed by something else pages by that', () {
      // `food_profiles` is one row per user and has no separate id; paging by
      // a column that is always null would be a cursor that cannot move.
      expect(SupabaseRemoteGateway.pageOrderFor('food_profiles'), <String>[
        'updated_at',
        'user_id',
      ]);
    });

    test('the join tables page by their pair, having no timestamp at all', () {
      // These are the ones the row cap could actually destroy rather than
      // merely skip: they are fetched whole and used as the authoritative
      // set, so a truncated read deletes local rows.
      expect(SupabaseRemoteGateway.pageOrderFor('recipe_favorites'), <String>[
        'user_id',
        'recipe_id',
      ]);
      expect(SupabaseRemoteGateway.pageOrderFor('recipe_collections'), <String>[
        'collection_id',
        'recipe_id',
      ]);
    });

    test('and every ordering ends in something unique', () {
      // A cursor that cannot move is a page that repeats for ever. The loop
      // refuses rather than spinning, but the ordering is what stops it
      // arising.
      for (final String table in <String>[
        'meal_plan_days',
        'meal_plan_entries',
        'macro_targets',
        'collections',
        'food_profiles',
        'plan_templates',
        'ingredient_matches',
        'shopping_lists',
        'shopping_list_items',
        'recipe_favorites',
        'recipe_collections',
      ]) {
        expect(
          SupabaseRemoteGateway.pageOrderFor(table),
          isNotEmpty,
          reason: '$table has no page order',
        );
      }
    });
  });

  group('a refusal is not an outage (spec §7.1)', () {
    bool outage(String? code, [String message = 'refused']) =>
        SupabaseRemoteGateway.looksLikeOutage(
          PostgrestException(message: message, code: code),
        );

    test('a check constraint the row breaks is a refusal', () {
      // The regression. A macro target queued for a Tuesday "week start"
      // broke `macro_targets_week_start_date_check` (SQLSTATE 23514), and
      // "23514" parsed as a number above 500 — so it read as the server being
      // down. The push stopped at it on every pass, and three weeks of one
      // phone's writes, a recipe edit among them, queued up behind a single
      // write that could never be sent.
      expect(
        outage(
          '23514',
          'new row for relation "macro_targets" violates check constraint '
              '"macro_targets_week_start_date_check"',
        ),
        isFalse,
      );
    });

    test('other all-digit SQLSTATEs are refusals too', () {
      // Unique violation, foreign key, row-level security, not-null: every
      // one is the write's fault, and every one is five digits.
      for (final String code in <String>['23505', '23503', '42501', '23502']) {
        expect(outage(code), isFalse, reason: code);
      }
    });

    test('an HTTP 5xx with no SQLSTATE is still an outage', () {
      // A gateway in front of PostgREST answering with an HTML page leaves
      // the client nothing but the status to go on.
      for (final String code in <String>['500', '502', '503', '504']) {
        expect(outage(code), isTrue, reason: code);
      }
    });

    test('a 4xx status is a refusal', () {
      expect(outage('400'), isFalse);
      expect(outage('409'), isFalse);
    });

    test('a SQLSTATE that means the database is overloaded still waits', () {
      // PostgREST puts the SQLSTATE in `code` even on a 5xx, so these never
      // arrive as "500". The old digit-parsing caught them by accident; read
      // as refusals, a long overload would spend every queued write's
      // attempts and strand the lot. Class 08 (connection), 53 (insufficient
      // resources), 57 (operator intervention, which holds the statement
      // timeout) and 40001 (serialization failure) all pass on their own.
      for (final String code in <String>[
        '57014', // canceling statement due to statement timeout
        '53300', // sorry, too many clients already
        '53400',
        '53200',
        '57P01',
        '08006',
        '40001',
      ]) {
        expect(outage(code), isTrue, reason: code);
      }
    });

    test('the conditions that pass on their own still wait', () {
      expect(outage(null), isTrue, reason: 'no code at all');
      expect(outage('PGRST301'), isTrue, reason: 'session aged out');
      expect(outage('PGRST202'), isTrue, reason: 'function not deployed yet');
      expect(outage('42883'), isTrue, reason: 'function not deployed yet');
      expect(outage('XX000', 'connection reset by peer'), isTrue);
    });
  });
}
