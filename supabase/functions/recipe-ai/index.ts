import {
  labelPhotoRoles,
  type LabelRequestIntent,
  labelRequestIntent,
} from './label_photo_roles.ts';
import { gateNutrition } from './label_nutrition_gate.ts';
// Recipe import, generation, and label reading, behind the server
// (spec §5.3, §5.4, §5.5).
//
// One function for recipes because §5.4 asks for it: generation "runs through
// the same Edge Function → Claude API path as import". They differ only in what
// goes in — images or a URL for extraction, a conversation for generation —
// and both come back as the same recipe shape, so one adapter and one review
// screen serve both.
//
// A recipe's sketch icon is a fourth mode, and the one that yields first: it
// is decorative, so it stops spending at a much lower share of the month's
// budget than the modes somebody is waiting on (ICON_CEILING_FRACTION).
//
// Reading a nutrition label is a third mode here rather than a second function
// for a plainer reason: it is the same key, the same model, the same image
// plumbing and the same size caps, and splitting it would mean maintaining two
// of each. The name is now a slight misnomer — renaming a deployed function is
// a migration for a cosmetic gain, so it keeps it.
//
// Reading a pack size off a package is a sixth mode on the same reasoning, and
// is deliberately *not* folded into the label mode: the net contents and the
// Nutrition Facts panel are usually on different faces of the box, so one mode
// answering both would be a mode guessing at one of them (spec §5.7).
//
// The key is the reason this exists at all. ANTHROPIC_API_KEY in the client is
// a key anyone can pull out of the app bundle and spend (CLAUDE.md §8.1).
//
// verify_jwt is on (the default), and it is not on its own enough to say a
// signed-in Hearth user is spending this project's quota: the gateway also
// accepts an API-key-only request without a user token; that public key
// ships in the app bundle. So the route asks the database who is calling before it does
// anything else — `requireHousehold` resolves `current_household_id` with the
// caller's own token, and a resolved household is the only accepted proof.
// Nothing here decodes a JWT.

import {
  BilledFailure,
  Budget,
  ceilingUsd,
  maxOutputTokens,
  type Ticket,
} from './budget.ts';
import { fetchGuarded, UrlRefused } from './url_guard.ts';
import { shapePackageFields } from './label_package_fields.ts';
import { shapeWalmartLink } from './walmart_link.ts';
import {
  allowedWalmartSources, WALMART_FIELDS, WALMART_PROMPT, WALMART_TOOL, walmartContent,
} from './walmart_mode.ts';
import {
  type MeasureAsk,
  MEASURE_PROMPT,
  MEASURE_TOOL,
  measureContent,
  shapeMeasure,
} from './measure_mode.ts';
import { requireHousehold } from './caller_auth.ts';

const ANTHROPIC = 'https://api.anthropic.com/v1/messages';
const ANTHROPIC_VERSION = '2023-06-01';

/// Structured extraction rather than deep reasoning, and the cheaper tier by a
/// wide margin. One constant to change if the parse quality disappoints.
const MODEL = 'claude-sonnet-5';

/// Caps live here rather than only in the client. A client-side limit protects
/// nobody once the endpoint exists — anyone with a session can call it.
const MAX_IMAGES = 10;
const MAX_IMAGE_BYTES = 5 * 1024 * 1024;
// Ten images rather than three, because a MacrosFirst recipe can run to that
// many screens. Sized against Anthropic's 32 MB request body rather than
// against ten times the per-image cap: base64 inflates by a third, so 18 MB of
// pictures arrives as about 24 MB of request, which leaves room. Ten
// downscaled screenshots come to a small fraction of it.
const MAX_TOTAL_BYTES = 18 * 1024 * 1024;
const MAX_MESSAGES = 40;
const MAX_URL_BYTES = 2 * 1024 * 1024;

/// What a stored icon may weigh, mirroring `SketchIcon.maxMarkupLength` in
/// the app and the check constraint on `recipes.icon_svg`. Three copies of
/// one number, because the client is public and the database is the only one
/// of the three that cannot be talked round.
const MAX_ICON_LENGTH = 4096;

/// The one shape both modes return, and the only thing the app parses.
///
/// Sections carry ingredients and directions as *text*, not as parsed rows:
/// Hearth already has parsers for both, they are already shown back to the user
/// before saving, and asking the model to also do the parsing would add a way
/// for it to be wrong that nothing downstream would catch.
const RECIPE_TOOL = {
  name: 'recipe',
  description: 'Return the recipe in Hearth\'s format.',
  input_schema: {
    type: 'object',
    properties: {
      title: { type: 'string' },
      servings: {
        type: 'number',
        description: 'Yield as a number of servings. Omit if not stated.',
      },
      prep_minutes: { type: 'number' },
      cook_minutes: { type: 'number' },
      cuisine: { type: 'string' },
      tags: { type: 'array', items: { type: 'string' } },
      sections: {
        type: 'array',
        description:
          'One section for a simple recipe. Use several only when the source ' +
          'itself groups them (a sauce, a marinade, a topping).',
        items: {
          type: 'object',
          properties: {
            name: {
              type: 'string',
              description: 'Empty for the main section.',
            },
            ingredients_text: {
              type: 'string',
              description:
                'One ingredient per line, as written. Every ingredient a ' +
                "step in THIS section uses belongs here, even if the source " +
                'printed it under another heading.',
            },
            directions_text: {
              type: 'string',
              description:
                'One step per line, without step numbers, in the order they ' +
                'are performed. A step belongs to the section whose ' +
                'ingredients it uses.',
            },
          },
          required: ['ingredients_text', 'directions_text'],
        },
      },
      uncertain: {
        type: 'array',
        description:
          'Anything you could not read confidently — an ambiguous quantity, ' +
          'a cut-off line, a guessed yield. Name the field and say what to ' +
          'check. Empty when the source was clear.',
        items: {
          type: 'object',
          properties: {
            field: { type: 'string' },
            note: { type: 'string' },
          },
          required: ['field', 'note'],
        },
      },
      reply: {
        type: 'string',
        description:
          'Generation only: what to say back in the chat, one or two ' +
          'sentences. Omit when extracting.',
      },
      estimates: {
        type: 'array',
        description:
          'Generation only, and a LAST RESORT. For each ingredient line, ' +
          'your rough estimate of what that line contributes AS WRITTEN. ' +
          'The app looks every ingredient up in real nutrition databases and ' +
          'uses these only for the ones it cannot find, labelled as ' +
          'estimates. Omit entirely when extracting.',
        items: {
          type: 'object',
          properties: {
            ingredient: {
              type: 'string',
              description: 'The ingredient line, exactly as you wrote it.',
            },
            kcal: { type: 'number' },
            protein_g: { type: 'number' },
            carb_g: { type: 'number' },
            fat_g: { type: 'number' },
          },
          required: ['ingredient', 'kcal'],
        },
      },
    },
    required: ['title', 'sections'],
  },
} as const;

const EXTRACT_PROMPT = `You extract recipes from images and web pages into a
structured format.

Transcribe what is actually there. Do not improve the recipe, round quantities,
convert units, or add steps the source does not contain — the user is migrating
their own library and expects to recognise it.

Several images are pages or screens of ONE recipe. Stitch them into a single
recipe rather than returning the first.

Keep each ingredient line as written, including the quantity and any prep note
("3 cloves garlic, minced"). Keep directions as prose, one step per line, with
no numbering.

Sections have to hold together, because the app shows each step beside the
amounts from its own section:

- put a step in the section whose ingredients it uses, and put those
  ingredients in that same section. A step that whisks cornstarch belongs with
  the cornstarch, wherever the source happened to print it;
- order the steps within a section the way they are performed, and order the
  sections the way they are worked through. Marinating the beef comes before
  serving it, whatever order the page listed things in;
- only split into sections where the source really has separate components,
  and never leave a section holding steps from a different part of the recipe.

A line that explains rather than instructs — "this keeps lean beef from going
grainy", "the sauce will thicken as it cools" — is not a step. Attach it to
the end of the step it explains, in the same line, or leave it out. A numbered
instruction the cook cannot do is one more thing to read and nothing to do.

If something is genuinely unreadable or ambiguous — a quantity that could be
1/2 or 12, a line cut off at the edge — transcribe your best reading AND list
it in uncertain. A flagged guess is useful; a confident wrong number is not.`;

const GENERATE_PROMPT = `You write recipes for a household meal-planning app.

Produce a complete, genuinely cookable recipe: real quantities, real times, and
steps someone can follow without prior knowledge of the dish.

Respect the user's food profile absolutely. An allergy is a hard constraint, not
a preference. Dislikes should be avoided unless the user overrides them in the
conversation.

Always fill in reply — it is the only thing the user reads in the chat, and a
recipe that arrives without a word about it looks like a machine answered.

When the user asks for a change, return the whole revised recipe rather than a
diff, and say in reply what you actually changed. That sentence is the whole
value of a refinement: without it they have to diff two recipes by eye.

Do not put calories or macros in the recipe text. The app computes those from
real nutrition databases, and a number written into a step would be believed
without ever being checked.

Do fill in estimates: one entry per ingredient line, for what that line
contributes as written. These are a fallback the app uses only for ingredients
it cannot find in a real database, and it labels them as estimates when it
does. A rough number that is honest about being rough beats a silent zero.`;

/// One serving of one food, as a Nutrition Facts panel states it.
///
/// The unit is an enum rather than free text so the model cannot answer in
/// something the app then silently drops: a serving that vanishes between the
/// photo and the review screen is worse than one that was never offered.
///
/// The list now carries the words that are printed on packets — scoop, bar,
/// patty, package. It used not to, and a tub reading "1 Scoop (30 g)" came
/// back as "1 item", which is the same portion described by a word nobody
/// uses. Every one of these names something you can hold; "serving" and
/// "portion" are still absent, because they name only themselves.
/// The units a label reading may use.
///
/// One list, referenced by the tool schema *and* by the shaper, because they
/// disagreed once and the disagreement was invisible: the model answered
/// "scoop" and the shaper silently threw it away.
const LABEL_UNITS = [
  'g',
  'ml',
  'oz',
  'lb',
  'cup',
  'tbsp',
  'tsp',
  'item',
  'slice',
  'piece',
  'scoop',
  'bar',
  'patty',
  'square',
  'stick',
  'tortilla',
  'package',
  'packet',
  'container',
  'bottle',
  'can',
] as const;

const MENU_TOOL = {
  name: 'read_menu',
  description:
    "Transcribe a restaurant's published nutrition table into rows.",
  input_schema: {
    type: 'object',
    properties: {
      restaurant: {
        type: 'string',
        description:
          "The restaurant's name if the page states it. Omit if it does not.",
      },
      rows: {
        type: 'array',
        description:
          'Every item in the table, in the order the table prints them.',
        items: {
          type: 'object',
          properties: {
            name: { type: 'string', description: 'The item, as printed.' },
            section: {
              type: 'string',
              description:
                'The heading this item sits under — "Proteins", "Salsas", ' +
                '"Toppings". Omit for items above the first heading.',
            },
            portion: {
              type: 'string',
              description:
                'The serving size as a measured amount — "4 oz", "2 fl oz", ' +
                '"30 g", "1 ea" — or a bare count where the sheet portions ' +
                'by the whole item: "1 salad" is "1", "2 tacos" is "2". ' +
                'Give the amount only, without a restatement in brackets. ' +
                'If the table states no portion at all, "1 serving".',
            },
            kcal: { type: 'number' },
            protein_g: { type: 'number' },
            carb_g: { type: 'number' },
            fat_g: { type: 'number' },
            fiber_g: { type: 'number' },
            sodium_mg: { type: 'number' },
            cholesterol_mg: { type: 'number' },
          },
          required: ['name', 'portion', 'kcal'],
        },
      },
      uncertain: {
        type: 'array',
        description:
          'Anything you could not read cleanly, or a column you had to ' +
          'guess the meaning of.',
        items: {
          type: 'object',
          properties: {
            field: { type: 'string' },
            note: { type: 'string' },
          },
          required: ['field', 'note'],
        },
      },
    },
    required: ['rows'],
  },
} as const;

/// Nothing here is required, deliberately. A front-only photo set is a
/// complete, valid reading with no servings in it at all, and a required
/// servings array would make a model that was shown no panel invent one. An
/// empty tool result is a real answer: the client is the thing that decides a
/// reading with nothing usable in it is nothing to save, and it says so in
/// those words rather than storing a fabricated portion.
const LABEL_TOOL = {
  name: 'nutrition_label',
  description: "Return what the food's label states.",
  input_schema: {
    type: 'object',
    properties: {
      ...WALMART_FIELDS,
      name: {
        type: 'string',
        description:
          'What the food is, as the packet names it — "Shredded Sharp ' +
          'Cheddar Cheese". Omit if the panel is photographed alone.',
      },
      brand: { type: 'string', description: 'Omit if not visible.' },
      servings: {
        type: 'array',
        description:
          'One entry per way the label expresses the SAME serving. A line ' +
          'reading "Serving size 1oz (28g/about 1/4 cup)" is three ways of ' +
          'saying one portion: return the ounces and the cups as two ' +
          'entries with identical macros. Do not return the grams as well ' +
          'when an ounce figure is printed for that SAME serving; when only ' +
          'a volume and a gram figure are printed, such as 2/3 cup (85g), ' +
          'return both, because together they are the only statement of how ' +
          'dense the food is. Two entries whose macros are identical are ' +
          'expected here and are never duplicates: never drop one printed ' +
          'measure because another entry already carries the same numbers. ' +
          'A net weight or net contents printed anywhere on the package, in ' +
          'ounces or otherwise, is not a serving and never suppresses a ' +
          "serving's gram figure. When the " +
          'label names a packet unit and a weight — "1 Scoop (30g)", "1 Bar ' +
          '(45g)" — return both, with identical macros: together they are ' +
          'the only statement of what that scoop or bar weighs.',
        items: {
          type: 'object',
          properties: {
            amount: { type: 'number', description: 'How much. 0.25 for 1/4.' },
            unit: {
              type: 'string',
              enum: LABEL_UNITS,
            },
            kcal: { type: 'number' },
            protein_g: { type: 'number' },
            carb_g: { type: 'number' },
            fat_g: { type: 'number' },
            // A US panel is required by law to print all three, so they are
            // almost always there to be read (spec §5.6). Omit rather than
            // guess: absent means "the label did not say", and a zero here
            // would be Hearth asserting a fact the label never stated.
            fiber_g: {
              type: 'number',
              description: 'Dietary fiber in grams. Omit if not printed.',
            },
            sodium_mg: {
              type: 'number',
              description: 'Sodium in milligrams. Omit if not printed.',
            },
            cholesterol_mg: {
              type: 'number',
              description: 'Cholesterol in milligrams. Omit if not printed.',
            },
          },
          required: ['amount', 'unit', 'kcal'],
        },
      },
      package_amount: {
        type: 'number',
        description:
          'The net contents printed on the package, in this photo set, if ' +
          'visible. Omit if not shown, or if the photos give no single ' +
          'package amount to read.',
      },
      package_unit: {
        type: 'string',
        enum: [
          'g',
          'kg',
          'oz',
          'lb',
          'ml',
          'l',
          'fl_oz',
          'cup',
          'pint',
          'quart',
          'gallon',
          'item',
        ],
        description:
          'The unit package_amount is printed in. Omit together with ' +
          'package_amount when neither is shown.',
      },
      servings_per_container: {
        type: 'number',
        description:
          'The number of the servings above that make up the whole ' +
          'package, as printed near the words servings per container. ' +
          'Omit if not printed.',
      },
      servings_approximate: {
        type: 'boolean',
        description:
          'True when the label itself calls the servings-per-container ' +
          'figure approximate, such as about 2 servings per container. ' +
          'False otherwise, including when servings_per_container is ' +
          'omitted.',
      },
      package_basis: {
        type: 'string',
        enum: ['as_packaged', 'prepared', 'drained', 'unknown'],
        description:
          'What the Nutrition Facts panel describes: as_packaged for an ' +
          'ordinary panel describing the food as sold, prepared when the ' +
          'panel visibly says the food is as prepared, drained when it ' +
          'visibly says drained, and unknown when the panel is missing, unreadable, or its preparation is ambiguous.',
      },
      field_sources: {
        type: 'object',
        description: 'Which photograph supplied each transcribed fact. Use unknown when unclear; roles are hints, not proof.',
        properties: {
          package_amount: { type: 'string', enum: ['nutrition', 'package', 'both', 'unknown'] },
          servings_per_container: { type: 'string', enum: ['nutrition', 'package', 'both', 'unknown'] },
          servings: { type: 'string', enum: ['nutrition', 'package', 'both', 'unknown'] },
        },
      },
      uncertain: {
        type: 'array',
        description: 'Anything blurred, cut off, or ambiguous.',
        items: {
          type: 'object',
          properties: {
            field: { type: 'string' },
            note: { type: 'string' },
          },
          required: ['field', 'note'],
        },
      },
    },
  },
} as const;

/// The units a pack size may be stated in.
///
/// Narrower than [LABEL_UNITS] and deliberately so. Net contents are printed
/// as a weight, a volume or a count — never as a scoop or a patty — and a
/// pack size the shopping list cannot compare against what a recipe asked for
/// is one the list quietly ignores. Anything outside this list is dropped
/// rather than reinterpreted.
const PACK_UNITS = [
  'g',
  'kg',
  'oz',
  'lb',
  'ml',
  'l',
  'fl_oz',
  'cup',
  'pint',
  'quart',
  'gallon',
  'item',
] as const;

/// What one packet holds (spec §5.7).
///
/// Nothing is required. Every other tool here has at least one required field,
/// and this one must not: a model told it has to answer will answer, and a
/// pack size that was invented rather than read does not fail loudly — it
/// silently buys the wrong amount at the shop. An empty answer with a note in
/// `uncertain` is the useful one.
const PACK_TOOL = {
  name: 'pack_size',
  description: 'Return the net contents printed on the package.',
  input_schema: {
    type: 'object',
    properties: {
      amount: {
        type: 'number',
        description:
          'The number printed as the net contents. 24 for "NET WT 24 OZ ' +
          '(680g)". Omit if the package does not state one.',
      },
      unit: {
        type: 'string',
        enum: PACK_UNITS,
        description: 'The unit that number is printed in.',
      },
      name: {
        type: 'string',
        description: 'What the packet calls itself. Omit if not visible.',
      },
      brand: { type: 'string', description: 'Omit if not visible.' },
      uncertain: {
        type: 'array',
        description:
          'Anything blurred, cut off, or ambiguous — including the case ' +
          'where no net contents are printed anywhere in the photo.',
        items: {
          type: 'object',
          properties: {
            field: { type: 'string' },
            note: { type: 'string' },
          },
          required: ['field', 'note'],
        },
      },
    },
  },
} as const;

const PACK_PROMPT = `You read the net contents off food packaging.

This is the figure that says how much is in the whole packet — "NET WT 24 OZ",
"1.5 L", "12 ct" — not a serving size, not a nutrition panel figure, and not
"servings per container". A jar of sauce holds 24 ounces however many servings
the panel divides it into.

Where both an imperial and a metric figure are printed for the same contents,
return the one printed first and larger: that is the one the shop's shelf and
the shopper's eye use, and a pack size that reads back in the packet's own
words is the whole point of this.

A multipack — "6 x 250 ml" — has no single pack size this app can use. Omit
the amount and say so in uncertain rather than returning the 250 or the 1500.

If the photo does not show the net contents at all, or the figure is blurred
or cut off, omit amount and unit and say so in uncertain. That is a useful
answer. A number you worked out from a serving size and a servings-per-
container count is not: it does not fail loudly, it quietly buys the wrong
amount, and it will read as confidently as a correct one on the review screen.`;

/// Editing a shopping list by asking (spec §5.7).
///
/// Operations rather than a rewritten list, deliberately. A model handed the
/// whole list back would be free to drop a line by forgetting it, and a
/// shopping list that quietly loses an item is worse than one that refuses an
/// instruction: a refusal is discovered in the app, a loss in the shop.
const SHOPPING_TOOL = {
  name: 'edit_shopping_list',
  description: 'Return the changes to make to the shopping list.',
  input_schema: {
    type: 'object',
    properties: {
      operations: {
        type: 'array',
        description: 'The changes, in the order they should be applied.',
        items: {
          type: 'object',
          properties: {
            op: {
              type: 'string',
              enum: [
                'add',
                'remove',
                'set_amount',
                'set_on_hand',
                'check',
                'uncheck',
              ],
            },
            name: {
              type: 'string',
              description:
                'Which item. Use the wording from the list when the item is ' +
                'already on it, so it can be found again.',
            },
            amount: { type: 'number' },
            unit: { type: 'string', enum: LABEL_UNITS },
            store_tag: { type: 'string' },
          },
          required: ['op', 'name'],
        },
      },
      reply: {
        type: 'string',
        description:
          'One sentence saying what you changed. This is the only thing the ' +
          'user reads, and it is what saves them checking the list line by ' +
          'line afterwards.',
      },
    },
    required: ['operations', 'reply'],
  },
} as const;

const SHOPPING_PROMPT = `You edit a household's shopping list on request.

Return operations, never a rewritten list. Change only what was asked for:
everything else on that list is somebody's decision — a quantity they rounded
up to a whole packet, an item they ticked because it is already in the
cupboard — and none of it is yours to tidy.

"I already have some" is set_on_hand, not check. Checking says there is
nothing left to buy; on-hand says how much of it is already in. Getting that
wrong sends somebody home without the other half.

Use the list's own wording for an item that is already on it. Add only what
was actually asked for — no helpful extras, no staples the list "should"
have.

Always fill in reply, in one sentence, saying what you changed. It is the only
thing the user reads, and without it they have to check the list line by line
to find out what happened.`;

const MENU_PROMPT = `You transcribe a restaurant's published nutrition table.

Read it as a table. These pages are wide grids with a dozen columns, and the
one mistake that matters is taking a number from the wrong column or the wrong
row — a value that belongs to the item above reads perfectly and is wrong
forever. Work across each row and check the column headings as you go.

The columns you want are the item, its serving size, calories, protein, total
carbohydrate, total fat, dietary fiber, sodium and cholesterol. Ignore
calories-from-fat, saturated and trans fat, sugars, vitamins and allergens.

Transcribe. Never compute: do not derive calories from macros, do not scale a
column, do not convert units the table does not itself give.

Sections are the headings the sheet prints — "Proteins", "Salsas", "Craft Your
Own". Carry each one down to the rows beneath it, so the menu keeps the shape
the restaurant gave it.

Serving sizes: the amount the table prints, as an amount. "4 oz", "2 fl oz",
"30 g", "1 ea". Where the sheet portions by the whole item — "1 salad", "2
tacos" — give the bare count, "1" or "2"; the name already says what it is.
Give the amount once: "4 oz (113 g)" is "4 oz". If the table states no portion
at all, use "1 serving" rather than inventing a weight.

Calories, protein, carbohydrate and fat are always required. Where one of the
four is printed as "< 1", give 0.

Fiber, sodium and cholesterol are different: omit one the table does not print
rather than writing 0 — a column that is not there is unknown, and zero is a
claim. "< 1" in those three is also unknown; omit it.

Some rows are modifications rather than things you order — "make any sandwich
a lettuce wrap", "no cheese" — and a sheet prints those as deductions, with
minus signs. Transcribe them exactly as printed, minus signs and all. Do not
skip them and do not turn them positive: the app records a deduction as a
deduction, and a sign dropped here becomes 180 calories added to a meal
instead of taken off it. A row can be mixed — fiber up while everything else
goes down — so copy each column's own sign.

Skip drinks and kids' menus.

If a digit is unclear, a row is cut off, or two rows have run together,
transcribe your best reading AND list it in uncertain. A flagged guess is
useful; a confident wrong number corrupts every day it is logged into.`;

const LABEL_PROMPT = WALMART_PROMPT + '\n\n' + `You read Nutrition Facts panels off packaging.

Transcribe the printed numbers. Never compute: do not scale a per-100 g column
to a serving, do not infer fat from calories, do not convert between units the
label does not itself give. A number the user can find on their own packet is
checkable; one you worked out is not.

The serving line is the important part, and US labels usually state one portion
several ways: "Serving size 1oz (28g/about 1/4 cup)". Return each measurable
way as its own serving with the SAME macros — the weight and the volume of one
portion together are the only statement of how dense the food is, and it is
what lets the app use this food in a recipe that measures in cups. A serving
printed as \"2/3 cup (85g)\" is TWO entries with identical macros: return the cup
AND the gram figure. Only suppress the gram figure when an ounce figure is
printed for that same serving on the serving line itself, and then return the
ounce and the other measures. A net weight or net contents in ounces --- on the
front of the package, on its side, or beside the panel --- is not an ounce
serving, and it NEVER suppresses a serving's gram figure.

Identical macros across those entries are correct and expected. Never drop,
merge or deduplicate a printed measure because another entry already carries
the same numbers: the entries differ in unit, and the unit is the fact being
recorded. A cup entry and a gram entry for one serving are one portion
described twice, which is exactly what the app needs.

A panel printing "1/2 cup (125g)", 70 calories, 3g protein, 12g total
carbohydrate, 1g total fat, 2g dietary fiber, 40mg sodium, 5mg cholesterol,
and "about 4 servings per container", on a package marked NET WT 16 OZ, comes
back as:

{"servings":[{"amount":0.5,"unit":"cup","kcal":70,"protein_g":3,
"carb_g":12,"fat_g":1,"fiber_g":2,"sodium_mg":40,"cholesterol_mg":5},
{"amount":125,"unit":"g","kcal":70,"protein_g":3,"carb_g":12,"fat_g":1,
"fiber_g":2,"sodium_mg":40,"cholesterol_mg":5}],"package_amount":16,
"package_unit":"oz","servings_per_container":4,
"servings_approximate":true}

Those figures show the SHAPE of an answer. They are not defaults, not a
template of values, and not a fallback for anything you cannot read. Every
number you return is transcribed from the photographs in front of you.

The Nutrition Facts panel governs. Ignore nutrition in a sidebar, a product
summary, a search result or a thumbnail; where one of those disagrees with the
panel, the panel is right. Never return a 100 g row the panel does not print.

Also read the package as a whole, when it is shown: the net contents printed
on the front or the panel, and the servings-per-container figure — how many
of the servings above make up the whole package. These belong in
package_amount, package_unit and servings_per_container, never folded into a
serving's own macros.

If the label itself calls the servings-per-container figure approximate, such
as about 2 servings per container, set servings_approximate and keep the
number as printed; do not round it to a whole count. Read the qualifier
literally: "about 3.5 servings per container" is servings_per_container 3.5
with servings_approximate true. About is not the only qualifier --- so are
approximately, approx., roughly, and any similar hedge printed beside the
figure; treat all of them the same way. Only a figure printed with no
qualifier at all is exact. If the words are cut off, or too blurred to tell
whether a qualifier is printed, say so in uncertain rather than claiming an
exact count.

Say what the panel's numbers describe: package_basis is as_packaged for an
ordinary Nutrition Facts panel describing the food as sold, prepared when the
panel visibly says the food is as prepared, drained when it visibly says
drained, and unknown when the panel is missing, unreadable, or its preparation is ambiguous.

The photos may show only the front of the package, with no Nutrition Facts
panel visible at all. That is a valid photo set: return an empty servings
array along with whatever of name, brand, package_amount, package_unit and
servings_per_container the front actually shows. Never compute macros or a
serving count from a package amount, and never invent a package amount to go
with a panel that does not show one — omit it and say so in uncertain
instead. If the photos plainly show different products, or different sizes of
the same product, say so in uncertain rather than treating them as one packet.

Return at most the servings the label states: that rules out a portion the
label never printed, such as an invented 100 g row. It does not mean
collapsing the alternate measures of one printed serving into a single entry.
Every measure printed on the serving line is stated by the label, so every one
of them is returned --- with the one exception already given above: where an
ounce figure is printed for that same serving, that serving's gram figure is
not returned, and the ounce and the other measures are.

If a digit is blurred, a line is cut off, or a figure could be read two ways,
transcribe your best reading AND list it in uncertain. A flagged guess is
useful; a confident wrong number is not.`;

/// A small line drawing of a dish (spec §5.2, §6.1).
///
/// One string, because the app is the thing that decides whether the markup
/// is safe to draw and it does that with its own whitelist. A richer schema
/// here would look like validation without being any.
const ICON_TOOL = {
  name: 'sketch_icon',
  description: 'Return a small hand-drawn icon of the dish, as SVG markup.',
  input_schema: {
    type: 'object',
    properties: {
      svg: {
        type: 'string',
        description: 'The complete <svg> element and nothing else.',
      },
    },
    required: ['svg'],
  },
} as const;

const ICON_PROMPT = `You draw tiny hand-sketched icons of dishes for a warm,
rustic recipe app.

Given a recipe's title, return ONE SVG element: a simple line drawing of the
dish as somebody would doodle it in a notebook margin. Pumpkin muffins get
muffins. Chicken noodle soup gets a bowl with a spoon. Draw the food, not a
scene and not a plate of abstract shapes.

It is rendered at about 24 by 24 points on a page of recipe titles, so
simplify hard: five to fifteen strokes, generous curves, nothing that relies
on detail smaller than a pixel at that size.

Exactly these rules, because the app refuses anything else outright and a
refused drawing means the recipe simply has none:

- one root <svg viewBox="0 0 24 24" fill="none" stroke="currentColor"
  stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">;
- inside it only <g>, <path>, <circle>, <ellipse>, <line>, <polyline>,
  <polygon> and <rect>, with only geometry, stroke and fill attributes;
- no colours worth naming — the app paints the whole drawing in one theme
  colour, so anything you write is discarded. Use fill="none" and let the
  strokes carry it;
- no <text>, no <image>, no <use>, no <style>, no href of any kind, no
  gradients, no filters, no comments, no XML declaration;
- under ${MAX_ICON_LENGTH} characters in total, which is far more than a
  sketch this simple needs.

Return the markup alone. No prose around it, no markdown fence.`;

interface Uncertain {
  field: string;
  note: string;
}

Deno.serve(async (request: Request): Promise<Response> => {
  if (request.method !== 'POST') {
    return json({ error: 'POST only' }, 405);
  }

  // Ahead of everything a caller could spend or steer: the key is not read,
  // the body is not parsed and no reservation is taken until the database has
  // vouched for whoever sent this.
  const refusal = await requireHousehold(request);
  if (refusal) return refusal;

  const key = Deno.env.get('ANTHROPIC_API_KEY');
  if (!key) {
    // Configuration, not a failed import — say so plainly rather than
    // returning an empty recipe the client would read as "nothing found".
    return json({ error: 'ANTHROPIC_API_KEY is not set on this project' }, 500);
  }

  let body: {
    mode?: string;
    measure?: MeasureAsk;
    images?: string[];
    image_roles?: unknown;
    url?: string;
    text?: string;
    notes?: string;
    recipe?: string;
    list?: string;
    title?: string;
    messages?: { role?: string; text?: string }[];
    profile?: Record<string, unknown>;
  };
  try {
    body = await request.json();
  } catch {
    return json({ error: 'expected a JSON body' }, 400);
  }

  const mode = (body.mode ?? '').trim();
  if (
    mode !== 'extract' && mode !== 'generate' && mode !== 'label' &&
    mode !== 'pack' && mode !== 'shopping' && mode !== 'menu' &&
    mode !== 'icon' && mode !== 'walmart' && mode !== 'measure'
  ) {
    return json(
      {
        error:
          'mode must be extract, generate, label, pack, shopping, menu, icon, walmart or measure',
      },
      400,
    );
  }

  const budget = new Budget(callRpc, ceilingUsd(Deno.env.get));
  // Reserved before the call, not merely counted after it: refusing to spend
  // is the whole point, and a check that runs afterwards has already spent it
  // (spec §3, §8.1). The reservation is what a second request arriving in the
  // same second can see — a read on its own is a fact about the past.
  const decision = await budget.reserve(mode);
  if (!decision.allowed) {
    return json(
      { error: decision.error, usage: decision.report },
      decision.status,
    );
  }
  const ticket: Ticket = decision.ticket;

  try {
    const content = mode === 'measure'
      ? measureContent(body.measure ?? { line: '', quantity: '', food: '', candidates: [] })
      : mode === 'walmart'
      ? walmartContent(body.images, imageBlocks)
      : mode === 'icon'
      ? iconContent((body.title ?? '').trim())
      : mode === 'shopping'
      ? shoppingContent(body.messages ?? [], (body.list ?? '').trim())
      : mode === 'menu'
      ? menuContent(body.images ?? [])
      : mode === 'label'
      ? labelContent(body.images ?? [], body.image_roles)
      : mode === 'pack'
      ? packContent(body.images ?? [])
      : mode === 'extract'
      ? await extractContent(
        body.images ?? [],
        (body.url ?? '').trim(),
        (body.text ?? '').trim(),
        (body.notes ?? '').trim(),
      )
      : generateContent(
        body.messages ?? [],
        body.profile ?? {},
        (body.recipe ?? '').trim(),
      );

    const system = mode === 'measure'
      ? MEASURE_PROMPT
      : mode === 'walmart'
      ? WALMART_PROMPT
      : mode === 'icon'
      ? ICON_PROMPT
      : mode === 'shopping'
      ? SHOPPING_PROMPT
      : mode === 'menu'
      ? MENU_PROMPT
      : mode === 'label'
      ? LABEL_PROMPT
      : mode === 'pack'
      ? PACK_PROMPT
      : mode === 'extract'
      ? EXTRACT_PROMPT
      : GENERATE_PROMPT;
    const tool = mode === 'measure'
      ? MEASURE_TOOL
      : mode === 'walmart'
      ? WALMART_TOOL
      : mode === 'icon'
      ? ICON_TOOL
      : mode === 'shopping'
      ? SHOPPING_TOOL
      : mode === 'menu'
      ? MENU_TOOL
      : mode === 'label'
      ? LABEL_TOOL
      : mode === 'pack'
      ? PACK_TOOL
      : RECIPE_TOOL;

    // The output cap lives in budget.ts, beside the reservation computed from
    // it: two copies of this number would drift, and the one that drifted
    // would be the one holding the ceiling up.
    const answer = await ask(
      system,
      content,
      key,
      tool,
      maxOutputTokens(mode),
    );
    // Settled with what it actually cost, which also gives the reservation
    // back — the estimate was deliberately the pessimistic one.
    const usage = await budget.settle(ticket, answer.usage);

    // Partial output cannot establish that there was only one visible link.
    const walmartInput = answer.truncated
      ? { ...answer.input, walmart_unreadable: true }
      : answer.input;
    const shaped = mode === 'measure'
      ? shapeMeasure(answer.input)
      : mode === 'walmart'
      ? { walmart_link: shapeWalmartLink(walmartInput, ['screenshot']) }
      : mode === 'icon'
      ? shapeIcon(answer.input)
      : mode === 'shopping'
      ? shapeShopping(answer.input)
      : mode === 'menu'
      ? shapeMenu(answer.input, answer.truncated)
      : mode === 'label'
      ? {
        ...shapeLabel(
          answer.input,
          labelRequestIntent(body.image_roles, body.images?.length ?? 0),
        ),
        walmart_link: shapeWalmartLink(
          walmartInput,
          allowedWalmartSources(body.image_roles, body.images?.length ?? 0),
        ),
      }
      : mode === 'pack'
      ? shapePack(answer.input)
      : shape(answer.input);
    return json({ ...shaped, usage });
  } catch (error) {
    // A 200 from Anthropic is billed whether or not anything readable came
    // back out of it, so a `BilledFailure` is settled like a success; a photo
    // that was too large or a link that was refused never reached the model,
    // and its reservation goes straight back.
    await budget.settleOrRelease(ticket, error);
    // `${error}` on an Error stringifies as "Error: bad request: …", so the
    // prefix check never matched: every malformed request came back 502 with
    // "Error: bad request:" showing through to the user. A 502 is retryable
    // and "you sent no photo" is not, so the app offered a retry that could
    // only fail the same way.
    const message = error instanceof Error ? error.message : `${error}`;
    // A refused link is the client's to fix and already reads as a sentence,
    // so it goes back as one rather than through the prefix dance below. A
    // 502 would offer a retry that can only fail the same way, and would put
    // "Error: UrlRefused" in front of somebody who pasted a link.
    if (error instanceof UrlRefused) return json({ error: message }, 400);
    // A bad request from the client is a 400 it can act on; anything else is
    // upstream, and the app offers a retry rather than losing the input.
    const status = message.startsWith('bad request:') ? 400 : 502;
    return json({ error: message.replace(/^bad request: /, '') }, status);
  }
});

/// Images and/or a page, as Claude content blocks.
async function extractContent(
  images: string[],
  url: string,
  text: string,
  notes: string,
): Promise<unknown[]> {
  if (images.length === 0 && !url && !text) {
    throw new Error('bad request: give images, a url, or some text');
  }

  const content: unknown[] = imageBlocks(images);

  if (url) {
    content.push({ type: 'text', text: await fetchPage(url) });
  }

  // Shared straight from a message. An Instagram creator who answers
  // "recipe" with a DM sends the whole thing as words, and those words need
  // no fetching and no photograph of themselves.
  if (text) {
    content.push({ type: 'text', text: text.slice(0, MAX_URL_BYTES) });
  }

  // What the reader could not know from the page alone: which end of a range
  // to take, that the yield on the page is wrong, that half the screenshot is
  // an advert. Kept separate from the recipe content above and labelled as
  // instructions, so the model does not read them as part of the recipe.
  if (notes) {
    content.push({
      type: 'text',
      text: `Instructions from the user about this source, which override ` +
        `what the source appears to say:\n${notes.slice(0, 4000)}`,
    });
  }

  content.push({
    type: 'text',
    text: images.length > 1
      ? 'These images are one recipe. Extract it.'
      : 'Extract the recipe.',
  });

  return content;
}

/// A nutrition guide, as Claude content blocks.
///
/// Several images are pages of one guide, not several menus — a restaurant's
/// sheet runs to six pages and its section headings carry across them.
function menuContent(images: string[]): unknown[] {
  if (images.length === 0) {
    throw new Error('bad request: give a picture of the menu');
  }

  return [
    ...imageBlocks(images),
    {
      type: 'text',
      text: images.length > 1
        ? 'These are pages of one restaurant\'s nutrition guide. Transcribe ' +
          'every item, in order, keeping the section headings.'
        : 'Transcribe every item on this page, keeping the section headings.',
    },
  ];
}

/// A label, as Claude content blocks.
///
/// Several images are the same packet from more than one angle — a panel is
/// often easier to read in two shots than one — so they are stitched into a
/// single reading rather than treated as several foods.
function labelContent(images: string[], roles?: unknown): unknown[] {
  if (images.length === 0) {
    throw new Error('bad request: give a photo of the label');
  }

  const intent = labelRequestIntent(roles, images.length);
  return [
    ...imageBlocks(images),
    {
      type: 'text',
      text: (images.length > 1
          ? 'These are photos of one packet. Read its label.'
          : 'Read this label.') +
        labelPhotoRoles(roles, images.length) +
        (intent.package && !intent.nutrition
          ? ' No Nutrition Facts panel was photographed. Return an empty ' +
            'servings array and read only the package facts. Do not supply ' +
            'nutrition from memory, from a product thumbnail, from a ' +
            'sidebar, or from a product summary.'
          : ''),
    },
  ];
}

/// A package, as Claude content blocks.
///
/// Several images are the same packet from more than one angle, the same as a
/// label — and here it earns its keep more often, because the net contents and
/// the front of the box are frequently on different faces.
function packContent(images: string[]): unknown[] {
  if (images.length === 0) {
    throw new Error('bad request: give a photo of the package');
  }

  return [
    ...imageBlocks(images),
    {
      type: 'text',
      text: images.length > 1
        ? 'These are photos of one packet. What are its net contents?'
        : 'What are this packet\'s net contents?',
    },
  ];
}

/// Images as content blocks, size-capped.
///
/// The caps live here rather than only in the client because a client-side
/// limit protects nobody once the endpoint exists — anyone with a session can
/// call it (CLAUDE.md §8.1).
function imageBlocks(images: string[]): unknown[] {
  if (images.length > MAX_IMAGES) {
    throw new Error(`bad request: at most ${MAX_IMAGES} images`);
  }

  const blocks: unknown[] = [];
  let total = 0;

  for (const raw of images) {
    const data = stripDataUrl(raw);
    // base64 is 4 characters per 3 bytes; close enough to hold a line on size
    // without decoding the whole thing to measure it.
    const padding = data.endsWith('==') ? 2 : data.endsWith('=') ? 1 : 0;
    const bytes = Math.floor((data.length * 3) / 4) - padding;
    total += bytes;
    if (bytes > MAX_IMAGE_BYTES) {
      throw new Error('bad request: an image is too large');
    }
    if (total > MAX_TOTAL_BYTES) {
      throw new Error('bad request: those images are too large together');
    }

    blocks.push({
      type: 'image',
      source: { type: 'base64', media_type: mediaTypeOf(raw), data },
    });
  }

  return blocks;
}

/// The conversation so far, plus the profile as standing context.
function generateContent(
  messages: { role?: string; text?: string }[],
  profile: Record<string, unknown>,
  recipe: string,
): unknown[] {
  const turns = messages
    .filter((m) => (m.text ?? '').trim().length > 0)
    .slice(-MAX_MESSAGES);

  if (turns.length === 0) {
    throw new Error('bad request: nothing to generate from');
  }


  const content: unknown[] = [];
  if (Object.keys(profile).length > 0) {
    content.push({
      type: 'text',
      text: `The user's food profile:\n${JSON.stringify(profile, null, 2)}`,
    });
  }

  // Revising something that already exists rather than writing from nothing.
  // Its own block rather than smuggled into a user turn, so the prompt has
  // something to point at — and so what arrives is the recipe as it stands on
  // screen, hand edits included, not as it was first imported.
  if (recipe) {
    content.push({
      type: 'text',
      text: 'The recipe as it currently stands, which the user is asking you ' +
        `to revise. Return the whole thing back, changed only where they ` +
        `asked:\n\n${recipe.slice(0, 20000)}`,
    });
  }

  // Flattened into one turn rather than a multi-turn exchange: the tool is
  // forced on every call, so the assistant's side of the conversation is a
  // tool result rather than prose, and replaying that adds nothing the reply
  // text does not already carry.
  content.push({
    type: 'text',
    text: turns
      .map((m) => `${m.role === 'assistant' ? 'You' : 'User'}: ${m.text}`)
      .join('\n\n'),
  });

  return content;
}

/// The list as it stands, plus what was asked of it.
function shoppingContent(
  messages: { role?: string; text?: string }[],
  list: string,
): unknown[] {
  const turns = messages
    .filter((m) => (m.text ?? '').trim().length > 0)
    .slice(-MAX_MESSAGES);

  if (turns.length === 0) {
    throw new Error('bad request: nothing to do');
  }

  return [
    {
      type: 'text',
      text: list
        ? `The shopping list as it stands:\n\n${list.slice(0, 20000)}`
        : 'The shopping list is currently empty.',
    },
    {
      type: 'text',
      text: turns
        .map((m) => `${m.role === 'assistant' ? 'You' : 'User'}: ${m.text}`)
        .join('\n\n'),
    },
  ];
}

/// A dish's name, as the one thing the drawing is of.
///
/// The title and nothing else, deliberately. The app redraws an icon when the
/// title changes materially and at no other time, so feeding the model the
/// ingredients or the notes would make the picture depend on things that
/// never trigger a redraw — and the icon would quietly stop matching the
/// recipe it sits beside.
function iconContent(title: string): unknown[] {
  if (!title) {
    throw new Error('bad request: give the recipe a title to draw');
  }

  return [{ type: 'text', text: `Draw an icon for: ${title.slice(0, 200)}` }];
}

/// Narrows a drawing to markup the app has a chance of accepting.
///
/// A first pass, not the gate. The real one is `SketchIcon` in the app, which
/// tokenises the document and checks every element and every attribute
/// against a whitelist; this exists so an answer that was never going to pass
/// costs no bandwidth and cannot be stored by a client that forgets to look.
/// Both answer the same way — no icon, rather than a broken one.
function shapeIcon(input: Record<string, unknown>): Record<string, unknown> {
  let svg = text(input.svg);

  // Models fence markup out of habit. Unwrapping is worth it because what is
  // inside the fence is usually fine, and the alternative is paying for the
  // same call twice.
  const fence = /^```(?:svg|xml|html)?\s*([\s\S]*?)```$/.exec(svg);
  if (fence) svg = fence[1].trim();

  const lower = svg.toLowerCase();
  const usable = svg.length > 0 &&
    svg.length <= MAX_ICON_LENGTH &&
    lower.startsWith('<svg') &&
    lower.endsWith('</svg>') &&
    !/<(script|foreignobject|image|use|style|text|animate|iframe)\b/.test(
      lower,
    ) &&
    !/(href|xlink|javascript:|data:|url\(|<!|<\?)/.test(lower) &&
    !/\son[a-z]+\s*=/.test(lower);

  return { svg: usable ? svg : null };
}

/// Narrows the operations to the ones the app knows how to perform.
///
/// An operation with no name cannot be applied to anything, and one with an
/// unknown verb would be silently ignored further down — dropping both here
/// means the reply is the only thing that can be wrong, and the reply is read
/// by a person.
function shapeShopping(input: Record<string, unknown>): Record<string, unknown> {
  const ops = ['add', 'remove', 'set_amount', 'set_on_hand', 'check', 'uncheck'];
  const units: readonly string[] = LABEL_UNITS;
  const raw = Array.isArray(input.operations) ? input.operations : [];

  return {
    operations: (raw as Record<string, unknown>[])
      .filter((o) => ops.includes(text(o?.op)) && text(o?.name).length > 0)
      .map((o) => ({
        op: text(o.op),
        name: text(o.name),
        amount: number(o.amount),
        unit: units.includes(text(o.unit)) ? text(o.unit) : null,
        store_tag: text(o.store_tag) || null,
      })),
    reply: text(input.reply) || null,
  };
}

/// Fetches a recipe page as text.
///
/// Deliberately crude: tags are stripped and the model reads the remains. A
/// real HTML parse or a JSON-LD reader would be better and is a redeploy away,
/// but recipe sites disagree about their own markup often enough that the
/// model reading the visible words is the more reliable floor.
/// The addresses a hostname answers with.
///
/// Both families asked for, and a failure in one is not a failure in both: a
/// site with only an A record must not be refused because it has no AAAA.
async function resolveHost(host: string): Promise<string[]> {
  // Named rather than assumed. If the deployed runtime does not expose a
  // resolver, every hostname becomes uncheckable — and an uncheckable
  // hostname is refused, not waved through, so URL import would stop working
  // rather than stop being guarded. Saying which of the two happened is the
  // difference between a five-minute diagnosis and an afternoon.
  if (typeof Deno.resolveDns !== 'function') {
    throw new Error(
      'this runtime has no DNS resolver, so no hostname can be checked',
    );
  }

  const answers = await Promise.allSettled([
    Deno.resolveDns(host, 'A'),
    Deno.resolveDns(host, 'AAAA'),
  ]);
  const addresses = answers.flatMap((a) =>
    a.status === 'fulfilled' ? a.value : []
  );
  if (addresses.length === 0) {
    // Both lookups failed, which is a lookup failure rather than a name with
    // no addresses. Said as one, so the guard refuses rather than allows.
    throw new Error(`${host} did not resolve`);
  }
  return addresses;
}

async function fetchPage(url: string): Promise<string> {
  const html = await fetchGuarded(url, {
    fetch: globalThis.fetch,
    resolve: resolveHost,
  }, { maxBytes: MAX_URL_BYTES });
  return html
    .replace(/<script[\s\S]*?<\/script>/gi, ' ')
    .replace(/<style[\s\S]*?<\/style>/gi, ' ')
    .replace(/<[^>]+>/g, ' ')
    .replace(/&nbsp;/gi, ' ')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, 60_000);
}

/// Asks Claude, forcing the tool so the answer is a validated object.
///
/// Forcing it matters: a model asked for JSON in prose will occasionally wrap
/// it in an apology, and that becomes a parse error in Dart. Forced tool use
/// makes a malformed answer the API's problem, not the app's.
interface Answer {
  input: Record<string, unknown>;
  usage: { input_tokens?: number; output_tokens?: number } | null;

  /// The model ran out of room mid-answer.
  ///
  /// Worth carrying rather than ignoring: a truncated menu is a short list
  /// that looks complete, and "68 to add" from a 150-item guide is a silent
  /// half-import nobody would think to check.
  truncated: boolean;
}

async function ask(
  system: string,
  content: unknown[],
  key: string,
  tool: { name: string },
  maxTokens = 4096,
): Promise<Answer> {
  const response = await fetch(ANTHROPIC, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'x-api-key': key,
      'anthropic-version': ANTHROPIC_VERSION,
    },
    body: JSON.stringify({
      model: MODEL,
      max_tokens: maxTokens,
      system,
      tools: [tool],
      tool_choice: { type: 'tool', name: tool.name },
      messages: [{ role: 'user', content }],
    }),
    signal: AbortSignal.timeout(90_000),
  });

  if (!response.ok) {
    const detail = await response.text();
    throw new Error(`Claude returned ${response.status}: ${detail.slice(0, 300)}`);
  }

  const payload = await response.json();
  const truncated = payload?.stop_reason === 'max_tokens';
  const block = (payload?.content ?? []).find(
    (c: { type?: string }) => c?.type === 'tool_use',
  );
  if (!block?.input) {
    // Both of these are past a 200 that carried a usage block, so both were
    // paid for. They throw carrying it, because the recording used to sit
    // after this function returned and so never ran — for the longest input
    // and the fullest output the month sees.
    //
    // A cut-off tool call often cannot be parsed at all, and "nothing
    // readable" would send the user back to rephotograph a page that was
    // fine.
    if (truncated) {
      throw new BilledFailure(
        'That was too long to read in one go. Try fewer pages at a time.',
        payload?.usage ?? null,
      );
    }
    throw new BilledFailure(
      'Claude returned nothing readable',
      payload?.usage ?? null,
    );
  }

  // The token counts were always in this payload and were always thrown away.
  // They are what the ceiling is counted in.
  return { input: block.input, usage: payload?.usage ?? null, truncated };
}

/// Calls a Postgres function with the secret key.
///
/// The secret key, not the caller's JWT: `ai_usage` and `ai_reservations` have
/// no write policy on purpose, because a client that could edit either could
/// raise its own ceiling.
///
/// Throws rather than answering null when it cannot get through. It used to
/// answer null for a missing env var, a non-OK response and any throw alike,
/// and the budget read that as a month that had cost nothing — so the ceiling
/// vanished exactly when the database was unwell. `Budget` decides what to do
/// about each failure; this only reports one.
async function callRpc(
  name: string,
  args: Record<string, unknown>,
  // deno-lint-ignore no-explicit-any
): Promise<any> {
  const url = Deno.env.get('SUPABASE_URL');
  const secret = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !secret) {
    throw new Error(
      'SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY is not set, so the AI ' +
        'usage ledger cannot be read',
    );
  }

  const response = await fetch(`${url}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      apikey: secret,
      authorization: `Bearer ${secret}`,
    },
    body: JSON.stringify(args),
    signal: AbortSignal.timeout(5000),
  });
  if (!response.ok) {
    throw new Error(`${name} answered ${response.status}`);
  }
  return await response.json();
}

/// Narrows what the model returned to the shape the app is promised.
///
/// Done here rather than in Dart so a change in what comes back is a redeploy
/// rather than an App Store release — the same reason the USDA function parses
/// server-side.
function shape(input: Record<string, unknown>): Record<string, unknown> {
  const sections = Array.isArray(input.sections) ? input.sections : [];

  return {
    recipe: {
      title: text(input.title),
      servings: number(input.servings),
      prep_minutes: number(input.prep_minutes),
      cook_minutes: number(input.cook_minutes),
      cuisine: text(input.cuisine) || null,
      tags: Array.isArray(input.tags)
        ? input.tags.map(text).filter((t) => t.length > 0)
        : [],
      sections: sections.map((s: Record<string, unknown>) => ({
        name: text(s?.name),
        ingredients_text: text(s?.ingredients_text),
        directions_text: text(s?.directions_text),
      })),
    },
    estimates: Array.isArray(input.estimates)
      ? (input.estimates as Record<string, unknown>[])
        .filter((e) => text(e?.ingredient).length > 0)
        .map((e) => ({
          ingredient: text(e.ingredient),
          kcal: number(e.kcal) ?? 0,
          protein_g: number(e.protein_g) ?? 0,
          carb_g: number(e.carb_g) ?? 0,
          fat_g: number(e.fat_g) ?? 0,
        }))
      : [],
    uncertain: Array.isArray(input.uncertain)
      ? (input.uncertain as Uncertain[])
        .filter((u) => u?.field || u?.note)
        .map((u) => ({ field: text(u.field), note: text(u.note) }))
      : [],
    reply: text(input.reply) || null,
  };
}

/// Narrows a transcribed menu to the shape the app is promised.
///
/// Every nutrient is passed through `number`, which answers null for anything
/// the model omitted or wrote as prose — and null is carried rather than
/// flattened to zero, because a column the sheet never printed is unknown and
/// zero would be a claim (spec §5.6).
function shapeMenu(
  input: Record<string, unknown>,
  truncated = false,
): Record<string, unknown> {
  const rows = Array.isArray(input.rows) ? input.rows : [];

  return {
    restaurant: text(input.restaurant) || null,
    rows: (rows as Record<string, unknown>[])
      // A row with no name or no calories is not a row. Dropped here rather
      // than sent on to be refused by the parser with a worse message.
      .filter((r) => text(r?.name) !== '' && number(r?.kcal) !== null)
      .map((r) => ({
        name: text(r.name),
        section: text(r.section) || null,
        portion: text(r.portion) || '1 serving',
        kcal: number(r.kcal),
        protein_g: number(r.protein_g),
        carb_g: number(r.carb_g),
        fat_g: number(r.fat_g),
        fiber_g: number(r.fiber_g),
        sodium_mg: number(r.sodium_mg),
        cholesterol_mg: number(r.cholesterol_mg),
      })),
    uncertain: [
      // First, because it is about the list rather than about a row: the
      // rows below it are fine, and the ones after them are simply missing.
      ...(truncated
        ? [{
          field: 'The end of the guide',
          note:
            'The transcription ran out of room, so the last items are ' +
            'missing. Read the remaining pages separately.',
        }]
        : []),
      ...(Array.isArray(input.uncertain)
        ? (input.uncertain as Uncertain[])
          .filter((u) => u?.field || u?.note)
          .map((u) => ({ field: text(u.field), note: text(u.note) }))
        : []),
    ],
  };
}

/// Narrows a label reading the same way, and drops what the app cannot use.
///
/// A serving with a unit Hearth does not know is dropped rather than defaulted
/// to grams: a portion silently reinterpreted as a weight it is not would put
/// a wrong number into a day, which is the one failure mode a review screen
/// cannot catch, because it looks correct.
function shapeLabel(
  input: Record<string, unknown>,
  intent: LabelRequestIntent,
): Record<string, unknown> {
  // Must stay in step with LABEL_TOOL's own enum. It did not: the packet units
  // were added to what the model may answer and not to what this accepts, so
  // every scoop and every bar was dropped here — by the very filter whose
  // comment above explains that dropping is safer than defaulting.
  const units: readonly string[] = LABEL_UNITS;
  const servings = Array.isArray(input.servings) ? input.servings : [];

  const rows = (servings as Record<string, unknown>[])
      .filter((s) => {
        const amount = number(s?.amount);
        return amount !== null && amount > 0 && units.includes(text(s?.unit));
      })
      .map((s) => ({
        amount: number(s.amount),
        unit: text(s.unit),
        kcal: number(s.kcal) ?? 0,
        protein_g: number(s.protein_g) ?? 0,
        carb_g: number(s.carb_g) ?? 0,
        fat_g: number(s.fat_g) ?? 0,
        // `number` already answers null for a field the model omitted, and
        // that null is the answer — not a zero (spec §5.6).
        fiber_g: number(s.fiber_g),
        sodium_mg: number(s.sodium_mg),
        cholesterol_mg: number(s.cholesterol_mg),
      }));

  // The deterministic half of the request-intent gate (spec R11). A photo set
  // with no Nutrition Facts panel in it did not read one, whatever the model
  // volunteered from a thumbnail, a sidebar or general knowledge -- and the
  // prompt asking it not to is not a guarantee. Dropped here rather than left
  // for the client to argue with, because the server is the one end that
  // knows for certain which photos it was sent.
  const fields = shapePackageFields(input);
  // The rule itself lives in label_nutrition_gate.ts, so it can be tested
  // without standing up the route. Same behaviour, one place.
  const gate = gateNutrition({
    rows,
    fieldSources: fields.field_sources,
    intent,
  });

  return {
    name: text(input.name) || null,
    brand: text(input.brand) || null,
    servings: gate.servings,
    ...fields,
    field_sources: {
      ...(fields.field_sources ?? {}),
      // Provenance the server knows rather than guesses, so it overrides
      // whatever the model said about its own work.
      servings: gate.servings_source,
    },
    uncertain: [
      ...gate.uncertain,
      ...(Array.isArray(input.uncertain)
        ? (input.uncertain as Uncertain[])
          .filter((u) => u?.field || u?.note)
          .map((u) => ({ field: text(u.field), note: text(u.note) }))
        : []),
    ],
  };
}

/// Narrows a pack reading, and drops a figure the app could not use.
///
/// An unusable half is dropped to null rather than carried through with the
/// other half attached to it, because the client reads "amount without unit"
/// as no answer anyway and a value that survives halfway is a value somebody
/// will eventually read as whole. `uncertain` is kept whatever happens: the
/// note explaining *why* there is no number is the useful part of an empty
/// answer.
///
/// Must stay in step with PACK_TOOL's own enum. The label shaper drifted from
/// LABEL_UNITS exactly once and the drift was invisible — every scoop silently
/// dropped by the filter whose job was to be safer than defaulting — so this
/// one reads the same constant the schema does.
function shapePack(input: Record<string, unknown>): Record<string, unknown> {
  const units: readonly string[] = PACK_UNITS;
  const amount = number(input.amount);
  const unit = text(input.unit);
  const usable = amount !== null && amount > 0 && units.includes(unit);

  return {
    amount: usable ? amount : null,
    unit: usable ? unit : null,
    name: text(input.name) || null,
    brand: text(input.brand) || null,
    uncertain: Array.isArray(input.uncertain)
      ? (input.uncertain as Uncertain[])
        .filter((u) => u?.field || u?.note)
        .map((u) => ({ field: text(u.field), note: text(u.note) }))
      : [],
  };
}

function text(value: unknown): string {
  return typeof value === 'string' ? value.trim() : '';
}

function number(value: unknown): number | null {
  return typeof value === 'number' && Number.isFinite(value) ? value : null;
}

function stripDataUrl(value: string): string {
  const comma = value.indexOf(',');
  return value.startsWith('data:') && comma >= 0
    ? value.slice(comma + 1)
    : value;
}

/// Claude accepts jpeg, png, gif and webp. Anything else is called jpeg and
/// left to fail loudly upstream rather than silently here.
function mediaTypeOf(value: string): string {
  const match = /^data:(image\/[a-z+]+);/i.exec(value);
  const declared = match?.[1]?.toLowerCase();
  const allowed = ['image/jpeg', 'image/png', 'image/gif', 'image/webp'];
  return declared && allowed.includes(declared) ? declared : 'image/jpeg';
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json' },
  });
}
