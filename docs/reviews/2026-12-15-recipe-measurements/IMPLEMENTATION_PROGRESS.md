# Recipe measurements — implementation progress

The third work packet, from
`hearth-handoffs/recipe-measurements-2026-12-15/`. Branch
`feat/recipe-measurements`, cut from `1c88d00` (`origin/main` after #193).

**Baseline is the app as it is.** The mockups show intent; they are not
evidence anything exists. The packet's `evidence/baseline.jsonl` is a
diagnostic, not a test.

**Decisions taken (2026-12-15, Brendan):**
restaurant foods leave recipe matching entirely · one pull request at the
end with a commit series per phase · curated library sized by what can
actually be cited, not by row count.

| Phase | What it is | State |
|---|---|---|
| 0 | Measurement contracts | **Done** — types, resolver, 47 tests |
| 0b | Persistence: Drift + server | **Not started** |
| 1 | USDA portions: parser | **Done** — 24 tests on live rows |
| 1b | USDA portions: Edge Function + adapter | **Not started** |
| 2 | Shared resolver wired into the calculator | **Partly** — recipe macros only |
| 3 | Curated offline library | **Partly** — 6 rows, structure and rules |
| 4 | Consolidated review screen | **Not started** |
| 5 | AI fallback | **Not started** |

---

## What was wrong

Hearth knew a food's nutrition per 100 g, knew a recipe said "2 cups", and
had nothing that could hold the sentence in between. Four of the reported
salad's seven lines came back `unconvertible` and dropped out of the total.
The screenshot shows it three times: *"Raisins — no serving in tbsp. Tap to
fix."*

Reproduced before changing anything, with the packet's own tool:

```
weight-only lookup      4 gaps   lettuce, raisins, sunflower, balsamic
linked lettuce control  3 gaps
injected USDA measures  0 gaps   total [428.34513946875, ...]
```

## Phase 0 — contracts · done

`PortionMeasure` (`lib/domain/units/portion_measure.dart`) is the missing
sentence: *one cup of raw iceberg, chopped and loosely packed, weighs 57 g*,
said by a named source at a named version. It carries its preparation,
because a cup of shredded lettuce is 72 g against 57 g for chopped — the
same leaf, a quarter apart, and one number per food cannot hold that. It
scales the documented portion exactly once, and refuses outright to read a
cup row against three ounces.

`MeasurementChoice` is the per-line decision, hung off `RecipeIngredient.id`
rather than position, recording the food and wording it was made against so
changing either reopens the question.

`MeasurementResolver` is the single answer every surface will ask, strongest
evidence first: reviewed line → exact serving → same-kind arithmetic →
documented measure → nothing. It will not guess between forms.

## Phase 1 — reading USDA · parser done

FoodData Central does not state a unit where you would look for one. On SR
Legacy, `measureUnit` is the literal string `"undetermined"` on nearly every
row and the unit is buried in free text. Every row in the tests is verbatim
from the live record named beside it:

| Record | The trap |
|---|---|
| Iceberg lettuce 11252 | Nine portions, two are volumes. "1 head, large" at 755 g would be a spectacular cup. |
| Balsamic vinegar 2069 | `tbsp` = 16 g **and** `cup` = 255 g. Two tbsp off the cup row is **31.875 g**. |
| Sunflower 12036 | `cup` = 140 g beside `cup, with hulls, edible yield` = 46 g. Three times apart, same record. |
| Raisins 9298 | Six portions, four are boxes and counts. "miniature box (.5 oz)" contains a unit word. |

The balsamic record is why the packet's exact-measure-before-proportional
rule exists; the test asserts both 32 and 31.875 so the difference cannot
quietly go away.

**Counts are deliberately not parsed.** They share `UnitKind.count` with
everything countable, so a head would answer a line asking for two leaves —
the same mistake a pinch answering for a packet made here before. Known gap.

## Phase 2 — wired in · partly

The calculator consults the library before the generic density table. The
packet's diagnostic against this code:

```
before   lettuce unconvertible   raisins unconvertible
         sunflower unconvertible balsamic unconvertible
after    lettuce needsPrepChoice raisins needsPrepChoice
         sunflower RESOLVED      balsamic RESOLVED
```

`needsPreparationChoice` is a new status because `unconvertible` was doing
two jobs. "No record can say what a cup weighs" and "two records say it and
disagree by a quarter" arrived as the same red line and want opposite fixes.

**Still to wire:** receipt provenance display, shopping, planning, logs.

## Phase 3 — library · partly

Six rows, every one confirmed against the live USDA record. All marked
approximate, which is conservative rather than correct: the table is keyed
by what a *recipe* calls something and applied to whatever food the cook
matched, so the figure may be a generic reference borrowed for a brand.
Telling that apart needs the food's external source id, which is not carried
yet — until then, erring towards "estimate" is the honest way round, because
the opposite error is a borrowed number wearing full confidence.

## Tests

`flutter test` **7250 passed, exit 0**; `check_suite_coverage` 522/522,
nothing skipped. +73 over main.

Proven, not asserted: the whole-dish vector
`[428.34513946875, 40.04630650625, 26.42875, 18.2288734975]`; 2× scales
exactly once; reordering measures changes nothing; a torn-only line cannot
borrow the chopped figure; an unresolved line yields null, never zero.

## Open gaps

- No persistence yet: a reviewed choice survives nothing.
- Edge Function untouched, so the app still gets weight-only search results.
- No review screen; ambiguity is reported but not yet fixable in the UI.
- No AI fallback.
- Library is 6 rows against the packet's ask of broad category coverage.
- Kitchen-boundary change not yet made.
- Counts not parsed from USDA portions.

## Phase 4 — the consolidated review (done)

`lib/features/recipes/measurement_review_screen.dart` takes plain data and
callbacks; `measurement_review_route.dart` is the half that knows where the
answers come from and go. Reachable at `/recipe/:id/measurements`, entered
from a line above the nutrition figures on the recipe detail that appears
only when something is outstanding.

On the reported salad: **2 choices, 5 ready, no AI.**

| line | before | after |
| --- | --- | --- |
| 2 cups lettuce, chopped or torn | no serving in cup | Choose preparation (57 g / 72 g) |
| 3 oz cooked chicken breast | resolved | 85 g |
| ¼ cup shredded cheddar | resolved | 1 serving |
| 2 tbsp raisins | *no serving in tbsp. Tap to fix.* | Choose preparation (145 g/cup vs 165 g packed) |
| 1 tbsp bacon bits | resolved | 1 serving |
| 1 tbsp sunflower seeds | *no serving in tbsp. Tap to fix.* | About 8.8 g — USDA SR28 |
| 2 tbsp balsamic vinegar | *no serving in tbsp. Tap to fix.* | About 32 g — USDA SR27 |

### What the pictures and the sweep caught that the assertions did not

Four things, none of which any passing test was about:

1. The first render used `listTitle` and `screenSection` — the tokens for a
   recipe's row in the library and for a heading that divides a whole screen.
   On seven short lines that is a 34pt serif over 23pt names wrapping to two
   lines each, and the salad ran off the bottom of a phone. They are
   ingredient lines and subheads; the scale already had `ingredient` (14.5)
   and `sectionHeader` (20).
2. At 2x text on a 320pt phone a row's name and its answer were 297 pixels
   wider than the screen.
3. The preparation sheet had no visible dismissal, only a drag handle.
4. At 3x text the sheet overflowed the bottom by 174 pixels; a bottom sheet
   does not scroll its child for you.

(2) and (4) are the same defect in two places, which is why the reflow lives
in `lib/app/widgets/reflowing_row.dart` now rather than in one screen.

### Gallery

`HEARTH_RENDER=1 HEARTH_RENDER_DIR=<dir> flutter test test/render --tags render`
draws the review at phone, dark, desktop and 320pt/3x. The directory is
outside the repo by default, so the images never dirty the tree.

## Still open

- Phase 1b: USDA portions through the Edge Function.
- Phase 3: widening the curated library past the six sourced rows.
- Kitchen boundary: restaurant foods out of recipe matching.
- Phase 5: the opt-in AI fallback.
- Nothing reads a saved choice back into logging or the shopping list yet —
  the resolver and the store are wired to the review screen only.
- The dev project's library holds one stub recipe, not the seven-ingredient
  salad, so the simulator pass cannot show the real dish without creating it.

## Kitchen boundary — restaurant foods leave ingredient matching

Brendan's call, 2026-12-15. The previous fix was a split rather than a
filter: menu items stayed reachable under "From a restaurant menu", once the
search asked for them. That is now removed for a recipe you cook. Keeping a
bowl's component one search away mostly kept it one mistaken tap away.

Two things deliberately survive, each with a test:

- **A line already matched to a menu item keeps it and keeps showing it.**
  Scoping what is *offered* is not permission to overrule a decision somebody
  already made; a list that stops offering a food must not also stop
  admitting the one already chosen, or the line reads as unmatched and
  invites being overwritten.
- **A meal you ordered still reaches your own foods.** That is not ingredient
  matching, and somebody eating out may genuinely have had something of their
  own alongside it.

Two suites were rewritten against the new rule rather than deleted:
`picker_kitchen_scope_test.dart` (6 tests, including "searching its own name
does not summon it back" — the strongest form of the old trigger) and
`eaten_out_test.dart`'s "its components are not offered to a recipe you
cook", which previously asserted the opposite on purpose.

### A flake worth naming

`test/tool/resolve_target_test.dart` and `test/tool/check_suite_coverage_test.dart`
both shell out to `dart run`, and in a cold worktree that intermittently dies
inside `parseOtoolArchitectureSections` (`package:dartdev/src/native_assets_macos.dart`)
with a null-check error while bundling native assets. It has now hit each of
them once, on different runs, and both pass warm. It is a toolchain race in
`dart run`, not a test or a product defect — but it will fail a cold CI run
at random, so it is written down here rather than rediscovered.

## Phase 1b — USDA portions through the Edge Function

`usda-lookup` gained a third request shape: `{fdcIds: [...]}` returns
`foodPortions` for a bounded batch, narrowed to a stable row and *not*
interpreted. Six Deno tests cover the narrowing (30 in that suite now).

**Why the parsing stayed in Dart.** The function's own header argues for
server-side parsing — a fix is a redeploy rather than an App Store release —
and for the nutrient shape that is right. For portions it is not: phase 1a
already built that parser in Dart, with a suite written against verbatim FDC
rows (the "undetermined" unit, units hiding in free text, the density window,
shelled against in-shell, packed against loose). A second implementation in
TypeScript would be a dozen edge cases free to drift, and the drift would
surface as a wrong weight rather than a red test. So the function narrows the
envelope and the judgement stays in one place. The cost is stated in the
code: a parser fix needs a release.

`UsdaPortionLookup` is the client half, and it is mostly about *when* it
asks: twenty ids per request (FDC's own cap — twenty-one fails the whole
request), an id already answered is not asked again, an id in flight is
joined rather than duplicated, and **it never throws**. Twelve tests, several
of which count calls rather than check values.

Three absences are three states, not one empty list — `unasked`, `loading`,
`answered` (possibly with none), `unavailable`. A spinner, "no documented
measure" and "couldn't reach USDA" are different sentences and the packet
asks for them to be distinguishable.

A test caught a real gap here: a failed id was left `unavailable` and never
re-fetched, so a "try again" button could never have worked. Failed ids are
now retried when asked for again — on a caller's ask, never a timer.

### The part that needed a schema change

Enrichment asks USDA a second question about a food, so it has to be able to
name the food. It could not. A match arrives keyed `usda:169248`; saving
mints a fresh UUID and the FDC id was dropped on the floor. Without it,
enrichment works only before a food is saved — which excludes every food in
the salad this packet is about.

`foods.external_ref` (v35, nullable, additive) holds a locator in the same
shape the measurement tables use: `fdc:169248`, `off:<barcode>`. Null for
anything typed by hand and for every food saved before today; nothing is
backfilled, because a locator guessed from a display name produces confident
weights for the wrong food, and those are the foods the packet says may be
relinked by hand.

Two bugs were caught on the way, both by guards that exist because of
CLAUDE.md:

- **`duplicate column name: external_ref`** — the literal failure rule 8
  names. The house has `_addColumnIfMissing`; the raw `m.addColumn` is what
  reddens 38 migration-replay tests.
- **A positional mismatch in `upsert_food`** — `external_ref` went into the
  column list after `grams_per_millilitre` and into the values list after
  `barcode`, so it landed one column off. The schema guards caught it
  (`column "grams_per_millilitre" is of type numeric but expression is of
  type text`). Then it was proved properly: call the function with an
  `external_ref` against the local database and read the column back, which
  is the check rule 8 says three green ones failed to replace.

**Not pushed anywhere.** Local only — not dev, not prod.

### The `test/tool` flake, now diagnosed rather than named

Earlier this was recorded as a cold-worktree artefact. It is not. Every test
under `test/tool/` shells out to `dart run`, and concurrent `dart run`
subprocesses race while bundling native assets into `.dart_tool/`, dying in
`parseOtoolArchitectureSections`. The evidence is an experiment, not a
guess:

| run | result |
|---|---|
| `flutter test test/tool/` (parallel) | a different single failure each time — three distinct tests so far |
| `flutter test --concurrency=1 test/tool/` | **63 passed** |

It is pre-existing and has nothing to do with this packet, but it would
redden a CI run at random, and it is why a full-gate run here ended exit 1
with one failure in `test/tool/` while the other 7309 tests passed.

**Fixed, on Brendan's call, as its own commit.** `withDartRunLock` in
`test/support/dart_run_lock.dart` takes an advisory file lock around anything
that shells out to `dart run` — the two suites that call it directly and
`tool/sim.sh`, which reaches it indirectly and is how the third distinct
failure appeared. `flutter test` gives each suite its own `flutter_tester`
process, so this is an ordinary lock between processes; a crash releases it,
because the OS drops the lock when the holder exits. Three consecutive
parallel runs of `test/tool/` now pass 63 for 63, where before the fix each
run failed somewhere different. It costs nothing measurable.

## Phase 5 — the paid fallback

The screen half, on top of the thinking half committed before it.

Where the snackbar used to be. A line nothing published covers previously got
"No published measure covers this line yet. Weigh it, or give the food a
serving in this unit." — honest, and a dead end. It is now three next steps:
**Enter weight**, **Ask AI for an estimate**, **Skip for now**, each with a
line saying what it does.

The cost is on the button, every time: "Uses your monthly AI allowance. The
answer is a guess and will be labeled as one." A cost mentioned only in a
settings screen is a cost nobody was told about.

**What is deliberately absent.** The estimate sheet has no "remember this for
my household" checkbox. The preparation sheet does, because a documented
measure chosen by a person is exactly the kind of thing a kitchen should
remember. A guess is not, and the way to be certain of that is for the option
not to exist. A test asserts the absence.

Editing the weight does not promote it either. The measure is rebuilt from
the accepted figure as an `aiEstimate`, so a corrected guess is still a
guess — and the provenance survives into the row and into new snapshots,
which the packet asks for explicitly. A widget test caught my own wrong
assumption here: I asserted the sheet was gone by looking for text that also
appears as the row's provenance, and the app was right where the test was
wrong.

Failure never costs the manual route. A spent budget says so and does not
offer a retry; timeouts, being offline, an untrustworthy reply and
"insufficient information" all fall through to the scale rather than back to
the start.

### Coverage

| path | where |
|---|---|
| validation, citations, bounds | `ai_measure_proposal_test.dart` (14) |
| request, acceptance, rejection, every failure, cancellation | `edge_function_ai_measure_test.dart` (12) |
| offer, ask, review, correction, acceptance, skip | `measurement_fallback_test.dart` (10) |
| prompt contents and reply shaping | `measure_mode_test.ts` (9) |

Thirty-five Dart tests and nine Deno tests, every path mocked, no charge.
Two new surfaces are in the accessibility sweep and pass at triple text size
on a small phone — the shared `_SheetBody` carries the height cap and scroll
that phase 4 had to learn the hard way.

### Spec

Amended in the same change, as the rule requires: §5.3 gained the fallback it
previously said did not exist, the §5 data note now states the three-tier
order and that a generic-table conversion is an estimate, and §12's open
"density table scope" item is **decided** and written up rather than left
open.

### Still not done

`supabase/functions/recipe-ai` is **not deployed** — local only, no dev, no
prod. The normal salad still uses zero AI calls, which is the other half of
the packet's pass criterion and is what the seven-ingredient acceptance run
demonstrates.

## The library, widened

The four categories phase 3 recorded as empty now have rows, pulled from
FoodData Central on 2026-12-15. Six rows across four ingredients became
**25 across fourteen**.

| category | ingredients | notable |
|---|---|---|
| liquids | whole milk, olive oil, honey | cup and tbsp each |
| grains | all-purpose flour, white rice, rolled oats | raw/dry forms stated |
| nuts | almonds, walnuts | seven rows between them |
| grated cheese | parmesan, cheddar | parmesan cup *and* tbsp |

**Filed under the dataset they actually came from.** The original rows cite
SR28, because the acceptance packet does. These came from today's API and are
filed as `usda-fdc:<id>` with "SR Legacy" or "Foundation" — claiming an SR
edition they were never read from would be the unrecheckable citation that
rule 1 of this table exists to stop. The FDC id is also what
`UsdaPortionLookup` produces, so a row here and a live lookup can be compared
without a translation table.

**The nuts are the argument for the whole table.** Almonds carry four cup
rows from one nut — whole 143 g, slivered 108 g, ground 95 g, sliced 92 g.
That is a third of the weight end to end, and a single density per food
cannot hold any of it.

**One test had to move, and moving it was the point.** `a generic-density
conversion is an estimate` used all-purpose flour as its example of an
unsourced figure. Flour now has a sourced cup row, so it stopped going
through the generic table at all — which is exactly what adding the row was
for. The test now uses molasses, which `density.dart` still answers alone at
1.4 g/ml with no locator. A comment says to move it again rather than weaken
it when molasses gets a row, and that the day there is nothing left to move
it to is the day the generic table can go.

Flour, milk, olive oil and honey were all bare constants in `density.dart`
before this. They are now answered by a record with an id behind it, and the
library is consulted first — so what a cook sees is a figure that can be
checked rather than one that cannot.

**Still narrow.** Sugars, butter, broths, yogurt, peanut butter and the rest
of `density.dart` are still unsourced, and that is a recorded gap rather than
a guess.
