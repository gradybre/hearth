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

## Phase E — recovery and honest promises (N04, N06, N07, N08, N20) · not started

## Phase F — one nutrition language (N03, N10) · not started

## Phase G — portions and two new features (N11, N12, N13) · not started

## Phase H — the rest (N14–N19) · not started

## Phase I — fit, acceptance and ship · not started
