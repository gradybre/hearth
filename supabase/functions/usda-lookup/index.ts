// USDA FoodData Central, behind the server (spec §5.5, CLAUDE.md §8.1).
//
// This function exists for exactly one reason: FDC requires an API key, and a
// key in the client is a key anyone can pull out of the app bundle. Open Food
// Facts needs no key and is called directly; USDA cannot be, so the app asks
// this function and the function asks USDA.
//
// A second benefit worth having: USDA's response shape is awkward and changes.
// Parsing it here means a fix is a redeploy rather than an App Store release.
// That parsing lives in `narrow.ts`, because this file calls `Deno.serve` and
// importing it to test the narrowing would start a server.
//
// verify_jwt is on (the default), so only a signed-in Hearth user can spend
// this project's USDA quota.

import { type Match, toMatch } from './narrow.ts';
import { combinePasses, CURATED_DATA_TYPES, type Pass } from './rank.ts';

const FDC = 'https://api.nal.usda.gov/fdc/v1';

Deno.serve(async (request: Request): Promise<Response> => {
  if (request.method !== 'POST') {
    return json({ error: 'POST only' }, 405);
  }

  const key = Deno.env.get('USDA_FDC_API_KEY');
  if (!key) {
    // Configuration, not a lookup failure — say so plainly rather than
    // returning an empty result the client would read as "no such food".
    return json({ error: 'USDA_FDC_API_KEY is not set on this project' }, 500);
  }

  let body: { barcode?: string; query?: string; limit?: number };
  try {
    body = await request.json();
  } catch {
    return json({ error: 'expected a JSON body' }, 400);
  }

  const barcode = (body.barcode ?? '').trim();
  const query = (body.query ?? '').trim();
  const limit = Math.min(Math.max(body.limit ?? 20, 1), 50);

  if (!barcode && !query) {
    return json({ error: 'give a barcode or a query' }, 400);
  }

  try {
    if (barcode) return json({ matches: await byBarcode(barcode, key) });

    const merged = await searchText(query, limit, key);
    if ('failed' in merged) {
      // Both passes failed, so this is upstream being unreachable rather than
      // a food that is not there. 502 and an empty list: the client reads that
      // as "this source had nothing" and the chain moves on.
      console.error(`both FDC passes failed for "${query}": ${merged.failed}`);
      return json({ error: merged.failed, matches: [] }, 502);
    }
    return json({ matches: merged.matches });
  } catch (error) {
    // Upstream being unreachable is not this function's failure, and the
    // client treats a 502 as "this source had nothing" and moves on.
    return json({ error: `${error}`, matches: [] }, 502);
  }
});

/// FDC has no barcode endpoint. Searching the branded dataset for the number
/// and then insisting on an exact GTIN match is the documented way, and the
/// insistence matters: search alone happily returns near-misses, and a
/// near-miss here is the wrong food's macros in someone's day.
async function byBarcode(barcode: string, key: string): Promise<Match[]> {
  const found = await search(barcode, 25, key, 'Branded');
  const exact = found.filter((m) => m.barcode === barcode);
  return exact.length > 0 ? [exact[0]] : [];
}

/// Text search, in two passes.
///
/// The unrestricted pass is the answer FDC would have given on its own. The
/// curated pass is here because that answer buries the ingredient: a search for
/// "sweet potato" puts tots, bread, pie and chips above the vegetable, whose
/// own entries start at position 12. `rank.ts` explains the ordering and why
/// restricting the query to the curated datasets is not enough by itself.
///
/// Two requests per search rather than one. That is the cost, and it is paid
/// concurrently so the user waits for the slower of the two rather than the sum.
///
/// Neither pass may take the other down with it. The first version of this
/// caught only the curated pass, so a 429 or a timeout on the unrestricted one
/// rejected the pair and threw away curated rows already in hand — the better
/// rows, discarded because the worse request failed. `combinePasses` holds that
/// policy because `index.ts` cannot be imported to test it.
async function searchText(
  query: string,
  limit: number,
  key: string,
): Promise<{ matches: Match[] } | { failed: string }> {
  const [curated, general] = await Promise.all([
    attempt(
      'curated',
      () => search(query, limit, key, CURATED_DATA_TYPES.join(',')),
    ),
    attempt('general', () => search(query, limit, key)),
  ]);

  return combinePasses(curated, general, query, limit);
}

/// Run one pass, and say so in the logs if it failed.
///
/// Without the log a renamed dataset or a spent quota silently reverts this
/// function to the behaviour it had before the curated pass existed: green
/// tests, nothing in the logs, and the feature entirely dead.
async function attempt(
  label: string,
  run: () => Promise<Match[]>,
): Promise<Pass> {
  try {
    return { ok: true, matches: await run() };
  } catch (error) {
    console.error(`FDC ${label} pass failed: ${error}`);
    return { ok: false, error: `${label}: ${error}` };
  }
}

async function search(
  query: string,
  limit: number,
  key: string,
  dataType?: string,
): Promise<Match[]> {
  const url = new URL(`${FDC}/foods/search`);
  url.searchParams.set('api_key', key);
  url.searchParams.set('query', query);
  url.searchParams.set('pageSize', `${limit}`);
  if (dataType) url.searchParams.set('dataType', dataType);

  const response = await fetch(url, {
    signal: AbortSignal.timeout(8000),
  });
  if (!response.ok) throw new Error(`FDC returned ${response.status}`);

  const payload = await response.json();
  const foods: unknown[] = Array.isArray(payload?.foods) ? payload.foods : [];

  return foods
    .map(toMatch)
    .filter((m): m is Match => m !== null);
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json' },
  });
}
