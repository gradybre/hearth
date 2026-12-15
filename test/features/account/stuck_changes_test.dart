import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/local/pending_write_store.dart';
import 'package:hearth/features/account/stuck_changes.dart';

/// The lines a discard confirmation lists. Somebody is being asked to agree
/// to lose these, so each has to be recognisable as the thing they did.
void main() {
  PendingWrite write(
    String table, {
    WriteOperation operation = WriteOperation.upsert,
    Map<String, Object?> payload = const <String, Object?>{},
  }) => PendingWrite(
    sequence: 1,
    entityTable: table,
    entityId: 'id-1',
    operation: operation,
    payload: payload,
    queuedAt: DateTime.utc(2026, 11, 24, 18),
  );

  test('a week’s targets say which week', () {
    // The one that was stuck on a phone: refused for a Tuesday.
    expect(
      describeStuckChange(
        write(
          'macro_targets',
          payload: const <String, Object?>{'week_start_date': '2026-11-24'},
        ),
      ),
      'Saving the macro targets for the week of Nov 24',
    );
  });

  test('a recipe says its title', () {
    expect(
      describeStuckChange(
        write(
          'recipes',
          payload: const <String, Object?>{'title': 'Turkey Pepper Soup'},
        ),
      ),
      'Saving the recipe “Turkey Pepper Soup”',
    );
  });

  test('a deletion says so, and the thing without a name is still named', () {
    expect(
      describeStuckChange(
        write('meal_plan_entries', operation: WriteOperation.delete),
      ),
      'Removing a meal in your plan',
    );
  });

  test('a blank name is no name', () {
    expect(
      describeStuckChange(
        write('foods', payload: const <String, Object?>{'name': '  '}),
      ),
      'Saving a food',
    );
  });

  test('a table nobody listed is vague rather than wrong', () {
    expect(describeStuckChange(write('something_new')), 'Saving a change');
  });

  test('and each says when it was made', () {
    expect(describeStuckWhen(write('foods')), startsWith('From Nov 2'));
  });
}
