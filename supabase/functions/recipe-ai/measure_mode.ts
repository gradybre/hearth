// Asking a model what one ingredient line weighs (packet §5).
//
// The ninth mode, and the only one a person has to ask for by name every
// single time. Everything else here runs off something the user was already
// doing — importing a recipe, reading a label. This one is a button that says
// it costs money, pressed on one line that could not be settled any other
// way.
//
// Split out of `index.ts` for the usual reason: that file calls `Deno.serve`,
// so importing it to test the prompt or the shaping would start a server.
//
// What is sent is deliberately narrow: the line's own text, the quantity, the
// food it is matched to, and the candidate measures Hearth already holds. No
// other line of the recipe, nothing about the household, no logs. The model
// is being asked to choose among records or to admit it is guessing — not to
// know anything about the people asking.

export const MEASURE_PROMPT = [
  'You are helping convert one recipe ingredient line into a weight in grams.',
  '',
  'You will be given the line, the quantity the recipe asks for, the food it',
  'has been matched to, and a numbered list of CANDIDATE measures that come',
  'from documented sources.',
  '',
  'Prefer a candidate. If one of them describes the form the line means, call',
  'the tool with that candidate\'s locator and preparation exactly as given,',
  'and do not supply a weight — the weight is taken from the record, not from',
  'you.',
  '',
  'If no candidate describes it, you may give one estimate_grams for the',
  'stated quantity, with short assumptions saying what you assumed.',
  '',
  'If you cannot do either responsibly, set insufficient to true. That is a',
  'perfectly good answer and is preferred to a guess you have no basis for.',
  '',
  'Never cite a source for an estimate. A citation you supply cannot be',
  'checked and will be discarded, so it misleads without helping.',
].join('\n');

/// The tool's shape. The trust rules are enforced again on the client — this
/// only keeps the reply parseable.
export const MEASURE_TOOL = {
  name: 'state_measure',
  description: 'State the weight of one ingredient line, or decline to.',
  input_schema: {
    type: 'object',
    properties: {
      candidate_locator: {
        type: 'string',
        description: 'The locator of the chosen candidate, copied exactly.',
      },
      candidate_preparation: {
        type: 'string',
        description: 'The preparation of the chosen candidate, copied exactly.',
      },
      estimate_grams: {
        type: 'number',
        description:
          'Grams for the whole stated quantity, when no candidate fits.',
      },
      assumptions: {
        type: 'array',
        items: { type: 'string' },
        description: 'Up to three short notes on what was assumed.',
      },
      insufficient: {
        type: 'boolean',
        description: 'True when there is no responsible answer.',
      },
    },
    required: [],
  },
} as const;

export interface MeasureCandidate {
  locator: string;
  preparation: string | null;
  portion: string;
  grams: number;
}

export interface MeasureAsk {
  line: string;
  quantity: string;
  food: string;
  brand?: string | null;
  candidates: MeasureCandidate[];
}

/// The user turn: only the five things the packet permits.
export function measureContent(ask: MeasureAsk): unknown[] {
  return [{ type: 'text', text: measureText(ask) }];
}

/// The text itself, split out so a test can read it without unwrapping a
/// content block.
export function measureText(ask: MeasureAsk): string {
  const lines: string[] = [
    `LINE: ${clip(ask.line, 200)}`,
    `QUANTITY: ${clip(ask.quantity, 60)}`,
    `FOOD: ${clip(ask.food, 120)}`,
  ];
  if (ask.brand) lines.push(`BRAND: ${clip(ask.brand, 80)}`);

  if (ask.candidates.length === 0) {
    lines.push('CANDIDATES: none');
  } else {
    lines.push('CANDIDATES:');
    // Bounded: a food with forty documented portions would otherwise send
    // forty, and the ones past the first handful are never the answer.
    for (const c of ask.candidates.slice(0, 12)) {
      lines.push(
        `- locator=${c.locator}` +
          ` preparation=${c.preparation ?? ''}` +
          ` portion=${clip(c.portion, 40)} grams=${c.grams}`,
      );
    }
  }
  return lines.join('\n');
}

/// The reply, narrowed. Judging it is the client's job: see
/// `AiMeasureValidator`, which checks the candidate against what was actually
/// sent and ignores any citation entirely.
// deno-lint-ignore no-explicit-any
export function shapeMeasure(input: any): Record<string, unknown> {
  const out: Record<string, unknown> = {};

  if (input?.insufficient === true) {
    out.insufficient = true;
    const note = text(input?.note);
    if (note) out.note = note;
    return out;
  }

  const locator = text(input?.candidate_locator);
  if (locator) {
    out.candidate_locator = locator;
    const prep = text(input?.candidate_preparation);
    if (prep) out.candidate_preparation = prep;
  } else {
    // `Number(null)` is 0, not NaN, so a null weight sailed through this as a
    // perfectly finite zero. The client would have refused it — a
    // non-positive weight is `unusableGrams` there — but it had no business
    // travelling at all, and the next reader of this field might be less
    // careful than that one.
    const raw = input?.estimate_grams;
    const grams = typeof raw === 'number' ? raw : Number.NaN;
    // Not defaulted to anything. An unreadable number is no answer, and the
    // client refuses an absent one rather than inventing a zero.
    if (Number.isFinite(grams)) out.estimate_grams = grams;
  }

  const assumptions: string[] = Array.isArray(input?.assumptions)
    ? input.assumptions
      .map((a: unknown) => text(a))
      .filter((a: string | null): a is string => a !== null)
      .slice(0, 3)
    : [];
  if (assumptions.length > 0) out.assumptions = assumptions;

  return out;
}

function clip(value: string, max: number): string {
  const s = `${value ?? ''}`.trim();
  return s.length <= max ? s : `${s.slice(0, max - 1)}…`;
}

function text(value: unknown): string | null {
  const s = `${value ?? ''}`.trim();
  return s.length === 0 ? null : s.length <= 200 ? s : `${s.slice(0, 199)}…`;
}
