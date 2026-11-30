import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/seeder/ids.dart';
import '../../tool/seeder/target.dart';

/// The two guards that decide whether a bulk write is safe.
///
/// Both exist because of the same near miss: `config/*.json` is gitignored,
/// so nothing in the repository pins what `config/local.json` means, and
/// `docs/SUPABASE_SETUP.md` records that it once named the real project. A
/// seeder that trusted the filename would have written a batch into the
/// phones' database. These tests are what stop the filename mattering.
void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('seed-target'));
  tearDown(() => tmp.deleteSync(recursive: true));

  String write(String name, String body) {
    final File file = File('${tmp.path}/$name')..writeAsStringSync(body);
    return file.path;
  }

  String config(String url) =>
      '{"SUPABASE_URL": "$url", '
      '"SUPABASE_PUBLISHABLE_KEY": "sb_publishable_NOT_A_REAL_KEY"}';

  group('naming the project from its ref, not its filename', () {
    test('the dev ref is recognised whatever the file is called', () {
      final SeedTarget target = SeedTarget.read(
        write(
          'anything.json',
          config('https://rhyomdiihpiigynzeshu.supabase.co'),
        ),
      );

      expect(target.project, SupabaseProject.dev);
      expect(target.isProd, isFalse);
    });

    test('the prod ref is recognised even from a file called local', () {
      // Exactly the arrangement that was live on this machine once: a file
      // named "local" pointing at the real project.
      final SeedTarget target = SeedTarget.read(
        write('local.json', config('https://iizsdbvohyhwbukrwilf.supabase.co')),
      );

      expect(
        target.project,
        SupabaseProject.prod,
        reason: 'the filename said local; the ref says production',
      );
    });

    test('an unknown project is refused rather than assumed harmless', () {
      expect(
        () => SeedTarget.read(
          write('x.json', config('https://someoneelse.supabase.co')),
        ),
        throwsA(
          isA<SeedTargetError>().having(
            (SeedTargetError e) => e.message,
            'message',
            contains('neither'),
          ),
        ),
      );
    });

    test('the local stack has no ref, so it does not pass as dev', () {
      expect(
        () =>
            SeedTarget.read(write('s.json', config('http://127.0.0.1:54321'))),
        throwsA(isA<SeedTargetError>()),
      );
      expect(SeedTarget.refOf('http://127.0.0.1:54321'), '');
    });

    test('a secret key is refused outright', () {
      // Non-negotiable 1. A secret key bypasses RLS, which is the whole
      // reason this tool signs in and writes through the RPC instead.
      expect(
        () => SeedTarget.read(
          write(
            'bad.json',
            '{"SUPABASE_URL": '
                '"https://rhyomdiihpiigynzeshu.supabase.co", '
                '"SUPABASE_PUBLISHABLE_KEY": "sb_secret_NOT_A_REAL_KEY"}',
          ),
        ),
        throwsA(
          isA<SeedTargetError>().having(
            (SeedTargetError e) => e.message,
            'message',
            contains('publishable'),
          ),
        ),
      );
    });

    test('a missing or unreadable file is an error, never a default', () {
      expect(
        () => SeedTarget.read('${tmp.path}/nope.json'),
        throwsA(isA<SeedTargetError>()),
      );
      expect(
        () => SeedTarget.read(write('junk.json', 'not json')),
        throwsA(isA<SeedTargetError>()),
      );
    });
  });

  group('what it takes to write to production', () {
    SeedTarget prod() => SeedTarget.read(
      write('p.json', config('https://iizsdbvohyhwbukrwilf.supabase.co')),
    );
    SeedTarget dev() => SeedTarget.read(
      write('d.json', config('https://rhyomdiihpiigynzeshu.supabase.co')),
    );

    test('prod without the flag stops', () {
      expect(
        prod().refuseReason(prodRequested: false, devPassRecorded: true),
        contains('production'),
      );
    });

    test('prod with the flag but no dev pass stops', () {
      expect(
        prod().refuseReason(prodRequested: true, devPassRecorded: false),
        contains('has not passed verification'),
      );
    });

    test('prod with both proceeds', () {
      expect(
        prod().refuseReason(prodRequested: true, devPassRecorded: true),
        isNull,
      );
    });

    test('--prod aimed at dev stops rather than guessing', () {
      // The flag and the file disagree. Either could be the mistake, so
      // neither is assumed.
      expect(
        dev().refuseReason(prodRequested: true, devPassRecorded: true),
        contains('Refusing rather than guessing'),
      );
    });

    test('dev proceeds with no ceremony', () {
      expect(
        dev().refuseReason(prodRequested: false, devPassRecorded: false),
        isNull,
      );
    });
  });

  group('ids that cannot land on a row the app owns', () {
    test('the same product gives the same id every time', () {
      expect(
        SeedIds.food(barcode: '024000163053', name: 'Whole Kernel Corn'),
        SeedIds.food(barcode: ' 024000163053 ', name: 'whole kernel corn'),
      );
    });

    test('a barcode identifies the product, not its wording', () {
      expect(
        SeedIds.food(barcode: '024000163053', name: 'Corn'),
        SeedIds.food(barcode: '024000163053', name: 'Golden Sweet Corn'),
      );
    });

    test('without a barcode, pack size separates two real products', () {
      // A 15.25 oz can and a 29 oz can are two foods. Keyed on name alone
      // they would be one, and the second would overwrite the first.
      expect(
        SeedIds.food(brand: 'Del Monte', name: 'Corn', pack: '15.25 oz'),
        isNot(SeedIds.food(brand: 'Del Monte', name: 'Corn', pack: '29 oz')),
      );
    });

    test('serving ids are stable, because a relationship names one by id', () {
      final String food = SeedIds.food(barcode: '1', name: 'x');
      expect(
        SeedIds.serving(foodId: food, label: '1 can'),
        SeedIds.serving(foodId: food, label: '1 can'),
      );
      expect(
        SeedIds.serving(foodId: food, label: '1 can'),
        isNot(SeedIds.serving(foodId: food, label: '1 cup')),
      );
    });

    test('every seeded id is version 5, and an app id is not', () {
      expect(SeedIds.isSeeded(SeedIds.food(barcode: '1', name: 'x')), isTrue);
      // A uuid4, as `gen_random_uuid()` produces.
      expect(
        SeedIds.isSeeded('b9c2f1e4-7a3d-4c58-9f21-0d6e4c2b7f90'),
        isFalse,
        reason:
            'the writer refuses to touch a row it did not create, and this '
            'is the only thing telling the two apart',
      );
      expect(SeedIds.isSeeded('not-a-uuid'), isFalse);
    });
  });
}
