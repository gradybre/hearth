import { assertEquals } from 'jsr:@std/assert@1';

import type { Match } from './narrow.ts';
import { orderForQuery, sameKind } from './rank.ts';

/// Ordering what FDC sent back, without asking FDC for it (spec §5.5).
///
/// These payloads are the real descriptions FDC answers with, kept verbatim
/// because the whole difficulty is their shape: USDA inverts a name onto its
/// head noun ("Peppers, bell, red, raw") while a branded label spells the
/// phrase out in order ("RED BELL PEPPER VEGGIE CHIPS"), and a rule that
/// reads one correctly can easily read the other backwards.

function food(name: string, dataType: string, fdcId = 0): Match {
  return {
    fdc_id: fdcId === 0 ? name.length * 7 + dataType.length : fdcId,
    name,
    brand: null,
    barcode: null,
    data_type: dataType,
    per_100g: {
      kcal: 90,
      protein_g: 2,
      carb_g: 20,
      fat_g: 0,
      fiber_g: null,
      sodium_mg: null,
      cholesterol_mg: null,
    },
    serving_grams: null,
    serving_label: null,
    pack_size: null,
    confidence: 0.5,
  };
}

function names(matches: Match[]): string[] {
  return matches.map((m) => m.name);
}

Deno.test('a sweet potato outranks the leaves and the baby food', () => {
  // FDC's own relevance for "sweet potato" really does lead with the leaves
  // and four jars of baby food; the tuber starts at position 12 and its raw
  // entry at 26. That is the whole bug this ordering exists to fix.
  const curated = [
    food('Sweet potato leaves, raw', 'SR Legacy'),
    food('Babyfood, corn and sweet potatoes, strained', 'SR Legacy'),
    food('Snacks, sweet potato chips, unsalted', 'SR Legacy'),
    food('Sweet potato, cooked, baked in skin, flesh, without salt', 'SR Legacy'),
  ];

  assertEquals(names(orderForQuery(curated, [], 'sweet potato', 10)), [
    'Sweet potato, cooked, baked in skin, flesh, without salt',
    'Sweet potato leaves, raw',
    'Babyfood, corn and sweet potatoes, strained',
    'Snacks, sweet potato chips, unsalted',
  ]);
});

Deno.test('an inverted USDA name beats a branded label that spells the query out', () => {
  // The regression this must never cause: "red bell pepper" already works,
  // and it works because the pepper's name is read on its head noun. A rule
  // that asked "does the name contain every word typed" would put the veggie
  // chips first, which is the exact complaint `FoodRelevance` was written for.
  const general = [
    food('RED BELL PEPPER VEGGIE CHIPS, RED BELL PEPPER', 'Branded'),
    food('Peppers, bell, red, raw', 'Foundation'),
  ];

  assertEquals(names(orderForQuery([], general, 'red bell pepper', 10)), [
    'Peppers, bell, red, raw',
    'RED BELL PEPPER VEGGIE CHIPS, RED BELL PEPPER',
  ]);
});

Deno.test('a plural name answers a singular query', () => {
  // USDA's Foundation entry for this vegetable is written in the plural, and
  // the household types the singular.
  assertEquals(sameKind('Sweet potatoes, orange flesh, without skin, raw', 'sweet potato'), true);
  assertEquals(sameKind('Sweet potato, cooked, boiled, without skin', 'sweet potato'), true);
  assertEquals(sameKind('Sweet potato tots', 'sweet potato'), false);
  assertEquals(sameKind('Pie, sweet potato', 'sweet potato'), false);
  assertEquals(sameKind('Bread, sweet potato', 'sweet potato'), false);
});

Deno.test('curated wins only once both answer the query', () => {
  // A curated entry that is not the kind of thing asked for does not get to
  // climb over a branded one that is: "Snacks, sweet potato chips" is chips
  // whichever dataset it came from.
  const curated = [food('Snacks, sweet potato chips, unsalted', 'SR Legacy')];
  const general = [
    food('SWEET POTATO', 'Branded'),
    food('Sweet potato, NFS', 'Survey (FNDDS)'),
  ];

  assertEquals(names(orderForQuery(curated, general, 'sweet potato', 10)), [
    'SWEET POTATO',
    'Sweet potato, NFS',
    'Snacks, sweet potato chips, unsalted',
  ]);
});

Deno.test('curated comes first when both are the kind asked for', () => {
  const curated = [food('Sweet potato, cooked, boiled, without skin', 'SR Legacy')];
  const general = [food('SWEET POTATO', 'Branded')];

  assertEquals(names(orderForQuery(curated, general, 'sweet potato', 10)), [
    'Sweet potato, cooked, boiled, without skin',
    'SWEET POTATO',
  ]);
});

Deno.test('the same food fetched twice is offered once', () => {
  // The two passes overlap by design: the curated query is a slice of the
  // unrestricted one, so every curated hit can arrive twice.
  const curated = [food('Sweet potato, canned, mashed', 'SR Legacy', 168484)];
  const general = [
    food('Sweet potato, canned, mashed', 'SR Legacy', 168484),
    food('Sweet potato, NFS', 'Survey (FNDDS)', 999001),
  ];

  const ordered = orderForQuery(curated, general, 'sweet potato', 10);
  assertEquals(names(ordered), ['Sweet potato, canned, mashed', 'Sweet potato, NFS']);
});

Deno.test('FDC order survives inside a tier', () => {
  // Nothing here claims to know which sweet potato somebody wants; among
  // answers of the same kind, FDC's own relevance is the best signal left.
  const curated = [
    food('Sweet potato, canned, mashed', 'SR Legacy'),
    food('Sweet potato, cooked, boiled, without skin', 'SR Legacy'),
    food('Sweet potato, raw, unprepared', 'SR Legacy'),
  ];

  assertEquals(names(orderForQuery(curated, [], 'sweet potato', 10)), [
    'Sweet potato, canned, mashed',
    'Sweet potato, cooked, boiled, without skin',
    'Sweet potato, raw, unprepared',
  ]);
});

Deno.test('the limit is honoured after ordering, not before', () => {
  const curated = [
    food('Sweet potato leaves, raw', 'SR Legacy'),
    food('Babyfood, juice, apple-sweet potato', 'SR Legacy'),
    food('Sweet potato, cooked, boiled, without skin', 'SR Legacy'),
  ];

  assertEquals(names(orderForQuery(curated, [], 'sweet potato', 1)), [
    'Sweet potato, cooked, boiled, without skin',
  ]);
});

Deno.test('a query with nothing to match on keeps what FDC sent', () => {
  const general = [food('SWEET POTATO', 'Branded'), food('Sweet potato tots', 'Survey (FNDDS)')];

  assertEquals(names(orderForQuery([], general, '', 10)), [
    'SWEET POTATO',
    'Sweet potato tots',
  ]);
});
