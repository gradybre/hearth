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

## Phase B — Today: dividers, summaries, Diary (N23, N22, N09) · not started

## Phase C — plan data integrity (N01, N05) · not started

## Phase D — Copy day (N21 and the follow-up) · not started

## Phase E — recovery and honest promises (N04, N06, N07, N08, N20) · not started

## Phase F — one nutrition language (N03, N10) · not started

## Phase G — portions and two new features (N11, N12, N13) · not started

## Phase H — the rest (N14–N19) · not started

## Phase I — fit, acceptance and ship · not started
