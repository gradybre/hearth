import 'dart:io';

import 'package:hearth/domain/foods/us_pack_conventions.dart';
import 'package:hearth/domain/models/food.dart';

import 'seeder/batch.dart';
import 'seeder/gateway.dart';
import 'seeder/passes.dart';
import 'seeder/plan.dart';
import 'seeder/review.dart';
import 'seeder/target.dart';
import 'seeder/verify.dart';

/// Bulk-loads reviewed foods into the household library (spec §5.5).
///
/// Three stages, because the gathering is a person reading labels, not a
/// function: Claude writes a batch file, you review and approve it row by
/// row, and this writes the approved rows through the same `upsert_food`
/// RPC the phones use — so RLS, household scoping and the package-nutrition
/// validation all apply exactly as they do on a device.
///
///   dart run tool/seed_foods.dart review batches/corn.json
///   dart run tool/seed_foods.dart write  batches/corn.json [--dry-run]
///   dart run tool/seed_foods.dart verify batches/corn.json
///
/// Exit codes: 0 fine, 1 something is held or failed, 2 it could not even
/// work out what was being asked. Every path returns one, so a caller never
/// has to read the tail to find out what happened.
Future<void> main(List<String> args) async {
  exitCode = await _run(args);
}

const String _usage = '''
usage: dart run tool/seed_foods.dart <command> <batch.json> [options]

  review   validate the batch and write its review file
  write    write the approved rows, then verify them
  verify   check that the library links the way it should

options:
  --config <path>   which project to talk to (default config/local.json)
  --dry-run         say what write would do, change nothing
  --prod            allow writing to production; needs a dev pass first
  --yes             skip the confirmation prompt (never allowed with --prod)
''';

Future<int> _run(List<String> args) async {
  if (args.length < 2) {
    stderr.writeln(_usage);
    return 2;
  }
  final String command = args.first;
  final String batchPath = args[1];
  final List<String> rest = args.sublist(2);

  final String configPath = _option(rest, '--config') ?? 'config/local.json';
  final bool dryRun = rest.contains('--dry-run');
  final bool prod = rest.contains('--prod');
  final bool yes = rest.contains('--yes');

  final SeedBatch batch;
  try {
    batch = SeedBatch.read(batchPath);
  } on SeedBatchError catch (error) {
    stderr.writeln('$error');
    return 2;
  }

  switch (command) {
    case 'review':
      return _review(batch, batchPath);
    case 'write':
      return _write(
        batch: batch,
        batchPath: batchPath,
        configPath: configPath,
        dryRun: dryRun,
        prod: prod,
        yes: yes,
      );
    case 'verify':
      return _verify(batch: batch, configPath: configPath);
    default:
      stderr.writeln('unknown command "$command"\n\n$_usage');
      return 2;
  }
}

/// Renders the review file and says what still stands in the way.
int _review(SeedBatch batch, String batchPath) {
  final String out = batchPath.replaceAll(RegExp(r'\.json$'), '').isEmpty
      ? '$batchPath.review.md'
      : '${batchPath.replaceAll(RegExp(r'\.json$'), '')}.review.md';
  File(out).writeAsStringSync(ReviewFile.render(batch));

  stdout.writeln('Wrote $out');
  stdout.writeln(
    '${batch.foods.length} row(s): '
    '${batch.writable.length} ready, ${batch.held.length} held.',
  );

  if (batch.held.isEmpty) return 0;
  stdout.writeln('\nHeld:');
  for (final SeedFood food in batch.held) {
    stdout.writeln('  ${food.display}: ${food.blockers().join('; ')}');
  }
  return 1;
}

Future<int> _write({
  required SeedBatch batch,
  required String batchPath,
  required String configPath,
  required bool dryRun,
  required bool prod,
  required bool yes,
}) async {
  final SeedTarget target;
  try {
    target = SeedTarget.read(configPath);
  } on SeedTargetError catch (error) {
    stderr.writeln('$error');
    return 2;
  }

  final PassLedger ledger = PassLedger.open();
  final String? refusal = target.refuseReason(
    prodRequested: prod,
    devPassRecorded: ledger.hasPass(batch.contentHash()),
  );
  if (refusal != null) {
    stderr.writeln(refusal);
    return 2;
  }

  stdout.writeln('Target: ${target.project.label} (${target.project.ref})');

  final SeedGateway? gateway = await _connect(target);
  if (gateway == null) return 2;

  final String household = await gateway.householdId();
  final List<Food> existing = await gateway.library();
  final WritePlan plan = SeedPlanner.plan(
    batch,
    existing: existing,
    householdId: household,
    lastWritten: ledger.writtenHashes(),
  );

  _printPlan(plan);
  File('${batchPath.replaceAll(RegExp(r'\.json$'), '')}.review.md')
      .writeAsStringSync(ReviewFile.render(batch, plan: plan));

  if (plan.writes.isEmpty) {
    stdout.writeln('\nNothing to write.');
    return plan.held.isEmpty ? 0 : 1;
  }
  if (dryRun) {
    stdout.writeln('\n--dry-run: nothing was written.');
    return 0;
  }

  if (target.isProd || !yes) {
    final String expect = target.isProd ? target.project.label : 'yes';
    stdout.write(
      '\nWrite ${plan.writes.length} row(s) to ${target.project.label}'
      '${plan.touchesExisting ? ', REPLACING existing foods' : ''}? '
      'Type "$expect" to go ahead: ',
    );
    if (stdin.readLineSync()?.trim() != expect) {
      stdout.writeln('Stopped. Nothing was written.');
      return 1;
    }
  }

  for (final PlannedRow row in plan.writes) {
    await gateway.upsertFood(row.food!);
    ledger.record(row.food!.id, SeedPlanner.fingerprint(row.food!));
    stdout.writeln('  ${row.action.name}: ${row.food!.name}');
  }
  ledger.save();
  stdout.writeln('Wrote ${plan.writes.length} row(s).');

  return _verifyAgainst(
    batch: batch,
    gateway: gateway,
    ledger: ledger,
    isProd: target.isProd,
  );
}

Future<int> _verify({
  required SeedBatch batch,
  required String configPath,
}) async {
  final SeedTarget target;
  try {
    target = SeedTarget.read(configPath);
  } on SeedTargetError catch (error) {
    stderr.writeln('$error');
    return 2;
  }
  stdout.writeln('Target: ${target.project.label} (${target.project.ref})');

  final SeedGateway? gateway = await _connect(target);
  if (gateway == null) return 2;

  return _verifyAgainst(
    batch: batch,
    gateway: gateway,
    ledger: PassLedger.open(),
    isProd: target.isProd,
  );
}

/// Puts the seeded foods to the app's own matcher and calculator.
Future<int> _verifyAgainst({
  required SeedBatch batch,
  required SeedGateway gateway,
  required PassLedger ledger,
  required bool isProd,
}) async {
  final List<Food> library = await gateway.library();
  final Map<String, Food> byId = <String, Food>{
    for (final Food f in library) f.id: f,
  };

  final List<LinkResult> results = <LinkResult>[];
  for (final SeedFood row in batch.writable) {
    final PackCategory? category = row.category;
    if (category == null) continue;
    final Food? seeded = byId.values
        .where(
          (Food f) =>
              f.name.toLowerCase() == row.name.toLowerCase() && !f.isDeleted,
        )
        .cast<Food?>()
        .firstWhere((Food? f) => f != null, orElse: () => null);
    if (seeded == null) {
      stdout.writeln('  ? ${row.display}: not found in the library');
      continue;
    }
    for (final LinkCase c in SeedVerifier.casesFor(
      seeded,
      category: category,
      expectedKcal: null,
    )) {
      results.add(SeedVerifier.check(c, library: library));
    }
  }

  stdout.writeln('\n| line | expectation | origin | kcal | result |');
  stdout.writeln('|---|---|---|---|---|');
  for (final LinkResult r in results) {
    stdout.writeln(
      '| ${r.testCase.line} | ${r.testCase.expectation.name} '
      '| ${r.origin?.name ?? '—'} | ${r.kcal} '
      '| ${r.passed ? 'pass' : 'FAIL — ${r.note}'} |',
    );
  }

  final int failures = results.where((LinkResult r) => !r.passed).length;
  stdout.writeln('\n${results.length - failures}/${results.length} passed.');
  if (failures > 0) return 1;

  // Only a pass on dev earns the right to go to production.
  if (!isProd) {
    ledger.recordPass(batch.contentHash());
    ledger.save();
  }
  return 0;
}

void _printPlan(WritePlan plan) {
  stdout.writeln('\nPlan:');
  for (final PlannedRow row in plan.rows) {
    stdout.writeln(
      '  ${row.action.name.padRight(10)} ${row.row.display}'
      '${row.reason.isEmpty ? '' : ' — ${row.reason}'}',
    );
  }
}

/// Signs in, reading credentials from the environment or asking for them.
///
/// The password is never stored, never echoed and never written to the
/// batch, the ledger or a log line.
Future<SeedGateway?> _connect(SeedTarget target) async {
  final String email =
      Platform.environment['HEARTH_SEED_EMAIL'] ?? _ask('Email: ');
  final String password =
      Platform.environment['HEARTH_SEED_PASSWORD'] ?? _askSecret('Password: ');
  if (email.isEmpty || password.isEmpty) {
    stderr.writeln('No credentials given.');
    return null;
  }
  try {
    return await SupabaseSeedGateway.signIn(
      url: target.url,
      publishableKey: target.publishableKey,
      email: email,
      password: password,
    );
  } on Object catch (error) {
    stderr.writeln('Could not sign in: $error');
    return null;
  }
}

String _ask(String prompt) {
  stdout.write(prompt);
  return stdin.readLineSync()?.trim() ?? '';
}

String _askSecret(String prompt) {
  stdout.write(prompt);
  final bool echo = stdin.echoMode;
  stdin.echoMode = false;
  final String value = stdin.readLineSync() ?? '';
  stdin.echoMode = echo;
  stdout.writeln();
  return value;
}

String? _option(List<String> args, String name) {
  final int at = args.indexOf(name);
  if (at < 0 || at + 1 >= args.length) return null;
  return args[at + 1];
}
