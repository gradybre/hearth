import { assertEquals, assertStringIncludes } from 'jsr:@std/assert@1';

import {
  type MeasureAsk,
  measureText,
  shapeMeasure,
} from './measure_mode.ts';

/// The salad's lettuce line, with the two documented iceberg rows.
function ask(extra: Partial<MeasureAsk> = {}): MeasureAsk {
  return {
    line: '2 cups lettuce, chopped or torn',
    quantity: '2 cups',
    food: 'Lettuce, iceberg (includes crisphead types), raw',
    candidates: [
      {
        locator: 'fdc:169248',
        preparation: 'chopped',
        portion: '1 cup',
        grams: 57,
      },
      {
        locator: 'fdc:169248',
        preparation: 'shredded',
        portion: '1 cup',
        grams: 72,
      },
    ],
    ...extra,
  };
}

Deno.test('the ask carries the line, quantity, food and candidates', () => {
  const text = measureText(ask());

  assertStringIncludes(text, 'LINE: 2 cups lettuce, chopped or torn');
  assertStringIncludes(text, 'QUANTITY: 2 cups');
  assertStringIncludes(text, 'locator=fdc:169248 preparation=chopped');
  assertStringIncludes(text, 'grams=57');
});

Deno.test('and nothing else — no household, no other lines, no logs', () => {
  // The packet permits exactly four things plus the candidates. This asserts
  // the absence, which is the part a later edit would quietly break: adding
  // "context" to a prompt is the easiest way in the world to start sending a
  // household's data to a model.
  const text = measureText(ask());
  const allowed = [
    'LINE:',
    'QUANTITY:',
    'FOOD:',
    'BRAND:',
    'CANDIDATES:',
    '- locator=',
  ];
  for (const line of text.split('\n')) {
    if (line.trim() === '') continue;
    const ok = allowed.some((p) => line.startsWith(p));
    assertEquals(ok, true, `unexpected line in the ask: ${line}`);
  }
});

Deno.test('a food with many portions sends a bounded list', () => {
  const many = Array.from({ length: 40 }, (_, i) => ({
    locator: `fdc:${i}`,
    preparation: `form ${i}`,
    portion: '1 cup',
    grams: 50 + i,
  }));

  const text = measureText(ask({ candidates: many }));
  const rows = text.split('\n').filter((l) => l.startsWith('- locator='));

  assertEquals(rows.length, 12);
});

Deno.test('no candidates says so rather than sending an empty heading', () => {
  assertStringIncludes(measureText(ask({ candidates: [] })), 'CANDIDATES: none');
});

Deno.test('a chosen candidate comes back with its locator and form', () => {
  assertEquals(
    shapeMeasure({
      candidate_locator: 'fdc:169248',
      candidate_preparation: 'chopped',
    }),
    { candidate_locator: 'fdc:169248', candidate_preparation: 'chopped' },
  );
});

Deno.test('a citation is not passed on, however confident it looks', () => {
  // It cannot be checked, so carrying it would only make a guess look sourced
  // somewhere further down. The client refuses to read such a field at all;
  // this stops it travelling in the first place.
  const shaped = shapeMeasure({
    estimate_grams: 110,
    source: 'USDA SR28, NDB 11252',
    citation: 'FoodData Central',
    verified: true,
  });

  assertEquals(shaped, { estimate_grams: 110 });
});

Deno.test('"insufficient" wins over anything else in the same reply', () => {
  const shaped = shapeMeasure({
    insufficient: true,
    note: 'No form stated',
    estimate_grams: 110,
  });

  assertEquals(shaped, { insufficient: true, note: 'No form stated' });
});

Deno.test('a weight that is not a number is left out, not defaulted', () => {
  assertEquals(shapeMeasure({ estimate_grams: 'about a cup' }), {});
  assertEquals(shapeMeasure({ estimate_grams: null }), {});
  assertEquals(shapeMeasure({}), {});
});

Deno.test('assumptions are capped at three', () => {
  const shaped = shapeMeasure({
    estimate_grams: 110,
    assumptions: ['a', 'b', 'c', 'd', 'e'],
  });

  assertEquals((shaped.assumptions as string[]).length, 3);
});
