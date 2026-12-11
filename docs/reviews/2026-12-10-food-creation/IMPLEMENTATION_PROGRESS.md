# Food creation redesign — progress

Branch `feat/food-creation-redesign`, cut from `95a2a6e`. One pull request at
the end; nothing is pushed until Brendan says so.

**Decisions taken (2026-12-10):** household-typed restaurant foods allowed
(§5.2 amended) · remembering a wording becomes an unchecked opt-in everywhere ·
all three additive data contracts land in Phase 2.

| Phase | What it is | State |
|---|---|---|
| 0 | Shared UI vocabulary | **Done** — 84 tests green |
| 1 | Correct misleading behaviour (F01–F07) | **Done** |
| 2a | Data contracts + migration | Not started |
| 2b | Serving-first editor, create-from-log | Not started |
| 3 | Homemade creation and matching | **Done** |
| 4 | Restaurant tasks | Not started |
| 5 | Fit, acceptance, full suite | Not started |

---

## Phase 0 — Shared UI vocabulary · done

Eight widgets in `lib/app/widgets/`, replacing patterns that were being
hand-rolled per screen. The food editor had a private labelled field and the
recipe editor had a second copy under another name; one had grown an error
message and the other had not.

| Widget | The rule it carries |
|---|---|
| `LabelledField` | Takes a focus node and a key, so a refused save can scroll to the field and focus it |
| `ContextStrip` | Date and meal as separate labelled facts — never joined into "Today · Lunch" |
| `IdentityLine` | A brand or restaurant above the title, never appended to the name |
| `FactPair` / `FactPairRow` | Label over value, unboxed, not tappable; stacks at 1.4× rather than shrinking |
| `NutritionLine` | A calorie figure cannot be rendered without its basis — they are one widget |
| `StatusBadge` | Icon *and* words, always; the two tones differ by icon, not only by tint |
| `AmountAction` | "Log lunch" at the start, "545 cal" at the end; answers to the words printed on it |
| `FormSection` | The *parent* owns the fold, so a save can open a section, scroll and focus in one frame |
| `FormErrorSummary` | "Check 1 item to save" as a live region, plus a link to the first blocking field |

**Found while building:** `ErrorSummary` is already a Flutter class exported from
`material.dart`. Renamed to `FormErrorSummary` rather than hiding the import at
every call site.

**Verified:** `flutter analyze` clean on the new files · 84 widget tests green,
each pattern at 1×/2×/3× text in both themes on a 320×568 phone ·
`every_colour_role_is_painted`, `every_surface_is_swept`, `domain_purity` green ·
`dart format` applied.

**Not done here, by design:** nothing else changed. No screen uses these yet —
that is Phases 1–4.

---

## Phase 1 — Correct misleading behaviour · complete

| Finding | What was wrong | State |
|---|---|---|
| F05 | A household default outranked a remembered wording, against §5.3 | **Done** |
| F03 | The picker offered a restaurant's components to a recipe you cook | **Done** |
| — | `DefaultSweep` swept eaten-out recipes against the cooked shelf | **Done** (not in the review) |
| Q2 | The picker remembered every pick silently; review asked first | **Done** |
| F04 | Bulk review searched without kind, and discarded which sources were down | **Done** |
| F07 | The log sheet searches food names only, never brands | **Done** |
| F01 | A refused save only set a flag — no summary, no scroll, no focus | **Done** |
| F02 | A typed-but-invalid serving row vanishes at save | **Done** |
| Q1 | §5.2 forbids typed restaurant menus the app already allows | **Done** (spec) |

**Found while fixing, worth knowing:**

- F05 was a *deliberate* deviation with its reasoning in the code and a test
  holding it. The argument was that remembering happens automatically on every
  pick — which your opt-in decision makes untrue, so the reversal follows from
  your answer rather than overriding somebody's judgement.
- `rememberOnChoose` looked like the flag governing remembering. It governed
  nothing but one sentence of copy. It is now `offerRemember` and it decides
  whether the box exists.
- Two of my own new tests passed for the wrong reason: `1 bowl chicken` parses
  "bowl" into the ingredient name, so the stub chain was never asked about
  chicken. They now assert the query was made.

**Verified so far:** 1163 green across recipes + adapters · 1270 green across
recipes + foods · 770 across domain + matching. `flutter analyze lib/` clean.

**Spec amendments landed with Phase 1** (§5.2 and §5.3):

1. The restaurant/household split holds **everywhere a food is offered**, not
   only where one is matched automatically. The old "for matching" wording is
   why three paths crossed the line.
2. A household may **transcribe** a published nutrition table into a
   restaurant food of its own; the never-typed rule is about *global* rows,
   which one person's typo would hand to every household.
3. Precedence is remembered → unambiguous default → previously-used →
   best guess, and remembering is an opt-in tick. Unmatching still forgets
   unconditionally, which is deliberate.
4. Three new rules the findings imply: an unreachable source is named and
   distinguished from a food nobody owns; nothing typed is discarded to make a
   save succeed; a refused save says what is blocking it and goes there.

The §4 additive-contract amendment is **not** here — it belongs with Phase 2a,
written against contracts that exist.

**Not changed, with the reason recorded in the code:** `hasMore` counts a
search page before library duplicates are dropped. I had that down as a
defect; it is the correct question, and counting the drawn rows would hide
external results. `LibraryNutritionSource` and the food picker keep their own
ranking — both already match name and brand, and folding three ranking
functions into one is risk with nothing to show.

**Phase 1 verification:** 3870 green across `test/features` and `test/app`,
the a11y sweeps included. `flutter analyze lib/` clean. 20 new tests in this
last commit; 44 across the phase.

---

## Phase 2a — Data contracts · complete

| Contract | Shape | State |
|---|---|---|
| 1 · Preferred display serving | `foods.preferred_serving_id`, nullable | **Done** |
| 3 · Per-nutrient presence | `food_serving_options.stated_nutrients`, nullable | **Done** |
| 2 · Broader equivalences | `package_nutrition` payload v2, no schema change | **Done** |
| §4 spec amendment | All three written up, with their reading rules | **Done** |

`schemaVersion` 31 → 32 in both declarations, schema dumped, migration tests
regenerated, replay green from every historical version. Hosted migration
written and proved against local Postgres; **nothing pushed to prod**.

**Two bugs found by the new tests, one of them mine:**

- `gramsPerMillilitre` gated on `appliesAutomatically`, so a confirmed record
  measured *drained* produced 0.599 g/ml — the exact case R9 exists to
  refuse. Now gated on `convertsOnItsOwn`.
- `isValid` opened with `version != _currentVersion`. Bumping the version
  would have silently deactivated every package relationship in prod, and it
  would have looked like the new feature working.

**One caveat, proved against Postgres rather than reasoned about:** an older
phone's edit erases a `stated_nutrients` record, because `upsert_food`
replaces serving rows wholesale. Benign — the field reverts to null, which
every build reads as "all four stated", today's behaviour. It never yields a
wrong figure. `preferred_serving_id` is unaffected: it lives on the food row
and follows the key-presence rule.

**Verified:** 1596 domain · 1123 architecture + data · `supabase db reset`
clean · `schema_guards.sql` clean · eleven SQL validator cases agreeing with
their Dart counterparts. `flutter analyze lib/ test/` clean.

---

## Phase 2b — Screens · complete

| Piece | What landed | State |
|---|---|---|
| Return contract | `LoggingIntent` travels to the editor and back | **Done** |
| Create from a meal | The log sheet offers the three ways in | **Done** |
| S06 focused editor | Task first, settings folded, two-column nutrients | **Done** |
| S07 serving & package | Its own screen, with the preferred-serving choice | **Done** |
| S34 | Save asks about an unreviewed package | **Done** |
| S32 | Save without it; the typing is kept | **Done** |
| S09 | A package and serving that disagree | **Done** |
| S23 | Portion-first food detail | **Done** |
| S08 | Visible validation | **Done in phase 1** |
| S35 | Multipacks, and the four equivalences under them | **Done** |

### The return contract

The editor saved a food and popped a bare id. Whether the day, the slot and
plan-vs-log survived depended on whether whatever pushed it was still
mounted — and anything re-deriving them at the far end would have recovered
*today's*, so a breakfast added for last Tuesday would quietly have become
this morning's. `LoggingIntent`, already written for the restaurant path,
now travels to the food editor too, through a `LoggingIntentScope` that
every route carrying one puts in scope. Threading it by hand through the
three or four screens food creation runs across means four call sites that
can each forget it, and forgetting it is silent: the food still saves and
only the meal goes missing.

The log sheet's own path deliberately carries **no** intent — it stays
mounted beneath whatever it pushes, so the food comes back to the portion
step already open. An intent as well would stack a second log sheet on the
first: two portion steps for one meal.

### What the split turned up

Two defects that reading the code would not have found.

- A package-only label read leaves a food with **no serving rows**, and the
  new panel indexed `servings[0]`. A RangeError building the screen, caught
  by the existing package-only tests.
- A lookup answering with a name and no macros leaves a blank 100 g row that
  a later label read adds its rows *after*. The panel led with the blank
  one: an empty form in front of somebody whose figures had just been read.
  That is **F09 by a route the review did not have**. The panel leads with
  the first row that states nutrition now.

### Known, not done

Brand and Store stay side by side at three times the text, where "Everyday
Pantry" shows "Every". A reflowing two-up broke the Walmart round-trip in a
way I could not explain, so it is out rather than in-and-mysterious.

**Verified:** 6676 green, 461 suites loaded, suite-coverage audit clean.
`flutter analyze` clean but for one import that predates this work.
Screens rendered into `implemented/`.


### Save stopped being a wall

F01 found Save setting a flag and nothing else: the explanation was real and
it sat below the fold on a form long enough that nobody would find it. The
only visible event was a button that did nothing.

Save asks now, and every answer goes somewhere. An unconfirmed relationship
gets the conversion stated in facts — one package, one label serving,
servings per package, and the figure for the *whole package*. That last one
is the argument for the screen: "about 3.5 servings per package" is not a
claim anybody can check, and "about 385 calories in the can" is, because it
is wrong by a factor of ten if a serving went in as grams instead of ounces.

Declining costs nothing but the conversion. Nothing is cleared — `toFood`
already refuses to write an unconfirmed relationship, so the pack size is
saved either way, and the half-finished entry is kept as a draft against the
food that now exists. Clearing the fields, which is what I wrote first,
would have made "not now" and "never" the same answer.

A **preparation conflict** (R9: a "drained" panel against a net weight that
includes the liquid) gets the same screen's third form. That save used to go
through silently. Nothing wrong was stored — the relationship was simply
dropped — but nothing was said either, and the whole-package figure is
withheld here, because it is computed through the relationship being
disputed and would invite belief.

The other end: the portion step now says why there is no "1 can" on offer.
An absent option explains nothing.

### What the detail screen was not telling you

It stated one serving and stopped. A food is bought as a can, cooked by the
cup and weighed in grams, and checking any of those meant opening the
editor — where the figures are fields, so every glance sat one slip from an
edit. It reads any portion now, from the same list the log sheet offers.

Two claims kept apart, which was most of that work: "current default
serving" names the baseline the stored portions count, and must not follow
the dropdown onto a reading of millilitres; and the label serving stays on
screen whatever is shown, because R12 is that a reading never becomes its
own source.

### Sweep coverage, which was quietly missing

`food_editor_screen.dart` was written down in `notSweptYet` for its
duplicate warning. That list is per *file*, so the two screens S06 split the
editor into would have shipped unwalked behind somebody else's reason —
the exact failure that entry's own note warns about, in its own words. Both
are swept now at 1x and 3x; the entry is gone and the fact it carried is
kept beside them.

The sweep found two things in the screen I had just written: the facts were
right-aligned at both ends, so every label sat where nothing scans it; and
at three times the text the pinned footer left about two lines for the
conversion it was asking about.

### S35, and the half of it that was not a screen

Phase 2a built the whole equivalence model — package to mass, volume to
volume, named counts, multipacks — and nothing outside its own file had ever
written one. `FoodDraft` only ever built `PackageNutrition.manual`, and its
validator hard-required a mass package against a volume serving. So a 16 oz
bag of 28 g servings and a box of six bars were both unsayable through the
only editor there is: the package field refused the amount, and the
nutrition dropdown offered volume rows the food did not have. That is F10,
and the screen could not exist until the draft could say the sentence.

The draft speaks version 2 now. Two new fields — which relationship, and
what state the amounts were measured in — decide which kinds each field
accepts, which error is worth printing, and which stored version the confirm
writes. **An ordinary weighed packet is still written as version 1, byte for
byte**, and only the four new shapes become version 2; that ordering is the
whole of the skew safety (rule 9). Had every confirm become version 2, a
package linked on one phone would have sat inert on the other until its
migration landed, looking exactly like the feature not working.

Three things the model refuses, deliberately, and the draft refuses with it:

- **Only one of the five implies a density.** A bag of chips has a mass on
  both sides and a multipack has a count on one; dividing either produces a
  real ratio that is not grams per millilitre, and putting it on a food
  would convert every future portion wrongly.
- **A drained or cooked measurement is recordable and still does not
  convert.** R9's refusal was never that drained beans are unrecordable — it
  was that a net weight including packing liquid must not silently answer
  for a drained cup. Said out loud, the record is kept, shown, and inert.
- **A multipack's outer count stays a plain piece**, not one of the five
  container words. "2 containers" would otherwise be ambiguous between two
  pots and two boxes of six, and `Unit.namesAPackage` is what decides which.

S07 asks which relationship first, and every field below it then asks for
the right thing — including the serving dropdown, which used to be
volume-only whatever the package was. S35 is separate because a multipack is
a different question: every other shape relates one measured package to one
measured serving, and this one relates a **count** to a serving. The screen
separates the inner container from the outer pack and states both figures
with their own basis, which is the review's own rule — never call six pots
one ordinary portion.

The payoff is already wired: `activePackageCount` never cared which version
wrote a record, so a recipe line of "2 packages" against a confirmed
multipack resolves to twelve bars, and a whole-package line against a 16 oz
bag resolves without inventing a density. Both have tests.

Rendering caught two things the finders could not. The inner container began
as the full serving row, six fields deep, which pushed the two figures the
screen exists to show below the fold on an ordinary phone; it asks for the
amount, the unit and the calories now, and the rest of the label stays where
the label is read. And at three times the text on a 320pt phone the pinned
footer left about two lines for the pack it was asking about — the same
defect, and the same fix, as S34.

### Not built, and why

- **A whole pack is not yet a portion unit at logging.** The relationship
  answers a recipe line written in packs, and `portionUnitsFor` does not
  offer "1 pack" in the log sheet's unit list — `PortionUnit` has a serving
  kind and a raw-unit kind and no third one. That is a change to the logging
  hot path with its own risk, and it is not what S35 asked for.
- **A free-text container name.** The mockup types "pot". Units here are
  curated on purpose — `unitId` is persisted, synced and matched against —
  so the container is named by its measurement and the pack counts pieces.
- **Brand and Store** stay side by side at three times the text. A reflowing
  two-up broke the Walmart round-trip in a way I could not explain.
- **S09's journey end to end** is covered by unit tests on the state and a
  render of the screen. Reaching it in a widget test needs a label read the
  harness has no reader for.

**Verified:** 6714 green, 466 suites loaded, suite-coverage audit clean.
`flutter analyze` clean but for one import that predates this work.


---

## Phase 3 — Homemade creation and matching · complete

S11–S16, S22, S24, S27. Eight screens, one of which did not exist at all.

### S11 — the method is chosen before any field is shown

`add_recipe_sheet.dart` is gone; `/recipe/add` is a screen with four ways to
make one and, under a rule, the way to record what you ordered. Each row says
what it will ask you for before it asks, which is F18's whole point: a sheet
of mixed inputs makes you work out which three of the seven fields apply to
the way you are actually doing it.

### S12/S13 — one import screen per method, and pictures you can reorder

`RecipeImportScreen` takes a `method` and asks for that method's inputs only.
The pictures are read as one document in queue order, which the app depended
on and had no UI for at all — so each card now says "Picture 2 of 5", "Read
after picture 1", and carries Replace / Move up / Move down / Remove.
`replacePhoto` keeps a picture's place, because remove-then-add sent it to
the end and silently changed what the reading meant.

### S14 — essentials lead, the rest folds

The editor opens on Title, Makes, live macros, ingredients and directions.
Photo, sketch, prep and cook times, cuisine, tags, the eaten-out switch and
notes are behind one disclosure that names what it holds. Both blocking
fields stay outside the fold, which is what makes folding safe under F01: a
save can never fail for a reason you cannot see.

### S16 — the picker says whose foods it is showing

Phase 1 scoped the picker by `RecipeKind` and nothing on screen said so.
There is a badge now — AT HOME FOODS ONLY / EATEN OUT FOODS ONLY — and the
capture methods (scan, read a label, enter nutrition) moved below the
results under "Can't find your food?", because offering them above the
answers invites making a second copy of a food you already have.

### S22 — the library has two halves, both named

"Eaten out" was a filter chip two taps inside a sheet. It is a scope now,
mirroring the Foods library: `RecipeScope.homemade` / `.restaurant`, named
side by side above the search field, which itself says which half it
searches. An empty half offers the full one, because Clear does not undo a
scope and an empty list otherwise reads as lost data.

### S24 — one screen for what the household has decided

New: `matching_preferences_screen.dart`, reached from the Foods overflow.
Preferred foods grouped by concept (whole and 2% milk are one entry, not two
competing ones) and remembered wordings, each with Forget. It says the thing
the two lists exist to distinguish — "A preferred food is what you buy. A
remembered match answers specific recipe wording." — and the precedence F05
fixed, plus that neither rewrites saved recipes or past logs.

This screen is the other half of Phase 1's opt-in tick. An opt-in is a
promise that there is somewhere to go and undo it; before this there was
not, and a wording the other phone remembered was invisible here entirely.

### S27 — the AI hand-off says what its numbers are worth

"Nutrition is matched to food data during review. Suggested figures aren't
confirmed nutrition", and "Nothing enters your library until you review and
save" — CLAUDE.md rule 4 said where the hand-off happens rather than only in
the architecture.

### Not built, and why

- **S15's per-line review screen.** The mockup draws Change / Choose food /
  Skip for now on each ingredient of the nutrition receipt. The receipt now
  always states its coverage ("4 of 5 ingredients counted", with an icon
  when it is short) and names its way in, but it stays an audit document:
  the editor already affords per-ingredient matching on the lines
  themselves, and a second place to do it is two places to keep in step.
  Worth revisiting if the receipt turns out to be where people look first.
- **A preferred food is changed from the food's own screen**, not inline on
  S24. The preference lives on `Food.isDefault` and the food's screen is
  where its other facts are edited; a second editor for one flag would be
  the same two-places problem.

### Found while building

The sweep guard called three new screens stale entries. It asks whether a
declared source still opens a sheet, a dialog or a `MaterialPageRoute` — and
a screen reached by `context.push('/route')` opens none of them, because the
router does. `SweptSurface.isRoutedScreen` says so explicitly rather than
borrowing `isInline`, which would also stop the file accounting for its own
overlays.

The library's new household line overflowed a 320pt phone by 133 points at
three times the text. The rail's own accessibility test caught it.
