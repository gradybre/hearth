// Putting the food that was asked for at the top of what FDC sent back.
//
// Split out of `index.ts` for the same reason as `narrow.ts`: that file calls
// `Deno.serve` at the top level, so importing it to test the judgement would
// start a server.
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
// `lib/domain/foods/food_relevance.dart` does on the Dart side — the head noun
// of the clause that says what the thing *is*. That rule is the only one that
// reads both naming styles correctly: USDA inverts a name onto its head noun
// ("Peppers, bell, red, raw") while a branded label spells the phrase out in
// order ("RED BELL PEPPER VEGGIE CHIPS"). Asking the simpler question — does
// the name contain every word typed — ranks the chips above the pepper, which
// is the exact complaint `FoodRelevance` was written to answer.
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
export const CURATED_DATA_TYPES = ['Foundation', 'SR Legacy'];

/// Words shorter than this carry no meaning a match is obliged to honour.
/// Mirrors `_minimumMatchWordLength` in `lib/domain/text/text_normaliser.dart`.
const MIN_WORD_LENGTH = 3;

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
/// nothing, and nothing is a worse answer than leaving FDC's order alone.
export function sameKind(name: string, query: string): boolean {
  const wanted = headOf(words(query));
  const offered = headOf(kindWords(name));
  if (wanted === null || offered === null) return false;
  return sameWord(wanted, offered);
}

/// What the function answers with: the kind of thing asked for first, curated
/// data preferred once that is settled, and FDC's own relevance left to order
/// everything inside a tier — among four genuine sweet potatoes, nothing here
/// knows which one somebody wants.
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
  const seen = new Set<number>();
  const candidates: { match: Match; curated: boolean }[] = [];

  for (const [matches, fromCurated] of [
    [curated, true] as const,
    [general, false] as const,
  ]) {
    for (const match of matches) {
      if (seen.has(match.fdc_id)) continue;
      seen.add(match.fdc_id);
      candidates.push({ match, curated: fromCurated });
    }
  }

  const rank = (c: { match: Match; curated: boolean }): number =>
    (sameKind(c.match.name, query) ? 0 : 2) + (c.curated ? 0 : 1);

  // `sort` is stable, which is what keeps FDC's relevance inside a tier.
  candidates.sort((a, b) => rank(a) - rank(b));

  return candidates.slice(0, Math.max(limit, 0)).map((c) => c.match);
}
