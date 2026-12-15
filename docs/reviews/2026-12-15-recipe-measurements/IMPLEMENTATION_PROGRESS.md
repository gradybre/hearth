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
