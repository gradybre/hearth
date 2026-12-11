# Nutrition review — implementation progress

The second work packet. The review is
[REVIEW_AND_RECOMMENDATIONS.md](REVIEW_AND_RECOMMENDATIONS.md) (findings
N01–N24), with
[COPY_DAY_AND_MEAL_SUMMARIES.md](COPY_DAY_AND_MEAL_SUMMARIES.md) as the
follow-up on copy day, [SUPERSEDED_VISUALS.md](SUPERSEDED_VISUALS.md) naming
the two mockups that are **not** targets, and
[cheddar-photo-flow/FLOW_NOTES.md](cheddar-photo-flow/FLOW_NOTES.md) as the
worked example for photo creation and rounded label measurements.

It runs on `feat/food-creation-redesign`, after the first packet's 37 commits,
so one pull request carries both with a commit series per feature. Phase order,
the reconciliation against current code, and what each phase owes are in the
approved plan.

**Baseline is the app as it is**, not the mockups. A mockup shows intended
behaviour; it is not evidence that something exists, and it is not permission
to revive a superseded design.

---

## Phase A — the typeface (N24) · done

**The change.** Lora and Inter replace Fraunces and Source Sans 3 everywhere:
headings and food and recipe titles in Lora, body, controls, labels and
numbers in Inter. Both bundled, roman and real italic, licences beside them —
the app works with no network in a kitchen or a shop (§7.1), so nothing is
fetched at runtime. `hearth_typography.dart` is still the only place in `lib/`
that names a family.

Five things came out of it that were not "change two constants":

1. **Sizes are painted sizes.** Lora's cap height is Fraunces' (0.700 em), so
   no serif size moved. Inter's is 0.7275 against Source Sans 3's 0.660, so
   the same number paints a tenth larger. Every sans token is its old size
   times 0.660/0.7275 — body 14.5, label 13.5, metadata 11, the macro readout
   32.5 — and the ink on the page is what it was. The numbers look like typos
   and are not; `hearth_typography.dart` says so at length, because raising
   body back to 16 would quietly enlarge every line in the app.
2. **The one-off sizes too.** Fourteen `copyWith(fontSize:)` overrides on sans
   tokens, mostly the kitchen screens, were missed on the first pass. Cook
   along's Back and Next buttons wrapped onto a second line at 3× and
   overflowed their column by 50 pixels with a keyboard open. All re-derived.
3. **Tabular figures belong to the figures.** Lora's `tnum` widens the space
   glyph, which turned the Today and shopping headlines into "2,100  kcal
   left" and "12  left  to  buy". New `FigureText` puts the feature on digit
   runs only, so a counting readout still cannot jitter.
4. **Inter is wider at the same cap height**, so three places gained a
   wrapped line. The log sheet's confirm view grew past the half-screen it
   opened at and put its own action below the fold — on a 320pt phone it had
   never fitted. The sheet now opens at the height the deepest ordinary
   confirm view needs, and a test asserts the action is on screen.
5. **The macro rings' readout** was clipped at large text — a real defect
   found by the audit rather than caused by it. The figure now steps outside
   the ring when it will not fit inside.

**Density.** Brendan's call (11 December): re-derive the sans rather than keep
Inter at its natural size. Asked because the week view at 3× on a 320pt phone
lost its first calorie figure below the fold. The re-derivation recovered it
and every other fold guarantee; nothing in the app draws smaller than it did.

**Tests.** `theme_test.dart` rewritten around Lora's single weight axis and
Inter's optical-size range, plus a test that the italics are real faces rather
than the engine's slant (a synthetic italic keeps the roman's advance widths,
so comparing them catches an asset that did not load). New
`figure_text_test.dart` (3), `macro_rings_test.dart` (9: no clipping at
1/1.4/2/3× on two phones, and the figure stays full size when it steps out),
`log_sheet_action_visible_test.dart` (2). `cook_directions_layout_test.dart`
now asserts the paragraph's **ink** through `HearthTypography.sansInk`, not its
point size, which is the measure that survives the next change of face.
The render gallery (347 tests, 1133 frames) is green and re-photographed.

Three test-harness fragilities that the typeface exposed were fixed as
mechanisms rather than nudged: `dragUntilVisible`'s fixed budget (now derived
from the live scroll extent), its habit of dragging at a viewport centre that
can be a text field (walks the scroll position instead), and an arrival
landmark that sat below the fold.

**Remaining limitations.**

- `FigureText` is on the three hero readouts. Other screens still set figures
  in plain `Text`, which is correct where the number does not count down.
- The log sheet's confirm action is on screen because the sheet opens tall
  enough, not because the action is pinned. Pinning it is the right fix and
  belongs with N11's portion entry in phase G.
- "Log as eaten · Lunch · Tomorrow" and its neighbours still use centred dots.
  That is N10, phase F.
- Two things only Brendan can check: the faces on the phones' own screens, and
  VoiceOver reading the re-derived sizes.

## Phase B — the diary: dividers, summaries, Diary (N23, N22, N09) · done

**N23 — one line between every pair of meals.** The day drew no section
divider at all; what read as one was each entry row's own bottom border, so a
meal with food in it ended in a rule and an empty meal ended in nothing. Empty
Breakfast ran straight into Lunch. Each section now closes with the same
token, thickness and width as those row borders, the last row in a section
gives its border up so no boundary doubles, and the last section draws none.
Nothing else moved: the compact "Nothing yet" row, the Add actions, the meal
headers, the macro columns and the ordering are untouched.

*Tests:* six, counting painted hairlines from the render tree rather than
named widgets — an empty meal between two full ones, consecutive empties, an
entirely empty day, planned-only, several entries in one meal, and dark mode.
A fix that gave empty meals a divider and left the last row's border alone
would double every occupied boundary, and a test that counted dividers by
name would have passed it.

**N22 — the compact meal header, unchanged.** No code change, which is the
point: the decision to keep it was a sentence in `SUPERSEDED_VISUALS.md`, and
a sentence does not stop a later change. Six tests: name on the left, kcal,
Protein, Carbs and Fat in that order, Add on the right; all four figures for
logged, planned, mixed and uncostable meals; em dashes rather than zeros where
there is no figure; the stacked form at 3× keeping all four as whole phrases.
The expanded meal header the review drew stays unbuilt.

**N09 — Diary, first.** The tab is renamed and leads the section, so Nutrition
opens on the day rather than the recipe library. The route is unchanged, so a
device told to open on Today keeps the path it stored and "open in Nutrition"
keeps meaning the room rather than the tab — nobody sets a preference again.
Four destinations still, and no separate logging tab. Spec §6.2 amended.

The density half: at 3× on a small phone, Log food sat about two hundred
points below a summary that had grown to six lines. Above the reflow
threshold the summary and the action swap places — nothing hidden, nothing
shrunk. Ten tests assert the action is on screen and tappable at 1×, 1.4×, 2×
and 3× on both phone sizes, that the summary is still drawn either way, and
that the summary still leads where there is room for both.

**A real defect found on the way in.** The day header's date menu is 111 by 44
points and had been failing Android's 48-point floor since it became a button
— unnoticed because the shell's tap-target sweep checks whatever Nutrition
opens on, and that was the recipe library. Hand-built controls get no padding
from Material, so it now asks for the higher of the two floors.

**Remaining limitations.**

- About two hundred tests assumed the app opens on the recipe library.
  `pumpHearthApp` takes a `startTab` and each of them names its screen now.
  Honest, but a wide diff: 129 call sites across 24 files, mechanical.
- The hero's own height is unchanged at ordinary text. The review also asks
  for a quieter summary; what is here is the order, not a smaller card, and
  the first meal row still sits near the fold on a 390-point phone.
- "Logged + planned" and "Known meal subtotal · incomplete" still join with
  centred dots. That is N10, phase F.

## Phase C — plan data integrity (N01, N05) · done

**N01 — a copy keeps the serving it was planned in.** `copyDay` carried the
slot, the type, the ref and a servings *count*, while its own single-entry
sibling `copyAsPlanned` carried the serving id. One 170 g pot copied to Friday
arrived as one of whatever the food lists first, and the number on the day was
wrong in the way hardest to notice: "1" still read as "1". Week templates had
the same hole one level deeper — `TemplateEntry` had no serving at all, so a
saved week lost it permanently.

Both carry it now. The JSON writes the key only where there is one, so an
ordinary template serialises exactly as before and two phones' copies of an
untouched template stay identical; an absent or blank id means the default,
never an invented serving. A serving since deleted resolves to nothing rather
than to the first row — the resolver already did this, and it is locked rather
than changed, because a confident wrong number is worse than a visible gap.

*Tests:* nine, including the round trip through the stored text rather than
the object in hand, a template written before the field existed, and a blank
value.

**N05 — a fan-out lands whole or not at all.** Copy day, apply template and
meal-prep assignment each wrote one entry at a time in its own transaction. A
failure on the fourth of six left three meals on two days and nothing on the
third, with no record of which half had happened and a retry that doubled the
half that had. Each is one transaction now, `add`'s own nesting as a savepoint
inside it, and each returns what it created.

That return value pays for the Undo: a copy can land four meals on four days,
and taking it back by hand is four navigations and however many swipes. Both
confirmations carry Undo, and it removes those entries and only those — a
destination day that already had something on it keeps it.

*Tests:* eight at the repository, forcing failure through the id factory
(called once per entry, failing inside the per-entry transaction, which is
where a real write would); three through the UI for the Undo and the picker.

**Remaining limitations.**

- The picker's double-press guard is a lock, not a regression fix. The second
  press was expected to pop the day along with the sheet and does not: the
  sheet's route is still topmost while it animates out. The guard stays —
  two lines against a hazard absent only by timing — and the test says which
  of the two it is.
- `copyDay` and `applyTemplate` changed return type from `int` to the entries
  they created. Three call sites and four tests moved with them; nothing else
  reads either.
- The Undo removes rows through the ordinary soft-delete path every other
  delete in the app uses. Nothing here is new ground for sync.

## Phase D — Copy day (N21 and the follow-up) · done

**The picker knows why it is open.** One range, pinned to the globally
selected date, served all four of the sheet's jobs — copy day, meal prep,
move meal, plan again. Right for three of them; wrong for the one where the
day being acted on and the day on screen are the same only until somebody
navigates. `DayPickerIntent` is how a caller says which question it is
asking, and `dayPickerRange` in `lib/domain/planning/` owns the answer.

**Copy day offers a fortnight from the day after the source.** The source is
never one of its own destinations, is passed in rather than read from the
screen, and the day on screen is read once at open rather than watched — so
midnight passing, or a week view moving the selection behind an open sheet,
cannot redirect a copy somebody is half way through choosing. Nothing is
pre-selected.

**The count moved to the footer**, beside the action: it was next to the
title, which scrolls away exactly when the number is being changed. "2 days
selected" beside **Copy**, "Choose a date to continue" beside the inactive
one, wrapping rather than shrinking at 3×.

**"Choose other dates"** opens the calendar for anything outside the run,
earlier days included — the run is what is likely, not what is allowed.
Dates from either route are deduplicated, sorted and merged into one list;
the source day is refused by both.

**The sheet says what copying does before it is done:** copies arrive
planned, not logged, and anything already on those days stays.

*Tests:* fifteen unit tests on the range (Thursday→Friday, Sunday→Monday
across the week boundary, 31 December→1 January, a leap day, both
daylight-saving nights, distinctness and order); thirteen on the sheet,
four of which hold move meal and meal prep exactly where they were — a
Monday still offers yesterday, move still takes one day, meal prep still
starts from the day on screen and still takes several.

**Remaining limitations.**

- `relativeDay` still joins the date and "tomorrow" with a centred dot in
  the day rows. That is N10's one metadata language, phase F; changing it
  here would make the picker disagree with every other list for a phase.
- "Choose other dates" uses the Material date picker rather than a Hearth
  one. It is reached rarely and by deliberate choice, and a bespoke calendar
  is a screen, not a detail — worth raising before building.
- The copy's confirmation and its Undo were built in phase C; this phase did
  not revisit them.

## Phase E — recovery and honest promises (N04, N06, N07, N08, N20) · done

Seven commits. The theme that ran through all five findings, and was not
the theme the review named: **the app kept saying things it could not
back up.** A promise about allergies the pipeline cannot keep, an empty
library where a failed read happened, a household rule deleted as a side
effect of an edit to one recipe, an exception offered as an explanation.
Each one is a sentence that is wrong rather than a feature that is
missing.

### N04 — all three ways of removing a meal can be taken back · `3cf42a0`

The review named the portion editor's Remove. There were three routes, and
only the swipe could be undone. All three now use the same
removal/restore pair, restoring the exact entry with its frozen snapshot,
portion receipt and date.

The portion editor's Undo needed `ProviderScope.containerOf` held before
the pop: `ref` after a widget unmounts throws, and the editor is gone by
the time the snackbar is tapped.

### N07a — a profile that could not be read is not an empty profile · `a66f2b4`

Reproduced exactly as the review described, and it is the worst defect in
the packet: a read failure fell through to a blank editable form whose
Save overwrote the real profile. With allergies among the fields.

The screen draws no form at all while the read is failing, says so, and
offers Try again — an empty form with a live Save is a way to overwrite
what somebody wrote with nothing.

### N07b — a refused target says which field, above the fields · `dcd9e89`

The review was half wrong here, and the honest version is worth having:
validation **existed**. What was wrong was placement and specificity —
one sentence below the fields, which on a phone is below the fold, naming
no field. `FormErrorSummary` was already the app's answer to this (F01)
and was already in the two editors.

Writing it found something the review did not report: `double.tryParse`
returns a double for `'NaN'` and `'Infinity'`, so a null-only check let
both through into a target. The needs-a-number branch tests
`!value.isFinite` now.

### N08 — an allergy is something Hearth is told, not something it enforces · `a18c697`

The profile said "Never used, whatever a recipe is asked for"; the chat
said "Never uses peanuts". The allergy goes into the generator's prompt as
a hard constraint — `recipe-ai/index.ts` says so in as many words — and
nothing downstream reads the recipe that comes back. The model is
instructed, not constrained.

A reasonable mechanism and a dangerous sentence. Somebody with a real
allergy reading "never used" has been told the output is safe unread,
which is the opposite of what §5.3's review-before-save exists to say.
Both surfaces say what happens, and §5.4 carries the rule rather than the
fix: the profile is an instruction to the model, not a filter on its
output, and no screen may say "never".

### N20 — removing a food from one line is not a decision about the household · `8f305e6`

One unmatch deleted the household's stored rule. The code said why —
there was otherwise no way to be rid of a bad rule from there — and that
was true when it was written. `/food/preferences` lists every remembered
wording with its own Forget now. The justification expired; the behaviour
outlived it.

Two actions now. The narrow one happens; the wide one is offered, because
the rule will fill the line in again next time the recipe is opened and
that should be heard rather than discovered.

### N06 — a saved week that could not be read is not an absence of saved weeks · `ac52bbb`

Five problems in one small sheet. `.value ?? []` made a failed read and
an empty library the same screen; twelve weeks at 3× ran 41 pixels off a
320×568 phone with no way to reach the last; Add reviewed nothing; delete
had neither confirmation nor undo; and the empty state pointed at a
bookmark button that stopped existing when saving moved into the menu.

`putTemplate` is new: it writes a template as given, id included, so a
rename does not orphan the original and an undone delete is the same week
rather than a copy. The restore queues `is_deleted: false` — §7.1 means
an undone delete travels as a statement, not as a tombstone that has
quietly stopped being true.

### N07c — an exception is a sentence for whoever wrote the code · `9c9c36d`

Six surfaces had their own "could not be read". Four printed the raw
exception and none of those four offered a retry, so the only move left
was to quit the app. One `UnreadableNotice` now, saying what failed, what
it means for what you have written, and offering a way to ask again.

Its own tests found a defect in it: at 3× on a 320×568 phone the three
parts are taller than the screen, and every caller puts it inside a
`Center`, which does not scroll. The notice about a failure overflowed by
172 pixels. It scrolls in its own right now.

### N07d — a carefully filled allergy list went in one tap on Cancel · `484890f`

The profile and the targets sheet both sent Cancel straight to
`Navigator.pop()`. Both are guarded now, and the tests caught me making
the mistake `UnsavedWorkGuard`'s own doc warns about: I wired the
profile's Cancel to ask unconditionally, and "a loaded profile nobody has
touched closes on the first tap" failed. A form that asks every time
teaches people to press Discard without reading it.

**Tests.** `restriction_wording_test` (6), `unmatch_scope_test` (4),
`remembering_is_opt_in_test` (+1, 1 rewritten), `saved_weeks_sheet_test`
(7), `saved_week_recovery_test` (5), `unreadable_notice_test` (6),
`profile_guard_test` (4), `targets_validation_test` (+3),
`profile_read_failure_test` (5), `portion_remove_undo_test` (4). Features
and app suites green at +4124.

**Remaining limitations.**

- N06's "unavailable sources" is not implemented as a distinct state. A
  saved week whose recipe has since been deleted still applies, and the
  entry resolves to a missing reference on the day. That is the same
  dangling-reference question N01's missing serving raises, and it wants
  one answer in phase G rather than two.
- N07's "plain-language errors on repair" is not done: the repair screen is
  N14's subject in phase H, and it gets `UnreadableNotice` there rather
  than a drive-by edit now.
- N20's "legacy rows remembered before the opt-in are distinguished and
  reviewable" is not done. Nothing records *when* a rule was remembered,
  so telling a pre-opt-in rule from a deliberate one needs a column. That
  is a schema change, so it belongs with phase G or nowhere.
- ~~The targets sheet's "Set targets" `TextButton` is not hit-testable at
  its centre.~~ **Wrong, and checked rather than carried to phase I.** A
  hit test at the button's centre reaches its `RenderPointerListener`, one
  `TextButton` matches that label, and tapping the button opens the sheet.
  The original failure was that it sits below the fold until
  `ensureVisible` — a fact about the test, not the widget. The test taps
  the button now and says so.

## Phase F — one nutrition language (N03, N10) · done

Two commits. Both findings were bigger than reported, and in the same
way: the review counted the *visible* symptoms and the cause was a
mechanism nobody owned.

### N03 — one place decides what a qualified figure says · `c489c83`

Ten hand-written `≈` and `'about '` literals, as reported. Also three
spellings of **incomplete** the review did not count — `' known'`,
`' (known)'`, and nothing — so two facts had five spellings between six
files.

The package review screen said one fact three times: the `≈` written into
the digits, the basis saying "(approximate)", and an `approximate:` flag
beside them. And that flag reached only the semantics label, so a sighted
reader and a screen-reader user were told different things by one widget.
`Qualify.spoken` now *delegates to* `Qualify.phrase` rather than being a
second implementation that happens to agree.

`QualifiedFigure` holds the distinctions the app was blurring: missing
(`null`) from measured zero (`0`), and approximate (fuzzy) from partial
(short). Caveats accumulate upward through a total, so a scaled,
portioned, summed recipe still says one of its ingredients was an AI
estimate. `NutritionLine` takes digits plus a qualification and asserts in
debug if a caller smuggles a marker into the digits.

`ui_vocabulary_test` had the bug written down as its expectation —
`'about ≈385 calories per can.'`. A test can lock a defect in place as
well as catch one, and that one had been green since it was written.

Two things found while doing it. Routing the logged-details line through
`Qualify` dropped the `×`, which belongs to the unit rather than to a
separator the sentence glues on. And putting `partial` on all four macros
gave "200 kcal or more · P 10 g or more · …" — true and unreadable; the
caveats ride on the calorie figure the macros break down.

### N10 — a centred dot reads as "and also" · `d24a82d`

**"Week pl…"** was not a layout oversight. The header already measured
whether a title fits and dropped the heading when none did. The
measurement used the bare typography token; the painted `Text` resolves it
merged with the ambient `DefaultTextStyle`, which contributes
`letterSpacing: 0.25`. Nine characters is 2.25 points of tracking nobody
counted — measured 221 against a 222-point slot, chose the 45pt role, and
handed the `Text` something 223.2 wide. `maxLines: 1` with
`softWrap: false` paints no overflow stripe and throws nothing, so the
only evidence was a missing "an".

**The light-mode targets sheet** was two correct mechanisms combining.
`InkCard` swaps `Theme.data` for its subtree — the whole reason one dark
card works in both modes. `showModalBottomSheet` captures the launching
context's inherited themes, so a menu looks like what it came from.
Neither is wrong; together they drew the entire sheet in ink on a light
phone. The navigator's own context sits above every card.

**The Day row's chain was only ever spoken.** `_detail` built
"Recipe · planned · 2 servings" and dotted a warning on the end — five
parts — while on screen those are separate lines. A centred dot is read as
nothing, so a screen-reader user heard a run-on where a sighted reader got
structure: the same asymmetry N03 found between `≈` and "about".

**Tests.** `nutrition_qualification_test` (14), `ui_vocabulary_test`
(rewritten, +2), `week_title_truncation_test` (8 — two phone widths × four
text scales, asserting `RenderParagraph.didExceedMaxLines`),
`targets_sheet_theme_test` (2). About 30 assertions moved to the new
wording across 12 files. Full suite green at +7021 ~322.

**Two judgement calls, for the record.**

- "Today · Monday 8 December" became "Today, Monday 8 December". The brief
  rules out comma-separated metadata chains; my reading is that the rule
  targets chains of unlike facts, and that a relative day and the date it
  resolves to are one fact in apposition. Same call in the recipe plan
  sheet. One line in two files if Brendan disagrees.
- I first made that header two lines — better hierarchy, and it pushed the
  food picker off a 320×568 phone, which is what
  `log_sheet_action_visible_test` exists to catch. Reverted. Logging speed
  beats tidiness when they compete.

**Remaining limitations.**

- **The dot sweep is partial and deliberately so.** 109 ` · ` sites exist
  in `lib/`. This phase converted the ones N10 names — logging, the day
  row, saved details, the day picker, the recipe plan sheet — and left the
  thermostat (a different pillar), shopping, and the macro-column
  summaries. A mechanical 109-site rewrite would be unreviewable and would
  touch areas this packet is not about. The remaining count is the honest
  measure of what is left.
- `_nutritionBasis` still joins its macro breakdown with dots — "P 10 g ·
  C 30 g · F 5 g". That is N10's "named macro columns with units", which
  is a layout change to a prose string used in subtitles and semantics
  labels, not a separator swap. It wants doing with the columns, not
  before them.
- The `QualifiedFigure` plumbing reaches `NutritionLine` and the six prose
  builders. It does **not** yet reach the repository layer, so a stored
  `usesApproximatePackageNutrition` boolean is still what travels; the
  caveat set is reconstructed at the edge. Widening the stored shape is a
  schema question and belongs with phase G if at all.

## Phase G — portions and two new features (N11, N12, N13) · done

Three commits. The plan was wrong about the shape of this phase in a way
worth recording, and I made one design mistake the file I was editing had
already warned me about.

### The plan said two migrations. There is one.

N12's batch basis is a fact about the pot, not about a unit conversion, so
it does not belong inside `LoggedPortion` — whose `fromJson` reconstructs
and re-checks the conversion it describes, and would have had to learn
about weights to carry one. It belongs on `MacroSnapshot`, which is a text
column with an `unreadFields` escape hatch built for exactly this.

So the only schema change in the one phase that has any is N13's table.
That halves the risk of the phase rather than changing what it delivers.

### N13 — a pin is personal, and an unpin has to travel · `67427e0`

`schemaVersion` 32 → 33, `BuildInfo.schemaVersion` with it, the v33 dump,
the ten generated migration files regenerated and replayed from every
historical version, `record_migrations.dart` run, and RLS enabled with its
policy in the same migration that creates the table.

**No `is_deleted` column, which is a reading of non-negotiable 3 rather
than an exception to it.** That rule names five tables and requires a soft
delete on each, on the grounds that an absence cannot travel. That is true
of a table pulled by changed-since, which is every table it names. This one
is fetched whole, like `recipe_favorites` and `recipe_collections`, so
absence is a positive signal and does travel.
`supabase_remote_gateway.softDeleteTables` already records why those two are
deliberately outside that set: a flag as well would be a second mechanism
for the same fact, and the two would eventually disagree about which row is
gone. `pinned_food_sync_test` is what owes that reading its proof, and §7.1
now states both mechanisms rather than leaving the second one as a comment
in one file.

**I wrote the reconciliation as a blind replacement first.**
`replaceFavorites` is not one, and says why: "dropping that exception would
undo a heart tapped on a train before it reached the server." A pin made
offline has no row on the server, so its absence there is silence rather
than a removal. The version that shipped keeps both of that function's
exceptions — the pending write, and skipping a pin whose food this device
has not got, which would otherwise take a whole sync pass down on a foreign
key.

The privacy guard is executed rather than asserted, because the policy is
the only thing keeping one person's pins out of the other's list: a partner
in the same household cannot read, change, unpin or pin on your behalf, and
a pin can neither name a food from another household nor be reassigned. 23
guards pass against a fresh reset. Writing that guard turned up two facts
about the test database — `households` needs an owner, and the suite is one
run per reset because later blocks use fixed emails — so the new block
builds its households out of real signups and keys its users by UUID.

### N13's visible half, and a snackbar this sheet cannot deliver · `ee40940`

The pinned section sits **above** recents, since the whole point is a food
that stays reachable after it drops out of them. Each row logs in one tap
through `_logAgain`, reached by synthesising a `RecentLog` from the pin.
That is reuse rather than laziness: `_logAgain` already resolves which
serving a count counts, recomputes macros from the current library, and
says plainly when the serving a portion counted has been deleted — and a
pin outliving its serving is the *expected* case, because `upsert_food`
rewrites every serving row on each save.

**The mistake.** I gave Unpin an Undo snackbar. It is unreachable: the log
sheet is a modal route, so a snackbar raised from inside it draws behind
the sheet and the tap lands on the sheet. The file already said so about
its own Remove — "no undo on this route, because the restore behind Undo is
wired to the swipe" — and I had read that comment earlier the same day. The
row now stays where it was, says "Skyr unpinned. The food is still in your
library." and carries Undo itself, which is both reachable and where the
eye already is. The pin confirmation went the same way: the button's label
reads "Pinned to the top of this sheet. Unpin", because the snackbar that
would have said it was behind the sheet too.

### N12 — the measured pot · `ee40940`, `(this commit)`

`CookedBatch` is pure Dart: two weights and the yield the recipe had at log
time, which is the denominator the stored count was derived through. A
rescale tomorrow cannot reach it.

**The batch weight is the cook's.** Nothing offers to sum the raw
ingredients, and the field says so on screen: water leaves a braise and
enters a risotto, so a derived yield would be a confident wrong answer
about the number that decides the whole portion. Servings stay the default,
behind a disclosure, and closing it drops the weights rather than keeping
them invisibly — a hidden basis still deciding the portion is not something
anybody can debug from a kitchen.

A corrected portion keeps the pot as invalidated evidence rather than
deriving a gram figure nobody weighed, by the same mechanism and the same
key a stale portion receipt uses. Writing that turned up a hole I had just
made: `CookedBatch.fromJson` would have parsed the invalidated record
perfectly well and revived it. `LoggedPortion.fromJson` has that guard;
this one now does too, with the test that would have caught it.

### N11 — the amount and its unit in one phrase

The field read "Portion" with "1" in it while "170 g" sat somewhere else,
which asks the reader to work out that the one means one of those. The
label is now "Amount" and the unit's own words sit immediately right of the
number, in the same row: "1  170 g pot", or "125  g" for a raw weight.
`Flexible`, so a long serving label at three times the text does not push
the plus button off a small phone.

The "Serving: 170 g pot" line that used to sit above the field is gone with
it. It existed for the same reason — "1" on its own could be a slice, a
loaf or 100 g — and the unit beside the number answers that where the eye
already is. Two readouts of one fact is one too many on the screen that has
to be fast. The chip row stays: a chooser and a readout are different
things, and what N11 objected to was the readout being absent.

### The cheddar contract, as tests

`cheddar_contract_test` holds the walkthrough's five promises: 28 g is the
basis and the printed wording survives; ¼ cup inherits the approximate
qualifier while the weighed 28 g does not; the whole bag is derived from 40
stated servings and says so, rather than from dividing the rounded package
weight (which would silently redefine the serving as 28.25 g); a measured
ounce stays 28.349523125 g and is neither the label's rounded 28 nor a
fluid ounce; and 40 × 28 = 1,120 g against a stated 1,130 g and a 2.5 lb
that is 1,134 g does not block a save.

### Spec amendments, in the same change

§12's lifted list gains the cooked-batch weight, with a sentence
distinguishing it from the leftovers tracking that stays deferred. §5.6
gains the weighed-portion rule and the pinned-foods rule. §7.1 gains the
two deletion mechanisms and the rule that each table uses exactly one. §4
gains the `pinned_food` table, pinned foods in the sharing model, and what
else the frozen snapshot now carries.

### Tests

`pinned_food_store_test` (7), `pinned_food_sync_test` (8),
`pinned_foods_flow_test` (7), `cooked_batch_test` (10),
`cooked_batch_snapshot_test` (10), `cooked_batch_flow_test` (6),
`cheddar_contract_test` (12), `portion_amount_reads_as_amount_test` (2).
The harness gained a `pinnedFoods` parameter that writes real rows rather
than overriding the provider, so the store, the repository and the user
scoping are all under test.

**Three test traps, all mine, all recorded because they will recur.** A
`ListView` builds lazily, so the confirm button below the weigh fields does
not exist for a finder until the list is dragged to it —
`scrollUntilVisible` does not help either, because its own scrollable
lookup cannot resolve a single target inside a modal sheet. `SweepTools`
sweeps the screen *behind* a modal, so a control inside the sheet needs its
own drag. And a 320-point phone at three times the text renders neither the
nav label nor the day screen's Add button without scrolling to them.

Two of my expectations were wrong rather than the code: the app writes 1.5
as "1 1/2", which §5.6 requires, and a pin cannot reference a missing food
locally because the foreign key forbids it — the real case is a
soft-deleted food, which is how Hearth deletes.

### Remaining limitations

- **Weights are grams only.** N12 says "grams or ounces eaten". The field
  takes grams and labels itself in grams, which is honest but half the ask.
  An ounce entry wants the same unit chips the food portion path already
  has, and that is N11's menu work rather than another field here.
- **N11 is the entry field, not the whole finding.** The amount and unit now
  read as one phrase. "Common choices visible, rare units in a menu" is
  untouched: every unit this food can answer is still a chip in one row.
  The missing weight/volume bridge already explains itself and offers to add
  the serving information (Phase E), so that half of N11 was already true.
- **`_nutritionBasis` still joins its macros with dots** — "Per serving ·
  200 kcal · P 16 g · C 32 g · F 2 g". Recorded in Phase F as N10's
  named-macro-columns work, and still waiting on it.
- **The migration is not pushed.** Local only. `20261210120000` from the
  first packet is local-only too, so a dev push carries both. Prod is the
  phones and gets a `tool/backup_prod.sh` dump first, at release — not in
  this branch.
- Two Phase E limitations were deferred here because they needed a column:
  N06's unavailable sources and N20's legacy pre-opt-in rows. Neither is
  done. The column this phase added is for pins, and widening either of
  those is its own additive change rather than a rider on this one.

## Phase H — the rest (N14–N19) · done

Two commits. Three of the six findings turned out to be half-built already,
which changed what the work was rather than how much of it there was: the
useful half of this phase was finding which half was missing.

### N14 — the receipt leads with the answer

The repair screen was already grouped by impact — recipes with gaps, foods
that cannot be logged, foods that never stated the three optional
nutrients — so N14's grouping ask needed nothing. The receipt was the real
finding. It opened with "Nutrition details", the title, "Per serving", a
yield paragraph, a scaling paragraph, a multiplier paragraph and an
approximate-package note, and *then* the number.

It now opens with the basis and the yield as two labelled facts, says what
is missing as a count, and offers the route to the fix from there. The
count is `missingCount`, derived from the two counts either side of it so
it cannot drift. The vocabulary is behind "How this was worked out", which
is one tap and still exact.

The action is absent in the editor, because the ingredient list it would
open is already behind the screen. It is also absent when nothing is
missing: an action that cannot help is noise on a summary.

### N15 — what the numbers are, and whose they are

"Weekly targets" described daily figures. The heading says "Daily targets"
and "Applies to December 7 – 13" is its own line.

**A reference target now says it is one.** `MacroTargets.hasOwnTarget` has
answered this since the optional nutrients were added, and nothing read
it — a 28 g fiber bar looked identical whether Brendan chose 28 or the FDA
did. `MinorProgress.isAuthoredTarget` carries the answer to the widget,
which has the resolved target and no longer knows where it came from.

N15's other two asks were already true: blank optional fields say they mean
the Daily Values, name the three figures, and distinguish the floor from
the two budgets; and the Day summary already has a visible targets action.
Phase E's N07 work had covered the first and the day card the second.

### N16 — the figure you can weigh

`PackDisplay` already led with the purchase count where a package was
known, from the first packet. The gap was everything else.

A 227-gram need printed itself **8.01 oz** and a 1,600-gram one **3.53
lb** — exact, and two decimal places of a figure nobody can weigh out.
`QuantityFormat.forShelf` takes the conversion noise off, rounding to the
nearest tenth rather than up, because a tenth of a pound is 45 grams and
overstating a need is as wrong at the counter as understating it.
`formatAsAuthored` is untouched: a 14.5-ounce can is not a 15-ounce can,
and that precision is the shop's own word.

**Writing it turned up two bugs of mine**, both caught by the tests rather
than by reading: a hundredth of an ounce rounded to a bare zero, reporting
the opposite of the truth, and a rounded thousand grouped its digits while
an exact one did not — two spellings of the same shelf.

The row's context was a ` · ` chain. A comma chain in its place would read
no better, which is what the brief says: "added by hand, recipes call for 2
cans, have 1 lb" is three unrelated statements wearing one sentence. Each
has a line now, and a screen reader still hears one sequence, which is the
one place a chain is the right shape.

"Build from the plan" previews what it will replace and what it will keep,
with counts. It has always said *which* half survives; it could not say how
much of each there was, and "replaces what the plan put here" reads very
differently against two lines and against twenty. And a weight with no
known package offers to record one, from the sheet that answers "how much
do I buy" — which is where you find out it was missing.

### N17 — the trouble, where the work happened

`SyncStatus.hasProblem` existed and no screen outside Settings read it.
`SyncTroubleNotice` now sits above the day and above the shopping list, and
says nothing at all when everything is fine: a healthy-state banner on
every screen is furniture people learn to look past, which is how the
unhealthy state gets looked past with it.

Two states, because they ask for two different things. **Queued** is quiet
and offers no button — there is nothing to do, and a button would make a
normal state look like a fault. **Stopped** is persistent, names the
consequence ("the other phone has not got them") and routes to the existing
recovery screen. Nothing will resolve that on its own, which is exactly why
going quiet about it is the wrong answer.

The notice is a notice and not a gate: §7.1 is explicit that offline
logging is never blocked, and a test holds it.

### N18 — controls that say what they are

Four icon-only actions in a row. A tooltip is not a label: it wants a hover
nobody does in a kitchen, or a long press on the control you were trying
not to press. Finish and Ingredients carry their words; Start over and the
view toggle moved into a menu whose entries carry theirs. Everything but
Finish folds in at twice the text or under 400 points, because a clipped
action is worse than a menu entry that is spelled out.

The batch yield is in the app bar under the recipe's name. **I put it in
the body first and it cost 89 pixels**, overflowing the step card on a
320-point phone; my second attempt put it in the progress line and knocked
"Step 1 of 3" off the centre a test was holding. The bar was the answer: a
cook-along cooks the whole batch, the yield is the number every later
decision divides by, and the bar is what names the recipe being cooked.

Finishing offers a portion rather than assuming one. Nothing here has ever
marked a planned portion eaten, so what was missing was the offer — the pot
is in front of you and this is the moment you know what you took out of it.
Which meal is asked rather than guessed, through the chooser a usual order
already goes through: a pot finished at four could be tonight's dinner or
tomorrow's lunch, and the clock cannot tell which. Declining is one tap, a
swipe away counts as declining, and the sheet it opens is the ordinary log
sheet, so N12's weighed batch comes with it.

### N19 — a way in, not a questionnaire

A dismissible card on the day: log something, save a food you eat often,
and two steps that say "Optional" on their faces. No tick boxes — four
unchecked boxes would read as four debts — and no starter content, because
a library seeded with foods nobody eats is worse than an empty one: every
search has to get past it for ever.

It also says the thing nothing else on that screen says: the library is
shared with the household and the diary is not. That distinction decides
what a partner sees, and finding it out by accident is how somebody logs a
week of meals believing the other person can read them.

**It sits at the end of the day, below the meals, and that took three
attempts.** Above the header it pushed Log food off a 320-point phone at
ordinary text. Below the summary it pushed the "Meals" heading off instead.
Both break N09's own promise about what this screen shows without
scrolling, and both were caught by the full suite rather than by looking —
55 failures the first time, almost every plan test, because a card about
how to use the screen was in the way of using it. Its first step reads "any
meal above", which at the end is literally true.

The dismissal is device-local, like every other preference in that store.
The second phone to be set up has its own first use, and a card the other
person dismissed is not the same thing as one you have read. It is a
dismissal rather than a "completed onboarding" flag because nothing in it
has to be done, and a step skipped is not a step owed.

### Tests

`shelf_figure_test` (8), `shelf_clarity_test` (7),
`sync_trouble_where_it_happens_test` (7), `getting_started_test` (7), six
new tests in `recipe_nutrition_receipt_test`, six in `cook_along_test`, two
in `minor_nutrient_bars_test` and one in `repair_queue_screen_test`.

**One existing test was passing for the wrong reason**, and taking the dot
out of the progress line exposed it. "Is centred over the step" pumped the
focused view, where a full-width `Text` with `TextAlign.left` reports its
*box* centre as the screen centre whatever the glyphs do. The `Wrap` that
replaced it shrink-wraps, and the artefact went with it. There are two
tests there now: the all-steps header is centred, and the step card's is
left-aligned, which is what `_Progress` has always documented.

**The finish sheet I added overflowed by 446 pixels**, at 3× text on a
320-point phone, putting "Not now" off the bottom — a sheet offering a
choice showing one half of it. The full suite found it, through the meal
actions test, not the cook-along suite that owns the screen: my own
harness put the text scale around `home`, and a modal sheet is a route
built from the Navigator's context, so every sheet in every cook-along test
had been rendering at 1× whatever the test asked for. The scale is above
`MaterialApp` now and the sheet scrolls.

Three test-mechanics facts worth keeping: an open popup menu's barrier
covers the app bar, so a test that opens the menu and then taps a bar
button dismisses the menu instead of acting; a popup dismisses over several
frames, so one `pump` leaves it over whatever comes next; and
`find.byType(PopupMenuItem<Object?>)` cannot name
`PopupMenuItem<_CookAction>`, so an entry with a private value type has to
be found by predicate.

### The dot sweep

Phase F left 109 ` · ` sites. This phase closed eight more where it was
already editing: the fiber coverage qualifier, the serving basis, the
contribution basis, the repair screen's brand, the targets action's two
labels, the shopping row's context chain and cook-along's progress line.

### Remaining limitations

- **The ` · ` sweep is still not finished.** Fewer sites, same standing
  limitation, and it is not a defect in any one screen — it is a change to
  every screen, which wants its own pass rather than a rider on six
  findings.
- **N16's Walmart explanation is untouched.** "Explain why a line remains
  outside Walmart handoff without repeating a long paragraph on every row"
  is about the export review, not the list, and the export sheet's wording
  was not read in this phase.
- **N14's "Improve future logs" split was already correct** and is
  unverified by a new test — the existing contributor tests cover it, and I
  did not add one for a thing I did not change.
- **The getting-started card hides itself above three foods.** A judgement:
  one food saved is not the same as having found your way around, and a
  household six months in should never see it. Four is arbitrary and the
  dismissal is the real control.

## Phase I — fit, acceptance and ship · done but for the device walk

### The four requirements that came with the packet

Checked against the rendered screens rather than against the code.

1. **The compact meal headers are preserved.** `today.png`: meal name left,
   `kcal / Protein / Carbs / Fat` columns alongside, Add right, and the
   planned / logged / incomplete distinctions intact. The superseded
   expanded mockups were not built.
2. **One divider between adjacent meal sections, empty ones included.**
   `today-first-use.png` shows the rule between an empty Preworkout and an
   empty Breakfast, with the compact "Nothing yet" rows and Add actions
   unchanged.
3. **Font option 2 throughout.** Lora on every heading and title, Inter on
   body, controls, labels and numbers, both bundled. Checked at 1×, 2× and
   3× on 320 and 390, light and dark, and on desktop; one clipping defect
   was found this way and fixed.
4. **Multi-date Copy day, starting the calendar day after the source**,
   with Move meal left alone — Phase D, and its regression tests sit
   against exactly that distinction.



### The gate

`dart format`, `flutter analyze` clean, the full suite with the JSON
reporter, then `dart run tool/check_suite_coverage.dart` — which is the
only thing that proves the local run was not silently partial, and the
reason a green `flutter test` on this machine is evidence about part of the
suite rather than about the suite.

### The pictures

The render gallery writes to
`docs/reviews/2026-12-10-nutrition/implemented/` with `HEARTH_RENDER=1`
and `HEARTH_RENDER_DIR` pointing there. **They are not committed.** One
pass is 56 MB of PNG, against about 1 MB for the packet's own reference
images, and `.gitignore` already carries a note about a `git add -A` that
committed the gallery's run report by accident. The pictures stay on disk
to be looked at; anything worth keeping gets chosen and added by name,
which is Brendan's call rather than mine.

**Forty-one tests across seven files held finders this packet invalidated**,
and none of them were in the suites that own the screens. N18's labelled
controls accounted for most: `byTooltip('Ingredients')`,
`byTooltip('Start over')`, `byTooltip('All steps')` and
`byTooltip('Finish cooking')` were each read by a test in another feature's
file, and one read Start over's disabled state off an `IconButton` that is
now a menu entry. N18's progress line accounted for eight more, which
asserted `'Step 2 of 2  ·  1 done'` as one string where there are now two.

Two were not finders at all. `compact_day_summary_test` collapsed the
nutrition card and then looked for a control the shortened list no longer
built under an unmoved scroll position — the mirror of a trap whose comment
is already in that file, three lines above, about the expansion. And the
`'Full recipe · 6 servings'` sites were two more of the dot chain.

**And the picture found a defect the tests had not.** At 3x on a 320-point
phone the card's heading read "Gettin / g / starte / d" — the dismiss
button took enough of the row that the heading had less width than its own
longest word, so the paragraph broke inside it. Nothing failed, no overflow
was thrown, every assertion passed; it simply could not be read. The
heading takes the row to itself past the same threshold the portion stepper
and the batch weight field use, and a test now measures the heading against
the card rather than asking whether it exists. This is the argument for
rendering the screens rather than only asserting about them.

**The gallery had no picture of a first use**, because every scene it draws
is a household months in — which is exactly the state the getting-started
card hides itself in. Three `today-first-use` scenes and a
`getting_started_render_test` that scrolls down to the card now cover it.
Writing the second one cost a hang: `loadIconFont` in the test body never
completes inside a widget test's fake async, and belongs in `setUpAll` the
way every other render file already has it.

Two render tests held strings this packet changed, and both were found by
running the gallery rather than by reading: the receipt's
`'Serving basis: 1 can · 400 kcal'`, which N14 split into two lines, and
cook-along's `byTooltip('Finish cooking')`, which N18 gave a word to. The
second now photographs the finish offer on its way past, which is a
picture the packet asks for and nothing else was taking.

### The ten acceptance tasks

Where each one is held as an automated test. **A green test here is not the
walk** — the review asks for these with real foods on a real phone, and
that half is below.

| # | The task | Held by |
|---|---|---|
| 1 | Log a frequent food from a cold launch | `pinned_foods_flow_test`, `log_search_contract_test`, `log_action_reachable_test` |
| 2 | Create a missing food from lunch and come back to that meal | `create_from_a_meal_test`, `add_a_food_from_a_meal_test` |
| 3 | A 14.5 oz can, a volume serving, an approximate per-container count | `label_package_round_trip_test`, `package_log_test`, `log_serving_units_test`, `shelf_figure_test` |
| 4 | Homemade without restaurant results; a Chipotle bowl; nuggets direct | `picker_scope_test`, `future_restaurant_test`, `unavailable_meal_logging_test` |
| 5 | An invalid field below the fold, a half-entered package | `targets_validation_test`, both `refused_save_says_why_test`s, `food_draft_test` |
| 6 | A non-default serving through copy and template | `copy_day_range_test`, `move_and_copy_test` |
| 7 | A multi-day addition failing midway, retried and undone | `copy_day_undo_test`, `log_state_undo_test` |
| 8 | Correcting an old log after the food changed | `frozen_basis_test`, `logged_portion_correction_test`, `cooked_batch_snapshot_test` |
| 9 | Offline, edited elsewhere, reconnected | `sync_trouble_where_it_happens_test` covers the *notice*; the round trip is a live test |
| 10 | All of it at 320×568, 2×/3× text, keyboard, VoiceOver | the a11y sweeps and `flow_sweep_test` cover size and text; see below |

Task 9's round trip and task 10's VoiceOver are the two the suite cannot
reach at all, and both are named below rather than counted here.

### Still Brendan's to check

- **The simulator wants one sign-in I cannot perform.** Everything behind
  it is unverified by me on a device.
- **Physical-camera label reading**, which is the cheddar flow's real
  input and cannot be exercised from a test.
- **Two-device sync**, including N17's stopped state against a phone that
  genuinely cannot reach the server.
- **Native VoiceOver.** Semantics labels are asserted throughout; what
  VoiceOver actually says in order is not the same claim.
- **Nothing is pushed.** No CI has run on this branch, no dev push has
  happened, and `/ship` has not been invoked — all three are his word, not
  mine.

### Remaining limitations across the whole packet

- **The ` · ` sweep is unfinished: 100 sites left**, down from Phase F's
  109. F, G, H and I closed the ones they were already editing. The
  remainder is spread thin — seven in the log sheet, seven in menu import,
  six each in match review and the food archive, five in the food editor,
  and a long tail of ones and twos — which is why it wants its own pass
  rather than a rider on somebody else's finding: it is a change to every
  screen, and each one needs its own judgement about whether the facts are
  one statement or several.
- **Two migrations are local-only**: `20261210120000` and
  `20261211090000_pinned_foods.sql`. A dev push carries both. Prod is the
  phones and is not on this prompt's authority.
- **"Today, Monday 8 December" keeps its comma**, in `day_screen.dart` and
  `recipe_plan_sheet.dart`. My reading is that the brief's rule targets
  chains of unlike facts, and a relative day in apposition with its date is
  one fact said twice. One line in two files if he disagrees.
- **"Choose other dates" uses Material's calendar.** Whether it should get
  a bespoke Hearth one was raised in Phase D and never answered.
- **N16's Walmart explanation is untouched** — it belongs to the export
  review sheet, whose wording this packet did not read.
