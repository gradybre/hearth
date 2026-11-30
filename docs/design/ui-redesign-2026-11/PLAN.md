# UI redesign, November 2026 — survey and staged plan

The brief is the two mock-ups beside this file:

- `mobile-home-today-recipes.webp` — Home, Today, Recipes on a phone.
- `desktop-recipes-detail.webp` — sidebar / list / detail on a desktop window.

They sharpen §6.1 rather than replace it. Nothing below is built yet; this is
the plan put to Brendan before writing code, per CLAUDE.md.

---

## 1. What the survey found

> **SUPERSEDED, 29 November 2026.** The two claims below are the central
> finding of this survey and both are wrong. They were arrived at by reading
> the token file and looking at the boards, rather than by measuring the
> boards — which is exactly why the handoff opens by demanding the palette,
> the type and the spacing be measured again from the pixels, and says in so
> many words that a prose design proposal does not complete the assignment.
>
> The palette was **not** the mock-ups' palette. `#ECE2D0` is close to board
> B's desktop *sidebar*, not to its page; the page is `#FAF1E5`, the palest
> thing in the picture. Three type roles were off their measurements and
> moved. And it **was** partly a re-skin: seven colour roles were re-aimed or
> added, and several existing ones changed value, the ground and the accent
> among them.
>
> What survived: Fraunces and Source Sans 3, the 4pt grid, and dark mode as a
> first-class concern. See `reference_measure_test.dart`, which now holds
> every shipped role against the pixel it came from, and `REACHABILITY.md`
> beside this file.

**The token layer is already right, and that is the good news.** The palette in
`hearth_colors.dart` (`#ECE2D0` ground, `#2A211A` cocoa text, `#9A410C`
terracotta) is the mock-ups' palette. `hearth_typography.dart` already runs
Fraunces for titles with the optical-size axis tracked, and Source Sans 3 with
tabular figures for data. Spacing is a 4pt grid with gentle radii. Dark mode is
a first-class concern with its own reasoned ramp.

So **this is not a re-skin. It is a composition and hierarchy change**, and the
tokens mostly already exist to pay for it.

Rendered the current UI through the gallery
(`HEARTH_RENDER=1 flutter test test/render --tags render`) and compared screen
by screen. The gap:

| Area | Today | Template | Size |
|---|---|---|---|
| Palette / type / spacing | as specified | same | **none** |
| Today summary | light "Daily totals" card, flat; the headline figure is the same weight as the macro lines | dark cocoa card, huge serif "850 kcal left", progress bar, one support line, "Nutrition details ›" | **large** |
| Today logging | a small `+` per meal slot | a full-width terracotta `+ Log food` above Meals | **medium** (success-bar relevant) |
| Today meal rows | one card per entry; check icon, kcal, overflow menu | slot label in accent, dish in bold, "✓ Logged" / *Planned* + outlined `Log` | medium |
| Today chrome | Day/Week control stacked above the title | Day/Week beside the title; `‹ Fri, Nov 27 ›` stepper | small |
| Recipes filters | four outlined rect chips wrapping to two rows | underlined tabs (phone) / filled pills (desktop) | medium |
| Recipes rows | no thumbnail unless the recipe has one; four-up macro line | sketch thumbnail throughout, one photographic hero card | medium |
| Recipes add | FAB floating bottom-right | outlined `+ Add` beside the heading | small |
| **Desktop** | sidebar + one 820pt column; the right half of a 1280pt window is empty paper and the FAB sits alone in the far corner | sidebar + list column + detail pane | **large** |
| Sidebar | Home / section / tabs / Settings — already the template's structure | plus wordmark and pot mark at the top | small |
| Recipe detail | photo, title, Cook + outlined actions, scale control, ingredients | same parts, re-laid: action row with vertical rules, servings stepper beside the Ingredients heading, right-aligned quantity column | medium |
| Home | four equal section cards + a footer sentence | one hero (illustration, serif title, strapline, primary action, link) + compact secondary rows + italic footer | **large** |
| Illustrations | none exist | pot mark, hero pot, cottage sketch | **new assets** |

The desktop screenshot is the one worth looking at: the layout is correct by
the letter of §6.2 and still wastes half the window.

## 2. Things that are already in place and should be reused

- **`SketchIcon` + `RecipeIcon`** (`lib/domain/recipes/sketch_icon.dart`) is a
  whitelisted stroke-only SVG subset parser that discards the document's
  colours and takes one from the theme. The small sketch thumbnails the
  mock-ups put in list rows are this, already built — the gallery fixtures
  simply have no icons, which is why the rendered rows look bare.
- **`RecipePhoto`** gives the photographic hero card; it renders nothing when
  there is no photo, so a hero treatment has to degrade to the sketch.
- **The sidebar** already puts Home at the top, the section name under it,
  tinted icon nav, and Settings pinned below the tabs — the template's
  left column, minus the wordmark.
- **`HearthLayout.readingWidth` / `launcherWidth`** already exist as the
  single place column widths are decided.

## 3. Spec conflicts to settle before building (do not decide these alone)

1. **§6.2 says the home screen lists sections as cards, and carries no live
   data.** The template makes Nutrition a hero and demotes House to a row, and
   puts `+ Log food` on it. The button is an action, not live data, but it does
   wire the home screen to Nutrition's logging route — the coupling §6.2 exists
   to prevent. Doing it cleanly means the registry gains a per-section primary
   action, and §6.2 is amended in the same change.
2. **The template's filter bar drops "Recent" and "Eaten out" and adds "All".**
   That is a loss of two controls, not a restyle. Proposal: All / Favourites as
   the underlined tabs, Recent and Eaten out folded into Filters.
   **Settled: keep both.** Eaten out is behind Filters; Recent stayed in the
   row, because sort is not a narrowing — see PR 3 below.
3. **The template's recipe rows carry no macro line.** The app shows
   `kcal · protein · carbs · fat · partial` per row. Dropping it to match the
   mock-up loses data from the library view.
   **Settled: it stays.**
4. **§12** — nothing in the templates appears to lift a deferred item. The hero
   photo is §5.2 and already built; step/gallery photos stay deferred.

## 4. Spelling — a pre-existing inconsistency, surfaced

The templates read "Favourites" and "chilli". The app's **user-visible copy is
already mixed**: four quoted strings say "Favourite", five say "Favorite"
(`recipe_filter_bar.dart` says Favourites; `food_archive_screen.dart` and
`export_review_screen.dart` say "Favourite recipes" keyed off `favorite_*`
ids). `Fibre` appears in fifteen places in `lib/`, and PR #136 renames it to
"Fiber". After #136 lands the app will say "Fiber" and "Favourites" on adjacent
screens.

This wants one app-wide decision, and it wants its own PR — a copy sweep mixed
into a layout change makes both unreviewable. Identifiers and database ids stay
American either way; this is about displayed text only.

## 5. Illustrations — new assets, and a decision

`assets/` holds two fonts and one app-icon source. The pot mark, the hero pot
and the cottage sketch do not exist, and the mock-ups' art is clearly rendered
raster line art.

Three ways to get them, in the order I would pick:

- **(a) Build the seam now, art later.** An `AppSketch` widget that renders
  nothing until given something, wired into Home and the sidebar. The redesign
  lands without being blocked on art, and the art drops in as one small change.
- **(b) Hand-authored vector paths** in Dart, drawn with a `CustomPainter` and
  coloured from tokens. Theme-correct in both modes, crisp at any size, no
  binary in the repo, no licence question — and visibly simpler than the
  mock-up's rendered art.
- **(c) Committed raster assets** matching the mock-up exactly. Needs a source
  Brendan is happy with, a licence note, and light/dark treatment.

Generating this art is not something to do quietly, so the plan assumes (a) and
leaves (b)/(c) to Brendan.

## 6. Staged plan — five PRs

Ordered so the success-bar screen moves early and the riskiest structural
change stands alone. Each is independently reviewable and shippable.

### PR 1 — Tokens for the inverted surface, and Today's summary card
Add the token pair the dark cocoa card needs (`inkSurface` / `onInkSurface`,
cocoa + cream in light, a lifted warm-dark in dark so it still reads as a card
against a near-black ground), plus the serif hero-readout role and the accent
slot-label role. Rebuild `_RemainingCard` as the template's card: "N kcal left"
as the headline, progress bar, "X of Y kcal logged", "Nutrition details ›".

**Done.** It landed as `HearthColors.ink()` — a whole palette rather than two
tokens, handed to the card's subtree through `HearthTheme.ink()` so the rings,
the bars and the buttons inside recolour without an `onInk` flag threaded
through widgets that are also drawn on paper. `contrast_test.dart` runs the
ink palette through every assertion it runs the other two through.

Four things the build turned up that the survey had not:

- **The hero is the collapsed view only.** Expanded is §5.6's approved rings,
  and the calories ring is one of them, so a headline above it would be the
  same figure twice under the same `macro-total-calories` key — two controls
  for one fact. Collapsed is the default and the state the templates draw.
- **At three times the text the headline is abandoned, not shrunk.** 34pt is
  102pt there; even dropping it to the section-header role left the day's
  figures off the bottom of a 320×568 phone, which
  `readable_plan_integration_test` exists to catch. Past the card's own
  compact rule it falls back to the one-line readout §5.6 approved.
- **The §6.3 contrast sweep caught a real bug and then a real gap.** The bug:
  text built above the card's theme took paper tokens onto cocoa — "Nothing
  logged yet" at 2.09:1. The gap: the sweep sampled a label's whole box
  including the part a scroll viewport clips away, so a cream ring label
  correctly drawn on cocoa was measured against the cream page behind the
  fixed chrome. It now measures only the painted part.
- PR #136 merged while this was in flight; the branch is rebased onto it.

### PR 2 — Today: logging speed
Primary `+ Log food`, meal-slot rows in the template's shape, Day/Week beside
the title, the date stepper. The screen the success bar is measured on.

**Done**, in two parts. The button and the slot rows landed first; the chrome
— Day/Week beside the title and the centred stepper — followed as PR 2b,
because it touches `PlanScreen`, `WeekScreen` and `PlanDateHeader` together
and wanted its own diff.

What PR 2b turned up:

- **The two halves were never in the same widget.** The control was fixed
  chrome drawn by `PlanScreen`; the title and the date are drawn by
  `PlanDateHeader`, inside each view's own scroll view. That is why the
  templates' first row did not exist. The control moved into the header,
  each view passes its own, and `PlanScreen` is now the switch between the
  two and nothing else.
- **It scrolls away now, and that is the point.** A pinned band cost a row
  of the fold on the screen U01's promise is measured on, and it left the
  date stepper — which has always scrolled — sliding out from under a
  control that did not. The header is one block.
- **The stepper balances rather than centring by arithmetic.** Two buttons
  each side, so an `Expanded` between them puts the date in the middle of
  the row. Hearth has "go to today" and a copy that the templates never
  thought about; neither is given up to match a picture, and both sit
  inside the arrows.
- **The segmented control lost its icons.** They were decorative — both
  segments are labelled — and they were 44 points of its width, which is
  exactly the difference between the control sitting beside "Wednesday" on
  a 390pt phone and dropping onto a line of its own under it.
- **A semantics bug the move exposed.** The date's `Semantics` had
  `container: false`, so its label was merged into whatever enclosed it.
  That worked while it wrapped the header's whole left-hand column and
  stopped working the moment it wrapped one `Text` inside a `Row` — the
  full date was announced by nothing at all. It is its own node now.
- **The sweep helper could only look one way.** `SweepTools.bring` dragged
  down the list until it found something; a header at the top of a lazy
  list has been disposed by then, and dragging further down never finds it.
  It jumps back to the top and searches again.

### PR 3 — Recipes library: the chrome
Filter tabs and `+ Add` beside the heading. Brendan's answer to §3.2 and §3.3
was to keep both: nothing is dropped, so Eaten out moved behind Filters with
the other narrowings rather than off the screen, and the per-row macro line
stays.

**Done**, and split: the rows (sketch thumbnails throughout, the hero card)
are PR 3b. Two reasons. The first is size — the chrome is already a filter
bar, a sheet and the whole floating-button apparatus, and a row restyle on
top of it is not one reviewable diff. The second is that "thumbnails
throughout" needs a sketch for a recipe that has none, which is the art
question in §5 and now PR 7: the rows cannot land before it.

What the build turned up:

- **The floating button is gone, and so is the machinery under it.** `+ Add`
  in the heading ends the defect `add_recipe_covers_no_row_test` was written
  for rather than working around it: no pill over the rows, so no second
  docked shape past the reflow threshold, and no band of clearance under the
  last row. What is given up is that it scrolls away with the heading — the
  same bargain the search field above it already makes. The test file stays,
  and its first case — walk the whole scroll at four text sizes and press
  every delete that is on the glass — is now the guard against anything
  floating over the rows again.
- **Eaten out had to leave the row, not just be restyled.** All and
  Favourites are one control in two states; Eaten out is a narrowing that
  combines with either. Drawn as a third tab it would have looked like a
  scope and behaved like a filter. It is a chip in the sheet, it counts
  towards "Filters (n)", and the applied strip still names it.
- **Sort stayed.** §3.2 proposed folding Recent into Filters with Eaten out.
  It is not a filter: it hides nothing and excludes nothing, and behind the
  button the order the list is in would be invisible until somebody opened a
  sheet called Filters to look for it. It sits at the end of the row.
- **The heading row has to wrap, and so does the button.** At three times the
  text on a 320pt phone the serif heading alone is wider than the screen, and
  the button on its own line is still wider than 288 points — so the pair
  wraps below the heading and the label takes two lines rather than
  overflowing.

### PR 4 — Desktop list + detail
Recipes as a master-detail pane above the sidebar breakpoint, with the detail
pane's action row, servings stepper and right-aligned quantities. The largest
structural change and the one most likely to need iteration, so it is alone.
`/recipe/:id` stays a real route — the pane is a layout, not a new navigation
model.

**Done**, and split: the pane's own contents — the action row with its
vertical rules, the servings stepper beside the Ingredients heading, the
amounts in their own column — are PR 4b. The shell and the contents are
separate concerns, and the shell is the part the empty right half of a
1280pt window was about.

What the build turned up:

- **The breakpoint cannot be the sidebar's.** At 840 of window the section
  has barely 630 points, which is one reading column and not two. It is
  measured on what the section actually has, through a `LayoutBuilder`, and
  set at 1000 — a 1280pt desktop leaves about 1070 once the sidebar has
  taken its 208 and a divider.
- **Embedding was nearly free.** `RecipeDetailScreen` is a Scaffold with an
  app bar and a footer of actions, and inside an `Expanded` it is all still
  correct. The one thing an `embedded` flag changes is the back arrow:
  there is nothing to go back to when the list it was opened from is beside
  it.
- **The pane is keyed by recipe.** Without that the state inside it travels
  from one recipe to the next — the servings it has been scaled to above
  all, so a 12-serving stew would open as a doubled bowl of oats.
- **It opens on nothing.** The template draws a recipe in the pane, but a
  window wide enough for two columns is not a reason to open a recipe
  nobody asked for, and the first row of a list sorted by "recent" is a
  different recipe every week.
- **The open row needed a shape, not a shade.** A tint and an accent
  outline are both colour. The bar down its leading edge is drawn as a
  ground the card is inset from — a `Border` cannot have one side thicker
  than the others and keep a radius, and a `Stack` over the card would take
  the taps along that edge.

### PR 5 — Home
Nutrition as a hero, the other sections as compact rows, the italic footer.
Last because it is the least load-bearing for the success bar and because it
needs the §3.1 answer.

**Done.** §3.1 was settled as "hero plus Log food, amend §6.2", and §6.2 is
amended in the same change: the first built section leads, a section may
declare one primary action, and the footer is italic.

What the build turned up:

- **The coupling §6.2 worried about never happened.** `SectionAction` is a
  label, an icon and a tear-off of a top-level function, which is the only
  callback a const list can hold — so the registry declares the action and
  the home screen draws it without knowing what logging is or which room
  does it. The screen still reads no Nutrition provider.
- **A route would have been the wrong shape.** The action opens the meal
  chooser over the home screen rather than going to Plan first, which is the
  tap it exists to save, and it would have meant threading a query
  parameter through `PlanScreen` — the one file PR 2b had just rewritten.
- **The hero is not one big button.** The way in is the "Open Nutrition"
  link under the action, not the whole block: nesting a tap target inside
  another is how a press meant for "log a meal" lands on "open the room".
- **Two markers of the home screen went with the restyle.** The tagline
  under the wordmark was the one `router_test` used to recognise home, and
  the "Still being built" footer had been the one before that. It identifies
  home by the way into the leading room now, taken from the registry, so a
  rename cannot quietly make it assert nothing.

### PR 6 — American spelling
Displayed text only; identifiers and database ids are unaffected either way.
It touches copy across the whole app, so it goes last: a sweep like that
conflicts with every open branch.

**Done**, and it found a third category nobody had planned for. The two
expected were what the app *says* (changed) and identifiers and stored keys
(left alone — the `favourites` key in a house dashboard's stored JSON would
empty every household's chosen devices if it were renamed). The third is
**words the app reads rather than writes**: `litre` as a unit alias, `food
colouring` as an ingredient the matcher leaves alone, `flavoured` as a word
that makes a food name less specific. Each already lists both spellings on
purpose. Hearth speaks American and has to understand British, because
people type "1 litre" and a jar says what it says.

Nine displayed strings changed, across six files. Comments, doc comments
and test names stay British: that is the house voice and nobody reads it
but us, which is also why the guard that keeps this from drifting back
reads string literals rather than files.

### PR 7 — the illustrations
**Done.** Brendan chose §5's option (b): hand-authored vector paths. They are
SVG path data in `lib/app/widgets/hearth_marks.dart`, drawn through the same
[SketchIcon] whitelist and the same painter a recipe's own sketch uses — the
painter lifted out of `recipe_icon.dart` into `HearthSketch`, since a mark
the app makes of itself belongs to no feature.

What the drawing turned up:

- **The herbs did not survive the translation.** The templates set a sprig
  beside the pot; in seven pen strokes at this weight it read as a scribble,
  and two attempts at it looked like an insect rather than thyme. The pot is
  the subject and the garnish is what the rendered art could afford. One
  mark now, at two sizes.
- **A mark is decoration, so it goes first.** At three times the text a
  150pt drawing above a 102pt heading puts the button that logs a meal off
  the bottom of a phone, and "Hearth" is one word that a 208pt sidebar
  cannot wrap. Both are drawn only at ordinary text sizes.
- **The registry carries the drawing, not the screen.** A room gets its
  sketch where one has been made and its glyph where one has not, because
  the four rooms are not going to be drawn on the same day and a row with a
  gap where the others have a mark reads as a row that failed to load.
- **The one test that matters is the parse.** A typo in path data fails the
  whitelist silently: the widget draws an empty box and the screen is just a
  little plainer than it should be. Every mark in the file is held to the
  gate, to being strokes rather than fills, and to fitting its own viewBox.

### PR 8 — Recipe artwork
**The plumbing, done.** A library of archetype drawings — a jar, a bowl, a
stew pot — matched to a recipe by its words, below its own photograph and
its own sketch. 150 subjects in `recipe_artwork.dart`, which is both what
the app matches against and the brief somebody draws from; a test holds
[ARTWORK_BRIEF.md](ARTWORK_BRIEF.md) to it.

Archetypes rather than art per recipe because that is what the templates
themselves are: the jar and the lasagne in the mock-ups are not portraits of
particular recipes. A fixed set is drawn once, reviewed once, licensed once
and works offline; art generated per recipe costs money on every recipe for
ever and needs a review step before it lands in somebody's library.

What the build turned up:

- **Longest phrase first, then the count.** Scoring by hits made "Sweet
  potato mash" a potato — "potato" and "mash" both point there, against one
  hit for "sweet potato". A two-word phrase is a more specific claim than
  two one-word hits.
- **Keywords match their own plural, one way only.** "Tacos" has to find the
  taco, but stripping an s makes hummus a hummu.
- **What exists is declared, not discovered.** Asking the asset bundle for a
  file that is not there is an error rather than an answer: it logs, and
  every widget test asserting no exception would fail for a picture nobody
  had drawn. `kArtworkShipped` names the drawings that exist, and it is
  empty until the art arrives — so the library looks exactly as it does now.

### PR 9 — The painter does the craft
**Done.** Route C from the artwork conversation, built as the backup to the
drawn library: hatching, a feathered wash and ink that wanders, supplied by
the renderer rather than asked of the model.

The reframe is the point. A language model placing forty consistent strokes
is a model failing silently; the same model is perfectly good at eight plain
shapes with one of them marked as shaded. So the markup gets simpler and the
craft moves to one place that can be tuned and tested — and it applies to
the app's own marks as well as to a recipe's.

- **Hatching is opt-in through markup that already exists.** A filled shape
  used to get a flat 16% wash and now gets a lighter feathered wash with
  hatching clipped to it, so "this region is shaded" is something a drawing
  can already say. The pot and the cottage use `fill="none"` throughout, so
  they take the ink and not the hatching.
- **All of it is off below 72 points.** A probe showed hatching at forty is
  a smudge and broken ink is a dotted line — character nobody can see,
  bought with legibility. The decision is a pure function with its own
  tests rather than a condition inside `paint` that nothing can check.
- **The ink is seeded, never random.** A library row repaints on every
  scroll frame, and a drawing that shimmered would be worse than one drawn
  flat.

### PR 3b — Recipes rows
Sketch thumbnails throughout and the hero card.

**Parked**, by Brendan, after seeing the two side by side: today's rows
stay. Worth recording that PR 8 delivered most of what this was for —
"thumbnails throughout" is the archetype artwork now — so what is left of
it is the hero card and the flat-row restyle, which are the two parts he
declined.

## 7. Gates, every PR

`dart format .`, `flutter analyze` clean, `flutter test` green read by exit
code (never piped to `tail`), and the render gallery green. Tests are authored
with each change, not after.

The a11y sweeps are the real gate here and every stage must keep them green:
`screen_sweep_test.dart`, `flow_sweep_test.dart`, `guidelines_test.dart`,
`every_surface_is_swept_test.dart` — tap targets at both 44 and 48, dynamic
type honoured to 3x on a 320pt phone, semantics on interactive elements *and*
data, never colour alone. The known trap: a row that sets
`excludeSemantics: true` and hand-builds one label silently drops any figure
the label does not name, and the template's denser rows are exactly that shape.
