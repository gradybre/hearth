import { assertEquals } from 'jsr:@std/assert@1';

import { packSizeOf, toMatch, toPortionRows } from './narrow.ts';

/// Narrowing one FDC food without asking FDC for one (spec §5.5).
///
/// Every test here runs without a network and without a key. The payloads are
/// hand-written in the shape `/foods/search` answers in, which is the point:
/// the thing worth pinning is what Hearth is handed, not what USDA sends.
///
/// This lives beside `narrow.ts` rather than `index.ts` because `index.ts`
/// calls `Deno.serve`, and importing it here would start a server.

/// A branded food, as FDC states one. Energy is 208 — the branded catalogue
/// always carries it — and everything optional is left to the caller.
function branded(extra: Record<string, unknown> = {}) {
  return {
    fdcId: 123456,
    description: 'Marinara Sauce',
    dataType: 'Branded',
    brandOwner: 'Rao\'s',
    gtinUpc: '00012345678905',
    servingSize: 125,
    servingSizeUnit: 'g',
    householdServingFullText: '1/2 cup',
    foodNutrients: [
      { nutrientNumber: '208', value: 56 },
      { nutrientNumber: '203', value: 1.6 },
      { nutrientNumber: '205', value: 4.8 },
      { nutrientNumber: '204', value: 4 },
    ],
    ...extra,
  };
}

Deno.test('the pack size reaches the client', async (t) => {
  await t.step('as the label states it', () => {
    const match = toMatch(branded({ packageWeight: '24 oz' }));
    assertEquals(match?.pack_size, '24 oz');
  });

  await t.step('metric, when that is what the label says', () => {
    const match = toMatch(branded({ packageWeight: '680 g' }));
    assertEquals(match?.pack_size, '680 g');
  });

  await t.step('trimmed of the whitespace USDA leaves on it', () => {
    const match = toMatch(branded({ packageWeight: '  24 oz  ' }));
    assertEquals(match?.pack_size, '24 oz');
  });

  await t.step('stated once, when the label states it twice', () => {
    // FDC routinely writes both units into the one field. The client's parser
    // reads "24 oz/680 g" as a unit it has never heard of and answers null, so
    // the slash is unpicked on this side — a redeploy rather than a release.
    const match = toMatch(branded({ packageWeight: '24 oz/680 g' }));
    assertEquals(match?.pack_size, '24 oz');
  });

  await t.step('and the rest of the food is untouched by it', () => {
    const match = toMatch(branded({ packageWeight: '24 oz' }));
    assertEquals(match?.name, 'Marinara Sauce');
    assertEquals(match?.serving_grams, 125);
    assertEquals(match?.serving_label, '1/2 cup');
    assertEquals(match?.per_100g.kcal, 56);
  });
});

Deno.test('a pack size nobody stated is null, never a guess', async (t) => {
  // A wrong pack size does not fail loudly. It silently buys the wrong amount,
  // so every doubtful shape here answers null and lets the client fall back to
  // the weight it already trusts.
  const nothing: Record<string, unknown> = {
    'absent entirely': undefined,
    'explicitly null': null,
    'an empty string': '',
    'whitespace only': '   ',
    'a lone slash': '/',
    'nothing before the slash': ' /680 g',
  };

  for (const [why, value] of Object.entries(nothing)) {
    await t.step(why, () => {
      assertEquals(packSizeOf(branded({ packageWeight: value })), null);
    });
  }

  await t.step('a curated food, which has no package at all', () => {
    const foundation = {
      fdcId: 2345,
      description: 'Peppers, sweet, red, raw',
      dataType: 'Foundation',
      foodNutrients: [{ nutrientNumber: '957', value: 26 }],
    };
    assertEquals(toMatch(foundation)?.pack_size, null);
  });
});

Deno.test('an unreadable pack size is passed on, not repaired', () => {
  // "1 lb 4 oz" is a real FDC value and the client's parser cannot read it.
  // Guessing at it here would be worse than the null it becomes: this side
  // straightens out USDA's own slash and nothing else.
  assertEquals(packSizeOf(branded({ packageWeight: '1 lb 4 oz' })), '1 lb 4 oz');
  assertEquals(packSizeOf(branded({ packageWeight: 'family size' })), 'family size');
});

// ---------------------------------------------------------------------------
// Portion rows
// ---------------------------------------------------------------------------

/// Lettuce, iceberg, raw — fdcId 169248, NDB 11252, as FDC states it.
///
/// Verbatim, including the `measureUnit` of "undetermined" that the curated
/// datasets put on almost every row. These are the same records the Dart
/// parser's suite is built on, so the two ends agree about one reality.
const icebergPortions = {
  fdcId: 169248,
  description: 'Lettuce, iceberg (includes crisphead types), raw',
  foodPortions: [
    {
      amount: 1,
      gramWeight: 57,
      modifier: 'cup, chopped (1/2" pieces, loosely packed)',
      measureUnit: { id: 9999, name: 'undetermined' },
    },
    {
      amount: 1,
      gramWeight: 72,
      modifier: 'cup shredded',
      measureUnit: { id: 9999, name: 'undetermined' },
    },
    {
      amount: 1,
      gramWeight: 755,
      modifier: 'head, large',
      measureUnit: { id: 9999, name: 'undetermined' },
    },
  ],
};

Deno.test('portion rows keep the text the unit is hiding in', () => {
  const rows = toPortionRows(icebergPortions);

  assertEquals(rows.length, 3);
  assertEquals(rows[0].modifier, 'cup, chopped (1/2" pieces, loosely packed)');
  assertEquals(rows[0].gram_weight, 57);
  assertEquals(rows[0].amount, 1);
  // Passed through rather than dropped: it is useless here and real on the
  // rows where FDC states an actual unit.
  assertEquals(rows[0].measure_unit, 'undetermined');
});

Deno.test('a head of lettuce travels — judging it is the parser\'s job', () => {
  // The server narrows; it does not decide. "head, large" at 755 g is a
  // catastrophic cup and the Dart parser rejects it, in one place, with a
  // test that says why. Rejecting it here as well would be the same rule in
  // two languages, which is how two rules happen.
  const rows = toPortionRows(icebergPortions);
  assertEquals(rows[2].modifier, 'head, large');
});

Deno.test('a row with no usable weight states nothing and does not travel', () => {
  const rows = toPortionRows({
    foodPortions: [
      { amount: 1, gramWeight: null, modifier: 'cup' },
      { amount: 1, gramWeight: 0, modifier: 'cup' },
      { amount: 1, gramWeight: -5, modifier: 'cup' },
      { amount: 1, gramWeight: 'nonsense', modifier: 'cup' },
      { amount: 1, gramWeight: 140, modifier: 'cup' },
    ],
  });

  assertEquals(rows.length, 1);
  assertEquals(rows[0].gram_weight, 140);
});

Deno.test('a missing amount means one of whatever the text describes', () => {
  const rows = toPortionRows({
    foodPortions: [{ gramWeight: 28.35, modifier: 'oz (60 raisins)' }],
  });

  assertEquals(rows[0].amount, 1);
});

Deno.test('a food with no portions is an empty list, not a failure', () => {
  assertEquals(toPortionRows({ fdcId: 1 }), []);
  assertEquals(toPortionRows({ foodPortions: 'not a list' }), []);
  assertEquals(toPortionRows(null), []);
});

Deno.test('blank text becomes null rather than an empty string', () => {
  const rows = toPortionRows({
    foodPortions: [
      { amount: 1, gramWeight: 50, modifier: '   ', portionDescription: '' },
    ],
  });

  assertEquals(rows[0].modifier, null);
  assertEquals(rows[0].portion_description, null);
  assertEquals(rows[0].measure_unit, null);
});
