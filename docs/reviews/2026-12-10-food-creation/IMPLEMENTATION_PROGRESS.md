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
| 2a | Data contracts + migration | **Done** |
| 2b | Serving-first editor, create-from-log | **Done** |
| 3 | Homemade creation and matching | **Done** |
| 4 | Restaurant tasks | **Done** |
| 5 | Fit, acceptance, full suite | **Done** — bar the simulator walk |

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

---

## Phase 4 — Restaurant tasks · complete

S17–S20, S28–S30, S36. The flow asks **where** before it asks **what**, and
what it ends in now depends on what was ordered rather than on the only
screen that existed.

### S17/S18 — three stages, not two

`eat_out_screen.dart` had two: every chain's every item at once, then the
recipe editor. It has three.

1. **Which restaurant** (`restaurant-list`), with its own search. Nobody's
   items are on screen until a chain is chosen, which is the F16 fix — a
   menu is only legible once it is one menu.
2. **That chain's items** (`restaurant-items`), led by the household's saved
   orders, and with the two routes out named: tap an item to log it as
   itself, or **Build an order with several items**.
3. **The builder**, unchanged in what it does, reached deliberately.

The second stage is the F15 fix. A box of nuggets is a food, and the recipe
editor had no question about it worth asking — it wanted a yield, a prep
time, cooking steps and a photograph. Tapping an item now ends in the
portion sheet with `initialFoodId`, and the sheet says what it is about to
do: *"Logs the menu item directly. No recipe will be created."*

Going back is staged too: **Back to the menu** from the builder (asking
first if anything is picked), **Back to restaurants** from the menu.

### S19/S20 — the order review

New: `restaurant_order_review_screen.dart`, at `/recipe/order`. What the
builder used to hand to the recipe editor it hands here: the restaurant as
an identity line, the day and meal as a `ContextStrip`, one field (what to
call it), the whole order's calories under **ONE WHOLE ORDER**, and the
components as they were picked. **Edit components** pops back to the builder
with the picks intact; the action at the foot is `LoggingIntent.action`, so
the meal it was built for is named at the end of the build.

Variation support moved here with it, and out of the recipe editor
entirely — the editor's `variationOf` / `variationPhotoUrl` /
`variationSourceRecipeId` parameters, its photo-retention retry and its
saved-order log-sheet branch are gone. Photo retention is now
`variation_photo.dart`, called from one place.

`RecipeDraft.asNewRecipe()` is new, and load-bearing: a variation is a copy
of a saved order and a copy carries the original's id, on the draft and on
each of its sections. Saved as-is it would overwrite the household's saved
usual. The editor used to sever that identity itself; the review screen does
it now, and a test pushes a deliberately identity-carrying draft at the
route to prove it.

### S29/S30 — the portion sheet knows it is a restaurant

`log_sheet.dart` leads its confirm view with an `IdentityLine` naming the
restaurant (a recipe's notes for an eaten-out order, a food's brand for a
menu item), carries the direct-log note above the actions, and gained
`savedOrder` — the note that says the order is saved and only the portion is
left to approve, so cancelling the sheet is not a loss.

### S36 — saved orders have a screen, and a half of the library

New: `restaurant_orders_screen.dart` at `/recipe/orders`, and
`restaurant_orders.dart`, which both it and the library's restaurant scope
render. One widget, because a second copy would be the one that forgot to
revalidate the menu before logging. Each order offers **Log this** /
**Customize** / **Details**, its name opens it, and the household's three
guards (a missing component, a twice-applied modifier, a menu that changed
while the review was open) moved into `log_usual_order.dart` so both screens
share them.

`RestaurantMenu.groupOrders` is new, with `allOrdersFor` under it —
`usualOrders` keeps its cap of three because the restaurant stage is a
shortcut, while the library half is the list itself and a fourth order
missing from it would be a bug.

### S28 — "Add menu information", and a typed item

`menu_import_screen.dart` leads with what it is for rather than with the
paste box: *Add menu information*, *"Restaurant foods stay in Restaurant
menus."*, then **Choose a nutrition guide** (PDF, photo, screenshot) and
**Or paste published nutrition**.

New: an **Enter a published item manually** disclosure — the Q1 decision
made usable. Its fields compose the comma-separated line the parser already
reads and append it to the paste box, so a typed item is read, reviewed and
saved by exactly the same path as a pasted one: one parser, one review, one
set of rules about what a menu food is. A section is written only when the
box does not already end under it, and a blank column is left blank rather
than written as a zero (§5.5 — a column nobody filled in is a fact nobody
recorded).

### Deviations

- **No At home / Restaurant segmented control on S17.** The restaurant flow
  is reached from a named way in ("Build what you ordered") and from the
  library's restaurant half; a control that could switch to homemade would
  be a fourth route to the recipe editor rather than a clarification.
- **Section `FilterChip`s kept, rather than S19's dropdown.** The chips are
  visible, have an accessibility test of their own that already caught a
  reflow bug at 3× text, and a dropdown hides how many sections there are.
- **S28 has no separate "Review menu items" step.** The parsed-lines preview
  on the same screen already *is* that review — it names what it could not
  read, flags what it doubted, and Save counts what it will write. A second
  screen showing the same list would be rule 4 satisfied twice.
- **The order review has no photo field.** A restaurant order is a receipt,
  not a recipe. A variation that already owns a photo keeps it; nothing on
  this screen offers to choose one.

### Found while building

An eaten-out recipe with no restaurant in its notes was dropped from
`groupOrders` entirely — present in the database, on no screen, which to the
household is indistinguishable from having been deleted. It gets a **No
restaurant recorded** group, last, rather than a guess at a name.

"Build an order with several items" was below the fold on a forty-row menu,
which made the item stage look as though tapping one row was the only thing
you could do there. It sits above the search now: it is a choice between two
routes, not a footnote to one of them.

The restaurant save action used to be two wordings — the editor's
`LoggingIntent.action` for a fresh build and a variation-specific string
that ignored whether the meal was in the past. One wording now, so a future
restaurant meal is *added to* dinner and a past one is *logged*.


---

## Phase 5 — Fit, acceptance and ship · done but for one sign-in

The phase that looks at the thing rather than at the tests for it, and the
looking paid: four findings, two of them defects in what somebody would
actually use, one of those mine. The fifth thing it found is that the
simulator walk needs a credential I do not have.

### The render gallery had gone stale, in 23 scenes

The gallery is opt-in (`HEARTH_RENDER=1`) and tagged out of CI, so nothing
had drawn these screens since the redesign started. Twenty-three scenes
across five files were walking paths that no longer exist, and each failure
named a real move the redesign made:

- **Seven** scrolled the food editor looking for "Package & nutrition",
  which S06 moved onto the "Serving & package" screen a tap away. They now
  go through `openServingAndPackage`, and the library path goes through S23's
  detail screen, which is where tapping a food lands now.
- **Five** looked for the Walmart link field in the open, which S06 folded
  behind "Shopping & matching preferences". Scrolling to a widget collapsed
  to no height scrolls nowhere, which reads as a field that is simply absent.
- **Five** drove the variation flow through the recipe editor's `variation-save`,
  which is `save-order` on the order review now. Two of those then failed at
  three times the text for a different reason: the name field is *below* the
  fold on a 320pt phone, and the helper could only scroll one way.
- **Two** tapped an ingredient line that S14 had moved below the fold.
- **Four** pressed "Eat out", which is "Build what you ordered", and the
  builder, which is a second route off the item stage rather than the only
  thing a chain's menu can do.

The four `eat-out-*` scenes keep their names deliberately: they are the
review's baseline PNGs' opposite numbers, and the pair is only worth holding
up side by side if they are still called the same thing.

### A screen title could be the whole screen (new, §6.3 amended)

Found because one gallery scene tripped its own smoke check — a screen that
had built three words. On a 320pt phone at three times the text, the 45pt
serif a screen names itself in is 135 points a line: "Where did you eat?" ran
to four of them, and the viewport held a title and nothing else. No list, no
search field, nothing to act on.

`ScreenTitle` caps that one face at 1.6×. Nine screen *names* went through
it; the rest did not, and the distinction is the point:

- **`log_sheet` and `shopping_screen`** already stepped down to a section
  header on a narrow or scaled screen. They keep their own answer.
- **The week strip's day number** is two characters and cannot wall anybody
  off, and **`plan_date_header`** is measuring candidate styles rather than
  drawing one.
- **The order review's "250 calories"** is *data*. §6.3's argument is that
  the layout gives way around a growing number, never the number — so the one
  screen-title-sized figure in the app is left uncapped.

Brendan's call, taken on the evidence: cap the display face, and write the
exception into §6.3 rather than let the code quietly contradict the spec.

### A variation stopped saying it would keep the photo

The old path through the recipe editor said so in its artwork section. The
order review has no artwork section — a chain's bowl is not photographed in
the app — and the sentence went with it, so the variation came back carrying
a picture nobody had been told about. The line is back, and it is looked up
rather than assumed: a variation of an order nobody has photographed promises
nothing.

### Rendered

43 PNGs in `implemented/`, covering 16 of the 36 screens — every one the
redesign changed that is worth holding against its mockup, each at ordinary
text, in the dark theme where the screen has colour to get wrong, and on a
320pt phone at three times the text. The gallery writes every scene it has;
what is committed is the redesign's own screens, because the rest are
pictures of code this branch did not touch.

New this phase: S03 (three ways into a food from inside a meal), S08 (Save
saying what it is waiting for — F01, and the clearest picture in the set),
S14 (essentials lead, the rest folds), S23 (portion-first detail) and S29 (a
menu item logged as itself, no recipe — F15).

### The simulator walk is waiting on one sign-in

The app builds and launches on the iPhone 17 simulator, and stops at its own
sign-in screen: a fresh install clears the session, and `config/local.json`
points at the hosted **dev** project rather than at the local stack, so there
is no credential in the repo that would open it. Entering Brendan's own
password is not something I do, so the §9 walk — create a food from a
backdated lunch, log nuggets with no recipe, build a chain-only bowl, watch a
rejected save name its correction — is one sign-in away rather than done.

What stands in for it meanwhile: those four journeys each have widget tests
that drive the real screens end to end, and 43 rendered PNGs of what they
look like. Neither is the same as holding the phone.

### Not done, and it is not something I can do

The §9 acceptance matrix's manual half: a physical camera, a real label under
real lighting, VoiceOver spoken aloud on a device, and how any of it feels in
a kitchen with one hand. Those are Brendan's.

### One flake, named rather than shrugged at

Two full-suite runs each ended with a single failure in `test/tool`, a
different file each time, and both passed when run alone. The cause is not
the tests: those two spawn `dart run tool/…`, and the subprocess's
native-assets build hook races the parent suite for
`.dart_tool/lib/libsqlite3.dylib` — one process reads the dylib while the
other is still writing it, and dart reports a "truncated or malformed object".
It has nothing to do with this branch and will bite any full run; it belongs
to its own change, with the evidence written down here so the next person to
see it does not start by suspecting their own code.
