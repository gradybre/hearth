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
| 3 | Homemade creation and matching | Not started |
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

## Phase 2b — Screens · in progress

| Piece | What landed | State |
|---|---|---|
| Return contract | `LoggingIntent` travels to the editor and back | **Done** |
| Create from a meal | The log sheet offers the three ways in | **Done** |
| S06 focused editor | Task first, settings folded, two-column nutrients | **Done** |
| S07 serving & package | Its own screen, with the preferred-serving choice | **Done** |
| S08/S09/S34 | Visible validation, package review at save | To do |
| S23 | Portion-first food detail | To do |
| S32/S35 | Valid serving with an unfinished package; multipacks | To do |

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
