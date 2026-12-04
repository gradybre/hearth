import 'package:hearth/domain/foods/us_pack_conventions.dart';

import 'batch.dart';
import 'plan.dart';

/// The review file: everything a human needs to approve a batch.
///
/// This is the mandatory review step (non-negotiable 4) in the form the
/// seeder uses. It is generated, never edited — decisions go in the batch
/// JSON, which is the single source of truth. Regenerating it is how you see
/// what your edits did.
///
/// It states every value, where that value came from, and what the pack
/// category decided on your behalf, because a review you cannot check is a
/// rubber stamp. Rows that cannot be written say why on the row.
abstract final class ReviewFile {
  static String render(SeedBatch batch, {WritePlan? plan}) {
    final StringBuffer out = StringBuffer()
      ..writeln('# Batch: ${batch.name}')
      ..writeln()
      ..writeln(
        'Nothing here is written until a row says `"decision": "approved"` '
        'in the batch JSON. Edit that file, not this one, then re-run '
        '`review` to see the result.',
      )
      ..writeln();

    _summary(out, batch, plan);

    for (final SeedFood food in batch.foods) {
      _food(out, food, plan);
    }
    return out.toString();
  }

  static void _summary(StringBuffer out, SeedBatch batch, WritePlan? plan) {
    out
      ..writeln('## At a glance')
      ..writeln()
      ..writeln('| Food | Category | Decision | Will do | Flags |')
      ..writeln('|---|---|---|---|---|');

    for (final SeedFood food in batch.foods) {
      final PlannedRow? planned = _plannedFor(plan, food);
      final int flags = food.conflicts.length + food.flags.length;
      out.writeln(
        '| ${_cell(food.display)} '
        '| ${food.category?.name ?? '**unset**'} '
        '| ${food.decision.name} '
        '| ${planned == null ? '—' : planned.action.name} '
        '| ${flags == 0 ? '—' : '**$flags**'} |',
      );
    }
    out.writeln();
  }

  static void _food(StringBuffer out, SeedFood food, WritePlan? plan) {
    final PlannedRow? planned = _plannedFor(plan, food);

    out
      ..writeln('---')
      ..writeln()
      ..writeln('## ${food.display}')
      ..writeln();

    if (planned != null) {
      out
        ..writeln('**Will do:** ${planned.action.name} — ${planned.reason}')
        ..writeln();
      if (planned.collidesWith != null &&
          planned.action == WriteAction.replace) {
        out
          ..writeln(
            '> Replacing **"${planned.collidesWith!.name}"**. Its columns and '
            'all ${planned.collidesWith!.servingOptions.length} of its '
            'serving rows are replaced wholesale. This cannot be undone.',
          )
          ..writeln();
      }
    }

    final List<String> blockers = food.blockers();
    if (blockers.isNotEmpty) {
      out.writeln('**Held until resolved:**');
      for (final String blocker in blockers) {
        out.writeln('- $blocker');
      }
      out.writeln();
    }

    out
      ..writeln('| Field | Value | Source |')
      ..writeln('|---|---|---|')
      ..writeln('| name | ${_cell(food.name)} | ${_src(food, 'name')} |')
      ..writeln(
        '| brand | ${_cell(food.brand ?? '—')} | ${_src(food, 'brand')} |',
      )
      ..writeln(
        '| barcode | ${_cell(food.barcode ?? '—')} | ${_src(food, 'barcode')} |',
      )
      ..writeln(
        '| package | ${food.packAmount == null ? '—' : '${food.packAmount} ${food.packUnitId ?? ''}'} '
        '| ${_src(food, 'pack')} |',
      )
      ..writeln(
        '| servings per package | ${food.servingsPerPackage ?? '—'} '
        '| ${_src(food, 'servings_per_package')} |',
      )
      ..writeln(
        '| household default | ${food.isDefault ? 'yes' : 'no'} | your call |',
      )
      ..writeln();

    _convention(out, food);

    out
      ..writeln('### Servings, as the label states them')
      ..writeln()
      ..writeln(
        '| Serving | kcal | protein | carb | fat | fiber | sodium | chol |',
      )
      ..writeln('|---|---|---|---|---|---|---|---|');
    for (final SeedServing s in food.servings) {
      out.writeln(
        '| ${_cell(s.label)} (${s.amount} ${s.unitId}) '
        '| ${s.kcal} | ${s.proteinG} | ${s.carbG} | ${s.fatG} '
        '| ${s.fiberG ?? '—'} | ${s.sodiumMg ?? '—'} '
        '| ${s.cholesterolMg ?? '—'} |',
      );
    }
    out
      ..writeln()
      ..writeln(
        '_A dash is unknown, not zero. A label that never mentioned fiber is '
        'not a label claiming none._',
      )
      ..writeln();

    if (food.conflicts.isNotEmpty) {
      out.writeln('### Sources disagree');
      out.writeln();
      for (final String field in food.conflicts) {
        out.writeln('- **$field** — ${_src(food, field)}');
      }
      out
        ..writeln()
        ..writeln(
          '_Not resolved here. Pick one in the batch file, or reject the row._',
        )
        ..writeln();
    }

    if (food.flags.isNotEmpty) {
      out.writeln('### Flags');
      out.writeln();
      for (final String flag in food.flags) {
        out.writeln('- $flag');
      }
      out.writeln();
    }

    if (food.matchWordings.isNotEmpty) {
      out
        ..writeln('### Wordings to remember')
        ..writeln()
        ..writeln(
          'Written to `ingredient_match` only if this row is approved, so a '
          'recipe line using one of these resolves without being asked:',
        )
        ..writeln();
      for (final String wording in food.matchWordings) {
        out.writeln('- "$wording"');
      }
      out.writeln();
    }
  }

  /// What the pack category decided, spelled out so it can be overridden.
  static void _convention(StringBuffer out, SeedFood food) {
    final PackCategory? category = food.category;
    if (category == null) {
      out
        ..writeln(
          '> **No pack category.** The US convention for this product is not '
          'clear enough to guess, and the category decides how every amount '
          'of it reads. Set `"category"` in the batch file to one of: '
          '${PackCategory.values.map((PackCategory c) => '`${c.name}`').join(', ')}.',
        )
        ..writeln();
      return;
    }

    final PackConvention c = UsPackConventions.of(category);
    out
      ..writeln('### What `${category.name}` decided')
      ..writeln()
      ..writeln('- Mass reads as **${c.massDisplayMode.name}**')
      ..writeln('- Package authored in **${c.packUnit.label}**')
      ..writeln(
        '- Serving order: ${c.servingOrder.map((u) => u.label).join(' → ')}',
      )
      ..writeln(
        c.containerUnit == null
            ? '- No container serving'
            : '- Counts as **${c.containerUnit!.label}s**, so "2 '
                  '${c.containerUnit!.label}s" resolves',
      )
      ..writeln();
  }

  static PlannedRow? _plannedFor(WritePlan? plan, SeedFood food) {
    if (plan == null) return null;
    for (final PlannedRow row in plan.rows) {
      if (identical(row.row, food)) return row;
    }
    return null;
  }

  static String _src(SeedFood food, String field) =>
      food.sources[field] ?? '_not recorded_';

  /// Keeps a pipe in a product name from breaking the table it sits in.
  static String _cell(String raw) => raw.replaceAll('|', r'\|');
}
