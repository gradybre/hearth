import { assertEquals } from 'jsr:@std/assert@1';

import type { Match } from './narrow.ts';
import { combinePasses, orderForQuery, relevanceOf, sameKind, words } from './rank.ts';

/// Ordering what FDC sent back, without asking FDC for it (spec §5.5).
///
/// These payloads are the real descriptions FDC answers with, kept verbatim
/// because the whole difficulty is their shape: USDA inverts a name onto its
/// head noun ("Peppers, bell, red, raw") while a branded label spells the
/// phrase out in order ("RED BELL PEPPER VEGGIE CHIPS"), and a rule that
/// reads one correctly can easily read the other backwards.

// A fixture's id only has to be unique. Deriving it from the name collided
// quietly, and a collision is dropped by the dedupe below and surfaces as a
// baffling failure somewhere else.
let nextId = 1;

function food(name: string, dataType: string, fdcId = 0): Match {
  return {
    fdc_id: fdcId === 0 ? (nextId += 1) : fdcId,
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
  //
  // The two copies are given different `data_type` on purpose: asserting on
  // names alone passed whichever copy survived, so it never tested the claim
  // that the curated one is the one kept.
  const curated = [food('Sweet potato, canned, mashed', 'SR Legacy', 168484)];
  const general = [
    food('Sweet potato, canned, mashed', 'Branded', 168484),
    food('Sweet potato, NFS', 'Survey (FNDDS)', 999001),
  ];

  const ordered = orderForQuery(curated, general, 'sweet potato', 10);
  assertEquals(names(ordered), ['Sweet potato, canned, mashed', 'Sweet potato, NFS']);
  assertEquals(ordered[0].data_type, 'SR Legacy');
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


// ---------------------------------------------------------------------------
// Regressions found reviewing the first version of this file, each of which it
// shipped green. The head noun alone decided the tier then, and `score` — the
// other half of `FoodRelevance` — had been dropped.
// ---------------------------------------------------------------------------

Deno.test('USDA writing the cut after the comma still answers the query', () => {
  // The rule that fixed "sweet potato" got this whole class backwards. USDA
  // inverts onto the genus — the head of "Chicken, broilers or fryers, breast,
  // meat only, raw" is *chicken* — so a query for "chicken breast" read the
  // curated entry as a different kind of thing and the packet as the same one,
  // putting the branded label above USDA's own data. Deterministically.
  for (
    const [name, query] of [
      ['Chicken, broilers or fryers, breast, meat only, raw', 'chicken breast'],
      ['Egg, white, raw, fresh', 'egg whites'],
      ['Pork, fresh, loin, whole, raw', 'pork loin'],
    ] as const
  ) {
    const label = query.toUpperCase();
    assertEquals(
      names(orderForQuery([food(name, 'SR Legacy')], [food(label, 'Branded')], query, 10)),
      [name, label],
      `${query} should lead with USDA's own entry`,
    );
  }
});

Deno.test('sharing only the head noun is not being the thing asked for', () => {
  // "Potatoes" answers "potato" and "milk" answers "milk", so the head-noun
  // rule alone put a russet potato and a carton of dairy milk in the top tier
  // for "sweet potato" and "almond milk" — above the real answer, because the
  // curated flag then settled it.
  assertEquals(
    names(orderForQuery(
      [
        food('Potatoes, russet, flesh and skin, raw', 'SR Legacy'),
        food('Sweet potato, raw', 'Foundation'),
      ],
      [],
      'sweet potato',
      10,
    )),
    ['Sweet potato, raw', 'Potatoes, russet, flesh and skin, raw'],
  );

  assertEquals(
    names(orderForQuery(
      [food('Milk, whole, 3.25% milkfat', 'Foundation')],
      [food('ALMOND MILK UNSWEETENED', 'Branded')],
      'almond milk',
      10,
    )),
    ['ALMOND MILK UNSWEETENED', 'Milk, whole, 3.25% milkfat'],
  );
});

Deno.test('the veggie chips stay below the pepper', () => {
  // The case `FoodRelevance` was written for, re-checked here because the fix
  // above admits a name that answers every word typed. These do — and their
  // kind clause spends most of itself saying chips, sauce and hummus.
  assertEquals(
    names(orderForQuery(
      [food('Peppers, bell, red, raw', 'Foundation')],
      [
        food('RED BELL PEPPER VEGGIE CHIPS', 'Branded'),
        food('CREAMY RED BELL PEPPER SAUCE', 'Branded'),
      ],
      'red bell pepper',
      10,
    ))[0],
    'Peppers, bell, red, raw',
  );
});

Deno.test('a top-tier name answers every word and claims nothing else', () => {
  const terms = words('sweet potato');
  assertEquals(relevanceOf('Sweet potato, raw', terms).topTier, true);
  assertEquals(relevanceOf('SWEET POTATO', terms).topTier, true);
  // Answers both words, but its kind clause is partly about leaves.
  assertEquals(relevanceOf('Sweet potato leaves, raw', terms).topTier, false);
  // Right head noun, half the query.
  assertEquals(relevanceOf('Potatoes, russet, flesh and skin, raw', terms).topTier, false);
  // Nothing to judge: no term is long enough to match on.
  assertEquals(relevanceOf('Sweet potato, raw', words('pb')).topTier, false);
});

Deno.test('an unreadable query leaves both passes in FDC order', () => {
  // `words` drops anything under three characters, so "pb" reduces to nothing
  // and there is no judgement to make. Preferring curated here reshuffled a
  // page on no evidence; the honest answer is what FDC already said.
  const curated = [food('Soup, generic', 'SR Legacy')];
  const general = [food('PB BRAND SPREAD', 'Branded')];

  assertEquals(names(orderForQuery(curated, general, 'pb', 10)), [
    'PB BRAND SPREAD',
    'Soup, generic',
  ]);
});

Deno.test('the unrestricted pass keeps a share of the page', () => {
  // Spec §5.5 gives USDA its place in the chain as the branded/UPC backstop.
  // Both passes ask for `limit` and the merged list is sliced to `limit`, so
  // a staple with enough curated entries took every slot and no branded food
  // reached the client at all.
  const curated = [1, 2, 3, 4, 5, 6, 7].map((i) =>
    food(`Cheddar cheese, variant ${i}`, 'SR Legacy')
  );
  const general = [
    food('TILLAMOOK SHARP CHEDDAR CHEESE', 'Branded'),
    food('CABOT CHEDDAR CHEESE', 'Branded'),
  ];

  const ordered = orderForQuery(curated, general, 'cheddar cheese', 6);
  assertEquals(ordered.length, 6);
  assertEquals(ordered.filter((m) => m.data_type === 'Branded').length, 2);
});

Deno.test('a reserved share is a floor, not a hole in the page', () => {
  // Nothing branded to put in the reserved slots, so the curated rows held
  // back for them are given back rather than left out.
  const curated = [1, 2, 3, 4, 5].map((i) =>
    food(`Cheddar cheese, variant ${i}`, 'SR Legacy')
  );

  assertEquals(orderForQuery(curated, [], 'cheddar cheese', 5).length, 5);
});

Deno.test('a food with no usable id is not deduped away', () => {
  // `narrow.ts` falls back to 0 for a missing id and yields NaN for a
  // non-numeric one, and `Set` treats NaN as equal to NaN. Deduping on either
  // collapsed unrelated foods into one.
  for (const id of [0, Number.NaN]) {
    const general = [food('Sweet potato fries', 'Branded', id), food('Sweet potato chips', 'Branded', id)];
    assertEquals(
      names(orderForQuery([], general, 'sweet potato', 10)).length,
      2,
      `id ${id} should not collapse two foods`,
    );
  }
});

Deno.test('a pass that fails does not take the other down with it', () => {
  const potato = food('Sweet potato, raw', 'Foundation');

  // The unrestricted pass is the one that was fatal before: `Promise.all`
  // rejected and curated rows already in hand went out with it.
  const keptCurated = combinePasses(
    { ok: true, matches: [potato] },
    { ok: false, error: 'general: Error: FDC returned 429' },
    'sweet potato',
    10,
  );
  assertEquals('matches' in keptCurated && names(keptCurated.matches), ['Sweet potato, raw']);

  const keptGeneral = combinePasses(
    { ok: false, error: 'curated: Error: FDC returned 400' },
    { ok: true, matches: [potato] },
    'sweet potato',
    10,
  );
  assertEquals('matches' in keptGeneral && names(keptGeneral.matches), ['Sweet potato, raw']);
});

Deno.test('both passes failing is reported, not answered with an empty page', () => {
  // A dead source and a food that is not there have to look different, or a
  // spent quota reads as "USDA has never heard of a sweet potato".
  const merged = combinePasses(
    { ok: false, error: 'curated: boom' },
    { ok: false, error: 'general: boom' },
    'sweet potato',
    10,
  );
  assertEquals('failed' in merged, true);
  assertEquals('failed' in merged && merged.failed, 'curated: boom; general: boom');
});

Deno.test('asking for nothing returns nothing', () => {
  assertEquals(orderForQuery([food('Sweet potato, raw', 'Foundation')], [], 'sweet potato', 0), []);
});

Deno.test('sameKind reads a head noun, and says so when there is none', () => {
  assertEquals(sameKind('Sweet potato, raw', 'sweet potato'), true);
  assertEquals(sameKind('Sweet potato leaves, raw', 'sweet potato'), false);
  assertEquals(sameKind('Sweet potato, raw', ''), false);
  assertEquals(sameKind('', 'sweet potato'), false);
});
