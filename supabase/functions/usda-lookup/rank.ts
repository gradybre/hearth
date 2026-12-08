// Putting the food that was asked for at the top of what FDC sent back.
//
// Split out of `index.ts` for the same reason as `narrow.ts`: that file calls
// `Deno.serve` at the top level, so importing it to test the judgement would
// start a server. The orchestration lives here too — which pass is allowed to
// fail, and how the two are merged — because that policy is the part most
// worth a test and the part `index.ts` cannot offer one for.
//
// This exists because FDC's own relevance is not usable as an answer. A search
// for "sweet potato" returns, in order: two branded packets, then sweet potato
// tots, bread, pie, chips and paste. The vegetable's own entries begin at
// position 12 and its raw entry at 26, and USDA's Foundation record for it sits
// at 22 — all far below any page Hearth fetches, and far below the seven
// results `NutritionLookup` gives one source. Restricting the query to the
// curated datasets does not fix it either: ask FDC for Foundation and SR Legacy
// alone and it leads with "Sweet potato leaves, raw" and four jars of baby food.
//
// So the ordering has to happen here, and it reads the name the same way
// `lib/domain/foods/food_relevance.dart` does on the Dart side: the head noun
// of the clause that says what the thing *is*, then how much of the query the
// name answers less what it spends saying something else.
//
// Both halves are needed, and the first alone is not enough. USDA inverts a
// name onto its head noun ("Peppers, bell, red, raw") while a branded label
// spells the phrase out in order ("RED BELL PEPPER VEGGIE CHIPS"), so asking
// only "does the name contain every word typed" ranks the chips above the
// pepper — the complaint `FoodRelevance` was written to answer. But the head
// noun alone gets a whole class of USDA names backwards: USDA writes the cut
// *after* the comma ("Chicken, broilers or fryers, breast, meat only, raw"),
// so the head of its first clause is the genus and a query for "chicken
// breast" reads as a different kind of thing, while the packet "CHICKEN
// BREAST" reads as the same one. That is why a name answering every word
// typed, with nothing extra in its kind clause, is admitted to the top tier
// too, and why closeness of wording orders what is inside a tier.
//
// The two implementations are deliberately the same rule in two languages, and
// have to move together: this one decides which twenty results cross the wire,
// and the Dart one decides how they sit among Open Food Facts' answers.

import type { Match } from './narrow.ts';

/// The datasets USDA curates itself, as `dataType` spells them.
///
/// Foundation is the best data USDA has on a raw ingredient; SR Legacy is the
/// older standard reference and still the only curated entry for a great many
/// staples. Branded and Survey are catalogues of products and prepared dishes.
///
/// Narrower than the client's `_genericDataTypes` in
/// `lib/data/adapters/usda_nutrition_source.dart`, which also counts Survey.
/// Deliberately: Survey is generic enough to prefer over a packet once the
/// results are in hand, but it is not worth spending a second FDC request on.
export const CURATED_DATA_TYPES = ['Foundation', 'SR Legacy'];

/// Words shorter than this carry no meaning a match is obliged to honour.
/// Mirrors `_minimumMatchWordLength` in `lib/domain/text/text_normaliser.dart`.
const MIN_WORD_LENGTH = 3;

/// How much a name is docked for the share of its kind clause spent on words
/// nobody asked for. Mirrors `FoodRelevance._surplusWeight`.
const SURPLUS_WEIGHT = 60;

/// Words that mark what follows as an addition rather than the thing itself,
/// so "sweet potato with butter" is still a sweet potato.
const JOINERS = new Set([
  'containing',
  'covered',
  'dipped',
  'filled',
  'flavored',
  'flavoured',
  'topped',
  'with',
  'without',
]);

/// Lowercases, turns hyphens and slashes into spaces, drops the rest of the
/// punctuation, and keeps the words long enough to mean something.
export function words(raw: string): string[] {
  return raw
    .toLowerCase()
    .replace(/[-/]/g, ' ')
    .replace(/[^a-z0-9\s]/g, '')
    .split(/\s+/)
    .filter((word) => word.length >= MIN_WORD_LENGTH);
}

/// The part of a description that says what the thing *is*.
///
/// Everything up to the first comma or bracket, then cut again at a joiner.
/// USDA writes "Peppers, sweet, red, raw" and a label writes "FIORI, RED BELL
/// PEPPER"; in both the first clause is the food and the rest qualifies it.
export function kindWords(name: string): string[] {
  const clause = name.split(/[,([:;–—]/)[0];
  const kind = words(clause);
  const joiner = kind.findIndex((word) => JOINERS.has(word));
  return joiner > 0 ? kind.slice(0, joiner) : kind;
}

/// The head noun: the last word that is a word rather than a number. Sizes
/// trail food names constantly ("milk 2"), and the head is still the milk.
export function headOf(ws: string[]): string | null {
  for (let i = ws.length - 1; i >= 0; i--) {
    if (/[a-z]/.test(ws[i])) return ws[i];
  }
  return null;
}

/// A word and its plural, so USDA's plural produce answers a singular query.
function stems(word: string): Set<string> {
  const found = new Set([word]);
  if (word.length > 4 && word.endsWith('ies')) {
    found.add(`${word.slice(0, -3)}y`);
  }
  if (word.length > 4 && word.endsWith('es')) found.add(word.slice(0, -2));
  if (word.length > 3 && word.endsWith('s') && !word.endsWith('ss')) {
    found.add(word.slice(0, -1));
  }
  return found;
}

/// Whether two words are the same word, give or take a plural.
export function sameWord(a: string, b: string): boolean {
  if (a === b) return true;
  const left = stems(a);
  for (const stem of stems(b)) {
    if (left.has(stem)) return true;
  }
  return false;
}

/// Whether [name] denotes the same kind of thing [query] asked for.
///
/// False when either side has no head noun to compare — an empty query asks
/// nothing. On its own this is not the whole test; see [relevanceOf].
export function sameKind(name: string, query: string): boolean {
  const wanted = headOf(words(query));
  const offered = headOf(kindWords(name));
  if (wanted === null || offered === null) return false;
  return sameWord(wanted, offered);
}

/// How [name] answers a query already reduced to [terms] by [words].
///
/// A port of `FoodRelevance.of`, including the part the first version of this
/// file dropped: `score`. Without it two names that are both the right kind of
/// thing are indistinguishable, and a plain russet potato — "potatoes" answers
/// "potato" — sits level with the sweet potato someone actually typed.
export function relevanceOf(name: string, terms: string[]): {
  topTier: boolean;
  score: number;
} {
  if (terms.length === 0) return { topTier: false, score: 0 };

  const whole = words(name);
  const kind = kindWords(name);

  const answered = terms.filter((term) =>
    whole.some((word) => sameWord(word, term))
  ).length;
  const surplus = kind.filter((word) =>
    !terms.some((term) => sameWord(word, term))
  ).length;

  const coverage = (answered * 100) / terms.length;
  const spent = kind.length === 0 ? 0 : surplus / kind.length;

  const wanted = headOf(terms);
  const offered = kind.length === 0 ? null : headOf(kind);
  const headMatches = wanted !== null && offered !== null &&
    sameWord(wanted, offered);

  return {
    // A name is the thing asked for when it answers every word typed *and*
    // either its head noun is the kind asked for or its kind clause claims to
    // be nothing else.
    //
    // Both halves earn their place. Dropping the coverage test lets "Milk,
    // whole, 3.25% milkfat" head a search for almond milk, because "milk"
    // answers "milk" and USDA's curated flag then settles it; dropping the
    // second test gets USDA's inverted cuts backwards; and dropping the
    // surplus test is what put the veggie chips above the pepper.
    topTier: coverage === 100 && (headMatches || surplus === 0),
    score: Math.round(coverage - SURPLUS_WEIGHT * spent),
  };
}

/// One FDC request's outcome. A pass that failed is not the same as a pass
/// that found nothing, and merging the two would hide a dead dataset.
export type Pass = { ok: true; matches: Match[] } | { ok: false; error: string };

/// The share of a page kept for the unrestricted pass when it has something of
/// its own to offer.
///
/// Spec §5.5 gives USDA its place in the chain as the branded/UPC backstop, so
/// the curated pass filling every slot would answer a different question than
/// the one the chain asks. `NutritionLookup` guards the same way between
/// sources, for the same reason, after Open Food Facts once filled the quota
/// and USDA was never reached at all.
const GENERAL_SHARE = 1 / 3;

/// Merge the two passes into the page the client gets.
///
/// Returns the error only when *both* passes failed: curated rows already in
/// hand are the better ones, and throwing them away because the unrestricted
/// request timed out is the wrong way round.
export function combinePasses(
  curated: Pass,
  general: Pass,
  query: string,
  limit: number,
): { matches: Match[] } | { failed: string } {
  if (!curated.ok && !general.ok) {
    return { failed: `${curated.error}; ${general.error}` };
  }

  return {
    matches: orderForQuery(
      curated.ok ? curated.matches : [],
      general.ok ? general.matches : [],
      query,
      limit,
    ),
  };
}

/// What the function answers with: the kind of thing asked for first, then
/// closeness of wording, then curated data, and FDC's own relevance left to
/// order everything that is still tied — among four genuine sweet potatoes,
/// nothing here knows which one somebody wants.
///
/// The two passes overlap by design (the curated query is a slice of the
/// unrestricted one), so the same food arrives twice and is offered once.
/// [curated] is listed first, which is what makes the curated copy the one
/// that survives.
export function orderForQuery(
  curated: Match[],
  general: Match[],
  query: string,
  limit: number,
): Match[] {
  const room = Math.max(limit, 0);
  if (room === 0) return [];

  const seen = new Set<number>();
  const candidates: {
    match: Match;
    curated: boolean;
    order: number;
    topTier: boolean;
    score: number;
  }[] = [];

  const terms = words(query);

  for (const [matches, fromCurated] of [
    [curated, true] as const,
    [general, false] as const,
  ]) {
    for (const match of matches) {
      // Only a real id identifies a food. `narrow.ts` falls back to 0 for a
      // missing one and yields NaN for a non-numeric one, and deduping on
      // either would quietly collapse unrelated foods into one.
      const identified = Number.isFinite(match.fdc_id) && match.fdc_id > 0;
      if (identified) {
        if (seen.has(match.fdc_id)) continue;
        seen.add(match.fdc_id);
      }
      const { topTier, score } = relevanceOf(match.name, terms);
      candidates.push({
        match,
        curated: fromCurated,
        order: candidates.length,
        topTier,
        score,
      });
    }
  }

  // Nothing in the query is long enough to match on, so there is no judgement
  // to make and FDC's unrestricted relevance is the best answer available —
  // which is exactly what this function returned before the curated pass
  // existed. Preferring curated here would reshuffle a page on no evidence.
  if (terms.length === 0) {
    const byPass = [
      ...candidates.filter((c) => !c.curated),
      ...candidates.filter((c) => c.curated),
    ];
    return byPass.slice(0, room).map((c) => c.match);
  }

  candidates.sort((a, b) => {
    if (a.topTier !== b.topTier) return a.topTier ? -1 : 1;
    if (a.score !== b.score) return b.score - a.score;
    if (a.curated !== b.curated) return a.curated ? -1 : 1;
    return a.order - b.order;
  });

  const reserved = Math.min(
    Math.floor(room * GENERAL_SHARE),
    candidates.filter((c) => !c.curated).length,
  );

  const taken: typeof candidates = [];
  const held: typeof candidates = [];
  for (const candidate of candidates) {
    if (taken.length >= room) break;
    const curatedTaken = taken.filter((c) => c.curated).length;
    if (candidate.curated && curatedTaken >= room - reserved) {
      held.push(candidate);
      continue;
    }
    taken.push(candidate);
  }
  // The reservation is a floor for the unrestricted pass, not a hole in the
  // page: anything it did not claim goes back to the curated rows held above.
  for (const candidate of held) {
    if (taken.length >= room) break;
    taken.push(candidate);
  }

  return taken.map((c) => c.match);
}
