# Hearth — Product & Technical Specification

**Version:** 0.8 (planning draft)
**Owner:** Brendan
**Status:** Pre-build. This document is the source of truth for the initial build and is intended to be committed to the repo and used with Claude Code's Plan Mode.

---

## 1. Vision

Hearth is a private, household-oriented app that consolidates several recurring parts of home and relationship life into one place. It is built to grow: the long-term shape is a multi-module hub (food, date ideas, watchlist, events, movies in theaters), but **v1 ships one pillar only — Food & Meal Planning — built end to end**, with the data layer and navigation structured so later pillars bolt on without a refactor.

The guiding principles:

- **Household-first.** Two linked accounts (Brendan + partner) share a common library while keeping personal logs private.
- **Modular from day one.** Food is the first module; the app shell, auth, and data layer are pillar-agnostic.
- **Works where you actually use it.** Offline-capable in the kitchen and the store; online for lookups and imports.
- **User-in-the-loop.** Automation (AI import, shopping export) always passes through a human review step before anything commits externally.

**Definition of done (v1 success bar):** Hearth succeeds when **both Brendan and his partner have fully replaced MacrosFirst for daily logging, for at least two weeks straight.** This is the bar every scope call is judged against — it means Hearth must beat the tool already in use on the unglamorous core loop (log a meal fast), not just match it, before the cozy/AI/household features matter.

**Build approach:** all Phase-1 areas are built together (not a strict vertical slice) — a deliberate choice; see the load-bearing risk note in §12.

---

## 2. Platforms & Tech Stack

### Targets
- **iOS** (phone — primary capture surface: camera, barcode, on-the-go logging)
- **macOS** (desktop — roomy planning, recipe management)
- **Windows** (desktop — same)
- *Android intentionally out of scope for v1* (near-free later via the same codebase)

### Recommended stack
| Layer | Choice | Rationale |
|---|---|---|
| Client framework | **Flutter** | Single codebase covering iOS + macOS + Windows with stable desktop support and near-native feel; strong camera/barcode plugins. |
| Backend | **Supabase** (Postgres + Auth + Storage + Realtime) | Row-Level Security maps cleanly onto the shared-household + private-logs model; one backend serves all three clients. |
| Local DB / offline cache | **Drift** (SQLite) or **Hive** | Local store for recipes, personal food library, and current week's plan; write-queue for offline sync. |
| AI features | **Supabase Edge Function → Claude API** | Photo/URL recipe extraction runs server-side so the API key never ships in the app. |
| Auth | Supabase Auth (email/password to start) | Simple account model; household linking handled at the data layer. |

**Tradeoff noted:** Dart is a new language for Brendan (vs. Python/web comfort). Claude Code handles Flutter well, so this is manageable. Fallback if a web stack is strongly preferred: React/TypeScript + Capacitor (iOS) + Tauri (desktop) — more familiar language, but three wrappers to maintain and fiddlier native camera. **Decision: Flutter**, for cohesion across the three targets.

---

## 3. Architecture

```
┌─────────────────────────────────────────────┐
│  Flutter App (iOS / macOS / Windows)         │
│  ┌───────────────┐  ┌──────────────────────┐ │
│  │ App Shell     │  │ Local Cache (Drift)  │ │
│  │ (pillar nav)  │  │ recipes, food lib,   │ │
│  └───────────────┘  │ current-week plan,   │ │
│  ┌───────────────┐  │ write queue          │ │
│  │ Food Module   │  └──────────────────────┘ │
│  │ (v1)          │                            │
│  └───────────────┘                            │
└──────────────┬──────────────────────────────┘
               │ sync (online)
┌──────────────▼──────────────────────────────┐
│  Supabase                                     │
│  Postgres + RLS · Auth · Storage · Realtime   │
│  ┌─────────────────────────────────────────┐ │
│  │ Edge Functions                          │ │
│  │  • recipe-import (Claude API)           │ │
│  │  • nutrition-lookup (OFF → USDA)        │ │
│  │  • shopping-export (Walmart adapter)    │ │
│  └─────────────────────────────────────────┘ │
└───────────────────────────────────────────────┘
        │                │                │
   Open Food Facts   USDA FDC        Walmart adapter
                                     (deep-link / list;
                                      swappable)
```

**Key design rule:** external integrations (nutrition sources, shopping export) sit behind interfaces so a source can be swapped (e.g., add Nutritionix, or swap Walmart for Instacart) without touching the UI.

**AI cost/usage:** photo import and generation incur real API cost. An **enforced monthly ceiling** applies: a soft cap in the Edge Function warns at 75% and refuses new AI calls past 100% until manually lifted, with **Anthropic billing usage limits as the hard backstop** (guards against a dev-time retry loop, the bigger real risk than normal two-user usage). Usage is also logged/observable. Images are resized before send and originals discarded post-extraction to keep costs down. **Decorative calls have their own, stricter ceiling** and are refused well below 100% — today that is recipe sketch icons (§5.2), which must never be the reason an import is turned away.

---

## 4. Data Model (initial)

Core entities (Postgres tables, RLS-scoped):

- **user** — id, email, display_name, household_id, units_preference (imperial/metric — per-user display)
- **household** — id, name; links two+ users; owns the shared library
- **recipe** — id, household_id, title, prep_time, cook_time, servings (yield — required), cuisine, tags[], source (manual / import / AI-generated), photo_url, notes, created_by, is_deleted (soft delete)
  - `photo_url` holds an **object path** in the private `recipe-photos` bucket
    (`<recipe_id>/<uuid>.<ext>`), not a URL — the bucket is private, so there is
    no durable link to store. Keyed by recipe rather than by household because
    `join_household` rewrites `household_id`, which would strand every photo.
    Objects are immutable: replacing a photo writes a new one. Each device
    keeps its own local cache row alongside (phase 5).
- **recipe_section** — id, recipe_id, name (e.g., "Sauce", "Main", "Marinade"), sort_order; a recipe has one or more sections (default "Main" for simple recipes). Groups both ingredients and steps.
- **recipe_ingredient** — id, recipe_id, section_id, food_id (nullable), raw_text, quantity, unit, prep_note (e.g., "minced"), is_optional (excluded from shopping list + macro math when true), sort_order
- **recipe_step** — id, recipe_id, section_id, step_number, text, timer_seconds (nullable)
- **recipe_favorite** — id, user_id, recipe_id (favoriting is personal/per-user, not household-wide)
- **collection** — id, household_id, name (e.g., "Weeknight", "Paella experiments"), sort_order; user-organizable recipe groupings ("cookbooks")
- **recipe_collection** — id, collection_id, recipe_id (many-to-many; a recipe can live in multiple collections)
- **food_profile** — id, user_id, calories_per_meal_prefs, protein_targets, preferred_meal_types[] (bowls, soups, rice bowls, etc.), dietary_preferences[], dislikes[], allergies[], default_macro_targets, learned_signals (derived). Seeded by a 10–20 question onboarding pass (skippable/resumable) and then **adapts over time** from what the user actually logs and what they search/ask in the AI generation chat.
- **ingredient_match** — id, household_id, ingredient_string (normalized, e.g., "evoo"), food_id; remembers user-confirmed ingredient-string → food mappings so a correction never has to be made twice.
- **food** — id, household_id (nullable = global), name, brand, store_tag, barcode, serving_options[], macros (kcal, protein_g, carb_g, fat_g per serving), macros_overridden (bool), mass_display_mode (automatic / ounces / weight), package_nutrition (nullable reviewed package/serving relationship), preferred_serving_id (nullable), source (OFF / USDA / manual), is_deleted (soft delete)
  - **`preferred_serving_id` is a display choice and never the denominator.**
    The nutrition denominator is the first serving by sort order, and that is
    what the plan and repeat maths divide by. Keeping the two apart is the
    point: before this existed, the only way to change which portion a food
    offered first was to reorder its servings, which §5.5 pins to pack
    convention and which moved the denominator with it. Null means no
    preference, read as the first serving; a preference naming a serving that
    has since gone falls back rather than reading as "no portions".
  - **`serving_options[].stated_nutrients` records which of the four majors
    somebody entered.** Those four default to zero, so without it "I did not
    enter this" and "this food has none of it" are the same stored value —
    the distinction the minor three (§5.6) already had by being nullable.
    **Null means no record was kept and is read as all four stated**, which
    is every row written before this existed; the empty string is the
    different answer. No historical zero is reinterpreted and no frozen
    `macro_snapshot` is touched by it. Deliberately recorded beside the
    figures rather than by making the four nullable: that would be a table
    rebuild on the client, which applies new constraints to every row it
    copies and can leave a device unable to open its own database.
  - **`package_nutrition` is versioned, and more than one version is live at
    once.** Version 1 states one relation — a mass package against a volume
    serving. Version 2 says which of five relations it means (adding
    package↔mass, volume↔volume, named counts and multipacks), whether a
    human has confirmed it, and which state it was measured in. A plain
    mass/volume link is still **written as version 1**, so it keeps applying
    on a phone that has not updated; only the new shapes are version 2, and
    an older build holds those inert rather than acting on rules it does not
    have. Validation is per version and version 1's rules never change.
    Converting on a record's own say-so is narrower than validity: only a
    confirmed, as-packaged record does it, so R9's rule about packing liquid
    survives somebody being able to *record* a drained measurement.
- **personal_food** — user or household scoped foods created via manual entry / failed barcode
- **meal_plan_day** — id, user_id, date, notes
- **meal_plan_entry** — id, meal_plan_day_id, meal_slot (preworkout/breakfast/lunch/dinner/snack), ref_type (food/recipe), ref_id, servings, serving_option_id (optional selected food serving; otherwise default), is_planned, is_logged, logged_at, **macro_snapshot** (kcal/protein/carb/fat + portion frozen at log time)
- **pinned_food** — user_id, food_id, serving_option_id (optional preferred logging serving; otherwise the food's own preference), amount (optional; null means one), sort_order, updated_at *(review N13; see §5.6 for why this is user-scoped and not a household default, and §7.1 for how an unpin travels without a soft-delete flag)*
- **macro_target** — id, user_id, week_start_date, kcal, protein_g, carb_g, fat_g
- **shopping_list** — id, household_id, from_date, to_date, status
- **shopping_list_item** — id, shopping_list_id, food_id/raw_name, three quantities (`planned` from the recipes, `wanted` if edited, `on_hand`), unit, store_tag, checked, is_manual (non-recipe item), sort_order, source_recipe_ids[]

**Sharing model:** recipes and foods are **household-scoped** (shared library). Meal plans, logs, macro targets, favorites, pinned foods, and the AI generation chat are **user-scoped** (private). Editing a shared recipe edits the shared copy (single source of truth), not a fork.

**Data integrity rules:**
- **Frozen log history.** Every log entry snapshots its macros + portion at log time (`macro_snapshot`). Editing or deleting a recipe/food later never rewrites past days. The snapshot also carries, when they apply, the portion receipt, the nutrient coverage, the approximate-package qualifier, and the **cooked batch basis** (§5.6, review N12) — each frozen for the same reason as the numbers themselves, and each read back as *not recorded* rather than as a default when a snapshot predates it. A record a build cannot interpret is carried through a round trip untouched rather than dropped, so a local portion edit cannot destroy another version's evidence of what was eaten.
- **Soft delete.** Recipes **and foods** are soft-deleted (hidden, not physically removed) so historical logs and references stay intact.
- **User overrides win.** If OFF/USDA macro data for a food is wrong, the user can correct it and their correction sticks (household-local) for all future use.
- **Silent recipe updates.** Editing a shared recipe updates the single shared copy in place (no version history in v1); frozen snapshots already protect past logs.
- **Canonical units.** Ingredient quantities are stored in one canonical unit and converted at display time, so per-user imperial/metric preferences render from the same source of truth.
- **Package-aware mass display.** Automatic preserves ounce package evidence and authored ounces: two 12 oz bags read as 24 oz, and two 28 oz cans read as 56 oz. A food can explicitly choose Ounces or Weight (oz/lb); weight ingredients authored with pounds aggregate normally. Display choices never round or rewrite canonical amounts. Package and serving labels retain their authored units. Shopping keeps original source amounts and recalculates derived totals against the current matched food.
- **Package nutrition.** A reviewed mass package amount, selected volume serving and positive servings-per-package count establish a food-specific equivalence: 10 oz / 2 one-cup servings means 30 oz is six nutrition servings. Direct nutrition servings and the food's own usable density take precedence. Missing data never creates a universal cup-to-ounce factor. Changing the package or selected serving makes the relationship stale until reviewed; logged history stays frozen. Approximate printed counts remain qualified in nutrition and new log snapshots.
  - **A recipe line written in whole packages is answered by that same count.** "2 cans of beans" is twice the servings one can holds — the figure the relationship already records — so it needs no density and crosses no dimensions. This is the one route that does not go through mass↔volume, which is why the food's own density does not take precedence over it: nothing converts into a count, so a density cannot answer this line at all. Only the unit words that can mean nothing but the container read this way (can, bottle, container, package, packet); a bar, a slice, a patty or a scoop is a portion *out of* a package, and reading "2 bars" as two boxes would multiply a box of twelve by twelve. A stale, invalid, or non-`as_packaged` relationship answers nothing here either, exactly as it answers nothing for a density. A count whose own unit is one of the food's serving rows still uses that row first. When nothing answers at all, the line is a gap and not two of whatever portion row came first: a container word reaches another container word's row and nothing else, because the five are interchangeable by construction while a pinch is not a packet — and a wrong number wearing "resolved" never reaches the repair queue, which a gap does.
- **Manual and photo entry.** Package amount and servings per package are editable independently of Walmart. The label sheet accepts a nutrition-panel photo, a package-front photo, or both, with previews and one Read photos request. Extracted facts are proposals; conflicts and prepared/drained uncertainty remain visible and recorded. Confirm package servings freezes the reviewed relationship; Save commits the food. Partial optional package fields do not block saving unrelated food details.
- **Planned food serving basis.** A package-derived planned food retains its selected nutrition serving ID, so its count, live calorie projection, shopping amount and later log agree. An absent selected serving is unresolved rather than silently substituted. Legacy entries continue to count the default serving; logged snapshots remain authoritative.
- **Recipe macros = sum of ingredients**, derived live (cached for list views, recomputed on any ingredient edit).
- **Round on display only.** Stored math keeps canonical precision; rounding happens at render time to avoid drift (e.g., 4 × 0.25 must equal 1).
- **Incomplete data flags, never blocks.** Ingredients with no nutrition match are excluded from totals but the recipe carries a visible "incomplete" flag.
- **Household defaults.** `is_default` marks the food the household actually buys, so a recipe line naming "ground beef" is answered by that one without being asked. It is only the mark: matching is client-side, against the food concept rather than the string. Deliberately **not unique** per anything — whole, 2% and non-fat milk can all be defaults at once, and a line naming no variant gets a short menu rather than a guess. Both halves of sync name it explicitly; a column that round-trips as false would silently un-mark every default on the next pull.
- **Duplicate prevention.** Likely duplicate foods (same barcode, or a near-identical manual "chicken breast") trigger a **soft warning** with a merge option; allowed if the user confirms. Where no one is sitting at the warning — a bulk seeding run (§5.5) — the row is **held** instead, and nothing is written until the collision is resolved by hand. A soft warning with no human in front of it is not a warning.

---

## 5. Feature Specifications

### 5.0 Sections (the shape of the app)

Hearth is one app made of **sections** — Nutrition today, and Fitness, Health and House
later. A section is a *concept the app holds*, not a screen someone hardcoded: an id, a name,
a sentence saying what it is for, an icon, and its own set of tabs. Everything in §5.1–§5.8
belongs to the Nutrition section.

- **The registry is the definition.** One list declares every section the app knows about.
  The home screen, the shell's tabs, the sidebar and the "opens on" setting are all read off
  it, so adding a pillar is adding an entry plus its screens — not a navigation rewrite. This
  is what §11's "structure now, build later" means in practice.
- **Built is derived, never declared.** A section is available exactly when it has
  destinations. There is no `available` flag to fall out of step with reality — a named
  section with no screens cannot be entered, cannot be deep-linked, and cannot be chosen as
  the app's landing screen.
- **A section does not own the app's paths.** Sections are not nested route trees; each tab
  keeps its own top-level path (`/recipes`, `/plan`, …) and detail screens stay at the root
  (`/recipe/:id`, `/food/:id`). Adding the concept renamed nothing.

### 5.1 Accounts & Household Sharing
- Email/password login; account creation.
- **Solo by default:** a single user is a household of one; forming a two-person household is optional and can happen anytime. No requirement to link before using the app.
- **Invite via share code:** the household owner generates a share code/link the other person enters — no email-deliverability dependency.
- **Retroactive visibility:** recipes/foods created solo before the partner joins become visible to them on join (the household owns the data).
- Recipes/foods created by either member are visible to both. Meal plans, daily logs, macro targets, favorites, and the AI generation chat are private per user.
- **Unlink:** on unlink, the shared library is **duplicated into each person's new solo household** so both keep a full copy.

### 5.2 Recipe Management
- **Fields (all included):** title, ingredients, directions, prep time, cook time, servings, tags/cuisine, source, photo, personal notes.
- **Photo:** one hero image per recipe for v1 (step-by-step / gallery photos deferred).
- **Sketch icon.** Every recipe can carry a small hand-drawn-looking icon of the dish — pumpkin muffins get muffins, chicken noodle soup gets a bowl of soup — shown in the recipe library, the recipe view and the editor. Not on the plan screens.
  - **SVG markup, not a picture.** Claude writes the icon as a few hundred bytes of `<path>` data through the same Edge Function as import and generation (§5.3). It stores in a column rather than a bucket, syncs with the recipe rather than through a second upload path, stays crisp at any size, and — carrying no colours of its own — takes a theme colour at render time, which is what lets one icon look right in both light and dark (§6.1). Monochrome stroke; a filled area renders as a wash of the same colour.
  - **Untrusted input.** Model-written markup that renders in the app is treated as such: it is validated against a small whitelist of drawing elements (`svg`, `g`, `path`, `circle`, `ellipse`, `line`, `polyline`, `polygon`, `rect`) and geometry/stroke/fill attributes before it is stored *and* again before it is drawn — including on rows arriving from another device. Anything with a script, a `foreignObject`, an `image`, a `use`, an `href`, an event handler or an embedded data URI is refused whole, never stripped and rendered anyway. A rejected or malformed answer means **no icon**, not a broken one. Stored markup is capped at 4 KB, in the client and as a database check.
  - **Drawn at save, in the background.** Saving never waits on a picture; the icon appears when it arrives. One is drawn when a recipe is **saved for the first time**, and redrawn when the **title changes materially** (case, punctuation and spacing do not count) — not on a notes keystroke, not on an ingredient edit, and **not merely because a recipe has no icon**. An existing recipe without one has had its sketch removed, refused by validation, or lost to the month's picture budget; drawing again on every save would re-bill each of those and would undo the removal the bullet below rests on. Asking for one then is explicit: **Draw one now** in the editor, which says so when it fails rather than quietly doing nothing.
  - **Decorative, and the one exception to review-before-save (§5.3's rule).** An icon is written to the library without a review screen. That is a deliberate exception, not an oversight: an icon makes no nutritional claim, changes nothing a day is logged against, and is reversible in one tap. What the review rule protects — the user staying in charge of what lands in their library — is served instead by the editor's control, which can redraw an icon or throw it away. **Anything carrying a number still goes through review.**
  - **First to yield on cost.** Icon calls stop at a much lower share of the monthly AI ceiling than the useful modes (§3), so a month of pictures can never be the reason a recipe import is refused. A build with no backend simply has recipes without icons, and says nothing about it.
- **Display rounding:** friendly fractions for volume (e.g., 1⅓ tbsp), decimals for weight (e.g., 50 g). Values are stored canonically and rounded only for display.
- **Yield & nutrition basis:** `servings` (yield) is required. Nutrition is shown **per serving** by default, with a whole-recipe toggle.
- **Recipe detail names the nutrition basis.** Per serving / Whole dish controls
  sit with the numbers and displayed yield. Scaling changes the whole-dish
  total, while the per-serving basis stays the same. Partial coverage,
  unknown nutrients and approximate package evidence remain explicit in
  either view. *(Phase 2: recipe-detail scope of UX-010.)*
- **Show the calculation behind recipe nutrition.** The labelled Nutrition
  control and a partial-coverage notice open a read-only receipt: authored and
  displayed ingredient amount, matched food, the exact serving row/multiplier
  used by the calculator, contribution, and why a line was excluded or could
  not be counted. Unknown nutrients stay unknown and approximate package
  evidence stays qualified. Scaled amounts and the selected Per serving /
  Whole dish basis are explicit. The editor uses the same summary for its
  current draft; no receipt changes a match or writes a log. *(Phase 2: UX-015.)*
  Ingredient source labels retain AI-estimate provenance. Calculation multipliers
  use non-snapping numbers; shortened decimals explicitly say about.
  - **It leads with the answer, and folds the vocabulary away (review
    N14).** It opened with the basis as a heading and then four paragraphs
    about yield, scaling, serving multipliers and approximate packages
    before the number — all true, none of it the question somebody arrives
    with. The basis and the yield are two labelled facts at the top, what
    is missing is said as a count ("1 ingredient needs matching"), and the
    route to the fix is offered from there rather than from the bottom of
    the page. The calculation's own vocabulary is one tap behind "How this
    was worked out" and is still exact. The fix is not offered where it
    cannot help — nothing missing, or the editor, whose ingredient list is
    already behind the screen.
  - **Correcting a frozen log and improving future ones stay separate
    actions**, and nothing backfills history from a changed library food.
- **Use the same basis words at portion review.** A current recipe shows Per
  serving, Whole dish with its yield, and Your portion as entered. Partial
  totals are marked known and approximate package counts remain qualified.
  A historical recipe correction shows only its saved portion nutrition,
  without importing today's yield or whole-dish facts. If that saved basis is
  unavailable, explain it and disable portion correction instead of substituting
  current nutrition. *(Phase 2: remaining
  recipe wording in UX-010.)*
- **Act on the recipe being read.** Cook, Plan and Shop are reachable from
  recipe detail, with controls that wrap or scroll at enlarged text. Plan
  opens a personal review defaulting to the local opening day, Dinner and
  one personal serving, independent of cooking yield. The user reviews the
  date, meal and portion before adding a planned entry; this does not log
  eating. Undo removes only that new entry. Shop opens the existing shared
  list review seeded with the displayed cooking yield, then offers View list
  after adding. A restaurant recipe offers Plan without Cook, Shop or scaling;
  an unusable yield or a recipe with no shopping contribution is explained
  before any successful-looking add. *(Phase 2: UX-001.)*
- **Structured ingredients:** free-typed or AI-imported ingredient lines are parsed into quantity / unit / item / prep-note fields — this is what makes scaling and shopping aggregation work.
- **Repeat or customize a restaurant usual.** Saved restaurant orders offer
  **Log this**, **Customize** and **Details**. Log this opens a personal portion
  review using the captured diary date, meal and plan/log intent; from the
  library, visibly choose a day and meal, starting at the opening Today and
  Dinner. Opening either review writes nothing. Current menu portions are
  checked again after the date/component review and before a held Save.
  Missing or changed components require review rather than silently becoming
  zero or acquiring a guessed portion. *(Phase 2: UX-029, UX-033.)*
  Customization shows the saved base, additions, removals and all seven current
  nutrition changes. Whole-recipe yield stays separate from the eventual
  personal portion. **Reset customizations** returns to the saved order.
  If a menu portion changes during the visit, Reset and review are required;
  leaving unsaved choices asks before clearing them. Unresolved authored lines
  remain in the recipe review, and ambiguous same-name food choices require
  distinct names rather than an overwritten match.
  **Save new variation** creates a separate reusable recipe while retaining
  available artwork and leaving the original unchanged. An available local
  photo takes precedence over an older shared photo; failure to retain it
  offers retry on the same saved variation. A photo explicitly chosen for
  the variation takes precedence over inheritance from the usual.
  From a diary visit,
  **Save new variation and review portion** saves that recipe first and then
  opens the existing portion review; only its explicit action adds the meal.
  Cancelling that second review keeps the saved variation and adds no diary
  entry. Explicit variations do not request new AI artwork. Published signed
  modifiers remain one-time adjustments to an ordinary item, and meals with
  negative nutrient totals cannot be logged.
- **Optional / to-taste ingredients:** ingredients can be flagged optional (salt to taste, garnish); optional ingredients are excluded from the shopping list and macro totals.
- **Favorites:** any user can favorite recipes (personal, not shared) and filter to a favorites-only view.
- **Organization at scale:** **collections** ("cookbooks", e.g., *Weeknight*, *Paella experiments*) that a recipe can belong to more than one of, plus **search** and **filter**. Search is **scoped per section** for v1 (recipe search lives in Recipes, food search in Foods; unified search later). Recipe filters are **combinable chips**: tag, cuisine, total time, calories/serving, protein/serving, collection, favorites.
- **Live nutrition while building:** per-serving and whole-recipe macros update in real time as ingredients are added/edited — a major quality-of-life win and expected behavior in strong recipe UIs.
- **Two structured areas:** Ingredients and Directions (steps).
- **Component groups (sections).** A recipe can be split into named sections (e.g., *Sauce*, *Main dish*, *Marinade*), each with its own ingredient list and its own steps, so complex recipes read the way a cookbook writes them. Simple recipes default to a single "Main" section that's visually transparent (no group header shown).
  - Ingredients and steps both belong to a section; sections are ordered and reorderable.
  - **Consolidation / flatten:** the app can always roll a recipe's ingredients back up into a single combined list (summing duplicates that appear across sections — e.g., olive oil in both the sauce and the main) for shopping-cart building and total-macro calculation. Grouped view is for cooking; flattened view is for shopping and nutrition.
- **Scaling — smart unit conversion.** Scale a recipe up or down with intelligent unit normalization (e.g., 3 tsp → 1 tbsp). Requires an ingredient unit system with volume/weight handling.
  - **Scale control:** by **target servings** ("I want 6") as the primary control, or by **multiplier** (2×). Both supported.
  - **Scaling scope:** whole-recipe by default (scale everything at once). A per-section scale option is available when needed (e.g., scale just the sauce), but is not the default path.
  - *Data note:* volume↔weight conversion (cups → grams) needs per-ingredient density data. The order is **the food's own documented measure first, then the curated reference library, then the generic density table** — and a conversion that went through the generic table is an **estimate**, carried as one into every display and every new log snapshot. The table is kept because an estimate beats a gap, and marked because a figure nobody can recheck has no business being displayed as exact arithmetic. Where density is unknown altogether, the line is a gap rather than a literal multiply.
  - Non-linear items (salt, leavening, bake time) are **flagged, not auto-adjusted** — the user sees a note that these may not scale linearly.
- **Cook-along walkthrough (Claude-style, all features):**
  - Step-by-step cards, one step in focus. Focused directions use a top-aligned reading column (maximum 560 logical pixels), a single compact step-progress label, and left-aligned 24-point text in spaced reading blocks. Existing paragraph breaks are respected; clear sentence boundaries may become display breaks, with conservative protection for quantities and abbreviations. Wording, punctuation, order, stored steps and timer behavior remain unchanged. The progress label scrolls with the directions, and accessibility text scaling is unrestricted.
  - Checkable steps.
  - **Ingredient checklist:** the full Ingredients sheet has large tappable
    rows that keep quantities and section headings visible. Checks show a
    check icon and **Prepared / added**; tapping again undoes one. **Reset
    ingredients** clears only ingredient checks, leaving directions and timers
    intact. Progress belongs to this device's current cook and resumes for up
    to 24 hours after its last change. Stable ingredient IDs are filtered to
    the recipe snapshot on restore; late restoration preserves fresh taps.
    **Start over** separately clears all checks and timers. Checks never alter
    the shared recipe, partner's progress, pantry or shopping quantities.
    The per-step amount panels remain read-only. *(Phase 2: UX-018.)*
    If saved progress cannot be read, the cook and ingredient sheet explain
    that fresh checks are not saved yet and offer Retry. Retry merges those
    choices with the saved cook; a failed read never silently erases it.
    Quickly leaving and reopening the same cook waits for the earlier visit's
    buffered checks before restoring, while new taps remain available.
    If Start over cannot be saved, explain the unsaved reset and offer **Retry
    Start over**, retaining fresh choices made after the reset.
  - Ingredients pinned/visible on screen during steps. Focused cards show matched amounts in a “For this step” panel directly below the directions: one quantity-first row per ingredient, 22-point base type, with full text scaling and wrapping. Short screens and large text keep the content and cooking actions scrollable together.
  - Embedded timers, with **multiple concurrent timers** (sauce + pasta + oven at once) — single-timer feels broken in real cooking.
  - **Adjust an existing timer:** its cook card and the timer tray offer
    **+1 min**, **+5 min** and **Set time left** (whole minutes and seconds).
    Running timers continue; paused timers stay paused; extending a finished
    timer restarts it from now. Time edits preserve timer identity and the
    recipe/step link, are saved locally, and update the existing alert
    schedule where supported. Repeated actions use the current stored timer;
    a stopped timer is not recreated by an older open control. If the timer
    saves but its platform alert fails, show that distinction and offer
    **Retry alert**, which retries the alert without adding time again.
    Custom timers and richer recipe-duration parsing remain separate work.
    *(Phase 2: bounded UX-019.)*
  - **Large tap targets / tap-anywhere-to-advance** for messy-hands use; **keep-screen-awake** while in cook mode.
  - *Voice control deferred to a later phase* (large targets + keep-awake cover v1).
  - **Session snapshot:** cook-along loads a local snapshot of the recipe for the session, so a partner editing the shared recipe mid-cook can't yank it out from under you.
  - **The controls carry words (review N18).** A tooltip is not a label: it
    wants a hover nobody does in a kitchen, or a long press on the control
    you were trying not to press. Finish and Ingredients are labelled;
    Start over and the view toggle sit in a menu whose entries are
    labelled. Everything but Finish folds into that menu once the words
    stop fitting, because a clipped action is worse than one spelled out a
    tap away.
  - **The batch yield is on screen while you cook.** A cook-along cooks the
    whole batch, never one person's portion, and the yield is the number
    every later decision divides by — what goes into how many containers,
    and what a serving of it was. In the bar, under the recipe's name,
    where it costs no room the steps need.
  - **Finishing offers a portion; it never assumes one.** Nothing marks a
    planned portion eaten on its own. The offer is the point: the pot is in
    front of you and this is the moment you know what you took out of it.
    Which meal is asked rather than guessed — a pot finished at four could
    be tonight's dinner or tomorrow's lunch, and the clock cannot tell
    which — and declining, including by swiping the sheet away, writes
    nothing. The sheet it opens is the ordinary log sheet, so a weighed
    batch (§5.6) comes with it rather than needing a second answer.
- **Eating out.** A meal from a restaurant is a recipe like any other, with a `kind` of `eaten_out`: it never reaches the shopping list, has no cook-along and is not scaled. Its components are **global restaurant foods** — the chain's own published numbers, world-readable, written server-side only — kept in the sections and the order the chain prints them, so the builder lays a menu out the way the restaurant does. A restaurant's foods and a household's own are disjoint sets **everywhere a food is offered**, not only where one is matched automatically: a cooked recipe is never auto-matched to a chain's component, and an eaten-out one is never auto-matched to a pantry item — and neither is ever *offered* the other, in the ingredient picker, in bulk review, in the preferred-food sweep or in search. The older wording said "for matching", which was read as covering automatic matching alone; three separate paths therefore hand-picked across the line, and the one screen that honoured the rule made the others look deliberate.
  - **Global menus are seeded or imported, never typed; a household may still transcribe one for itself.** The restriction is about *whose* row it is, not about how carefully it was read. A **global** restaurant food — world-readable, shared by every household — is written server-side only, because one person's typo would become everybody's nutrition data. A household typing a published nutrition table into a restaurant food **of its own** is the ordinary case the app already supports and must keep supporting: the numbers are on the packet in front of them, the row is theirs, and the alternative is not using Hearth for the meal. Such a food is household-scoped like any other and never promoted to a global row. A published nutrition table arrives as pasted text, as pictures of the page, or as a seed migration. Everything read passes through the same live review before anything is saved (§5.3's rule, and §5.7's).
    - **A guide is read in batches, and never called more than it is.** Every page rendered is an image sent to the model, so a long PDF is read a few pages at a time rather than whole — that is a cost decision and a sound one. What it must never become is a *silent* one: choosing the file says how many pages it has, each read says which pages it looked at, and the pages nobody has paid for yet are offered rather than discarded. Six pages of eighteen is a fine offer. Six pages of eighteen described as "the menu" is a wrong answer with no way to notice, and the person reading it has no reason to go looking for a section they were never told existed.
    - **A page that will not render is named.** It is not dropped from the batch, and it does not count as read: it is said out loud, by number, and offered again on the next read. A guide missing a page looks exactly like a guide that never had one.
    - **Choosing costs nothing and changes nothing.** Opening the file dialog and backing out of it is not an error and must not disturb what is already on the review screen — a doubt belongs to the rows it arrived with, and clearing it on the way to a picker leaves rows standing with their warnings gone.
  - **Modifiers.** A chain also publishes rows that are *modifications* rather than things you order — "make any sandwich a lettuce wrap", −180 kcal. Those are stored as genuinely signed macros on a food flagged as a modifier, and the signs are per-column: taking the bun off adds a gram of fiber while it removes everything else, so a single "negate" flag would state the opposite of the truth. **The minus sign is the declaration** — a pasted or transcribed row carrying any negative is a modifier, with no extra syntax to remember.
    - A modifier is what you log *against*, never what you log. It is kept out of ingredient matching, out of the food picker and out of the log sheet; the only place it can be chosen is the eat-out builder, once something real is picked for it to apply to, and then only once — you do not lettuce-wrap a burger three times.
    - Nothing but a modifier may hold a negative. That is enforced in the database rather than in the app, and a modifier cannot be un-flagged while a deduction remains under it.
  - **Taking a component out.** The same menus list the parts as well as the whole — a cheeseburger *and* the lettuce on it — and a published figure counts what came on the plate. So an **ordinary** component can be picked in either direction: added, or **taken out**, subtracting its macros for the thing you asked them to leave off. This is not the modifier mechanism and does not replace it: a modifier is a row the chain itself publishes as a deduction, with per-column signs of its own, while this is a positive row the person eating chose to subtract. Both stay.
    - The sign lives on **the pick, not the food** — the lettuce is still an ordinary positive food, so "nothing but a modifier may hold a negative" is untouched. What it writes is an ingredient line with a negative quantity, which the macro maths already scales through and the recipe editor already reads back.
    - **The minus sign is the declaration here too**, and only the real minus (U+2212), never a hyphen: every pasted ingredient list in the world is bulleted with hyphens, and reading one as a deduction would silently invert a recipe.
    - Removing something you did not order is meaningless, so the rule is the modifiers' rule: nothing can be taken out until something real is picked for it to come out of, and a deduction left with nothing to come off is dropped rather than logged. A row the sheet gave no portion is not offered in this direction at all: there is no amount for the sign to sit on, so it would subtract nothing while looking as though it had.
    - **A meal still cannot come to less than nothing**, whichever kind of deduction produced it — and "something real is picked" is not the same test, because three calories of lettuce satisfies it while a burger comes out underneath. So the builder totals the picks and refuses, saying why; and because the editor can still be used to delete the thing a deduction was coming off, §4's incomplete-data flag says the same thing out loud on any recipe that ends up below zero. Both, and on one shared predicate — two copies of this arithmetic would let the two screens disagree about the same meal.

### 5.3 AI Recipe Import
- **Sources (all):** cookbook/printed page photo, handwritten card, website screenshot, paste a recipe URL.
- **Multi-image stitch:** a single recipe can be assembled from **1–3 screenshots** (e.g., a MacrosFirst recipe that spans multiple screens) — the import combines them into one recipe before extraction. This is the primary migration path off MacrosFirst (no native connector exists), so it's a near-launch concern, not a nice-to-have.
- Runs server-side (Edge Function → Claude API). Extracts into the standardized two-section format (ingredients + directions) plus detectable metadata (servings, times).
- **Mandatory review screen** before saving: user confirms/edits extracted ingredients, steps, and metadata. **Low-confidence fields are highlighted** (e.g., an ambiguous "1/2 vs 12 tsp") so the user knows exactly what to double-check rather than scanning everything flat.
- **Ingredient → nutrition matching (order):** first check **remembered matches** (`ingredient_match`), then an **unambiguous household default**, then **previously-used** foods, then a **best-guess automatch across all** OFF/USDA results. Chosen match is shown with its source and is one tap to change; genuinely ambiguous ones are flagged for review.
  - **A source that could not be reached is named, and distinguished from a food nobody has.** "Nothing found" and "USDA was down, so this is not the whole story" call for different actions, and only one of them is worth trying again. Bulk review says which sources failed and offers to look again, as single-pick already did.
  - **Nothing typed into a form is discarded to make a save succeed.** A serving row somebody has entered anything into either saves or blocks the save with a message naming the row. Dropping it silently produces work that looked saved and was not. A row nobody has touched is still dropped without comment.
  - **A refused save says what is blocking it and goes there.** A count, the messages, and the first blocking field scrolled to and focused — because a save that only sets an invisible flag is indistinguishable from a button that does not work.
  - **Remembering a wording is opt-in, everywhere.** Picking a food applies to the recipe in hand and nothing else. A separate, unticked box — in the ingredient picker and in bulk review alike — offers to remember the wording for the household, and says that it is shared. Nothing is written to `ingredient_match` without that tick.
  - The order above follows from that. The code once ranked a household default *above* a remembered wording, on the stated grounds that remembering happened automatically on every pick while a default was somebody's deliberate choice — a sound argument about the behaviour as it then was. Once remembering is a tick, both are deliberate, the more specific one wins, and this list is what it always said.
  - **Unmatching forgets unconditionally.** Deliberately asymmetric with the above: saying "this wording means nothing" is a correction, and asking a second time whether to apply the correction would leave a wrong memory standing.
- **Match review screen (the workhorse UI):** each ingredient row shows the
  authored wording and amount, matched food, **source badge** (OFF / USDA /
  personal / manual / AI estimate), serving basis, nutrition contribution and
  confidence. **Search**, **Scan barcode**, explicit **Read label**, **Enter
  nutrition** and **Skip for now** retain that context and return to the same
  review with earlier decisions intact. Successful resolution advances to the
  next unresolved group. *(Phase 2: UX-014, bounded UX-028.)*
  Repeated normalized ingredient wording has one clearly labelled decision
  group: show every authored line and amount and **Applies to N recipe lines**.
  Choose, skip and remember apply to all those lines together, matching the
  existing name-keyed recipe contract. Optional lines remain excluded.
  **Apply reviewed N together** returns the selected recipe matches together.
  **Remember for the household** is separate and unchecked by default for
  each reviewed group; only checked wording is persisted in `ingredient_match`.
  The ordinary single-ingredient picker retains its explicit explanation that
  choosing remembers that wording. AI estimates remain deliberate opt-ins and
  keep their provenance.
  Capture context scrolls with the search/editor/scanner so full-size text does
  not consume a fixed camera area. Cancelling capture returns to the unfinished
  review. Failed manual saves and partial Apply failures retain entered values
  and stable food identities for retry. A retry rechecks previously saved
  foods and refuses deleted or modifier-only records without resurrecting them.
  Label-read handoffs retain their originating person and household: an
  identity change expires the continuation before another editor can open or
  an old food can be written into the new household.
  A food explicitly saved during capture
  stays in the shared library if recipe review is later cancelled; Apply is
  not a new atomic transaction across all those food saves. This adds no paid
  AI operation beyond the existing user-selected Read label action.
- **Missing data never blocks:** an ingredient with no nutrition match is included with what's known; the recipe is flagged as having **incomplete data** rather than blocking the save.
- **Fail-soft:** on AI or network failure mid-import, input is preserved (saved as a draft) with a clear message and a retry — nothing the user entered/captured is lost.
- **Image handling:** screenshots/photos are **resized/compressed before** being sent to the API (cheaper, faster); originals are **discarded after successful extraction**.

**Measurement fallback in match review (added 2026-12-15).** This section
previously described no extra paid AI action in match review. There is now
exactly one, and it is opt-in per use.

- **A button, pressed on one line.** No AI runs on ordinary search, on a
  keystroke, on opening a recipe, or on an automatic recalculation. The offer
  appears only on a line that nothing published covers, beside **Enter
  weight** and **Skip**, and it names the cost on its face every time.
- **Verified reference first.** The request carries the line's own text, the
  quantity, the food it is matched to, and the candidate measures Hearth
  already holds — and nothing else: no other line of the recipe, nothing
  about the household, no logs. A reply naming one of those candidates is
  checked by locator *and* form, and the grams are then taken from the
  record. The model contributes a choice, not a number.
- **A citation establishes nothing.** A reply that quotes a source while
  naming no candidate that was sent is a guess with a footnote. It is
  accepted as an estimate or not at all, and the footnote is not stored.
- **The estimate path is labeled and editable.** An AI estimate shows as a
  guess in words as well as styling, lists up to three short assumptions,
  offers the weight for editing, and then **Use estimate for this recipe**,
  **Enter weight** or **Skip**. Editing the number does not promote it: a
  corrected guess is still a guess. An estimate is never written to the
  curated library and is **never offered as a household rule** — that option
  does not exist on the sheet. A later real measurement replaces it, and the
  AI provenance survives confirmation and travels into new log snapshots.
- **"Insufficient information" is a permitted answer** and is treated as an
  answer, not a fault: the cook is handed the scale rather than an error.
- **Failure leaves the manual routes standing.** A spent budget says so and
  does not offer a retry, because asking again that month cannot help.
  Timeouts, being offline, and a reply that fails checking all fall through
  to **Enter weight**. Nothing here ever replaces a matched food's real
  nutrition with AI macros — the fallback produces a weight, never a macro.
- **Cancellation and late results are the same rule.** A reply that arrives
  after the cook has moved on is discarded rather than applied to whatever
  they moved on to.

### 5.4 AI Recipe Generation (agentic chat)
- A **chat-style section** where the user describes what they want ("a high-protein weeknight pasta for two, no shellfish") and Claude generates a full recipe in Hearth's standardized format (sectioned ingredients + steps, yield, times).
- **Conversational refinement:** the user iterates ("make it spicier", "swap chicken for tofu", "cut the carbs") until aligned on the recipe.
- Runs through the same Edge Function → Claude API path as import.
- **Save-to-library hand-off:** once aligned, the generated recipe drops into the recipe system exactly like any other recipe — so it immediately flows into cook-along, scaling, the planner, and shopping with no special-casing. Same mandatory review-before-save step as import.
- **Context-aware:** the generator reads the user's **food profile** (dietary preferences, dislikes, allergies, default macro targets) so it tailors recipes without the user re-stating constraints every time.
  - **The profile is an instruction to the model, not a filter on its output.** *(Stated
    December 2026, review N08.)* Allergies go into the prompt as a hard constraint and
    nothing downstream checks the recipe that comes back. That is a reasonable mechanism
    — and it is why no screen may say "never used" or "never uses". The app says what it
    does: Hearth is **told** to treat an allergy as absolute, and the ingredients are
    still worth reading before anybody cooks. Review-before-save (§5.3) exists because
    generated content is not trusted; a sentence promising the output is safe unread
    contradicts the one rule that makes generation safe to ship. If a deterministic
    ingredient check is ever built, this wording is what changes with it.
  - The saved restrictions stay **visible while a recipe is being written**, so nobody
    has to wonder whether the allergy was remembered.
- **Verified nutrition:** generated recipes are **not** trusted on AI-estimated macros. At save time their ingredients are run through the real OFF → USDA lookup (same chain as import); the model's own numbers are only a fallback for ingredients that can't be matched, and are labeled as estimates.
- **Privacy:** the generation chat is **private to each user**, not a shared household surface. The resulting recipe becomes part of the shared household library once saved, like any other recipe.
- Generated recipes are tagged `source = AI-generated` for provenance.
- **Later enhancements (deferred):** "cook from what I have" (generate from on-hand ingredients) and whole-week plan generation. Single-recipe generation ships first.
- **Fail-soft:** on AI/network failure mid-generation, the chat and any in-progress recipe are preserved with a retry — no lost work.

### 5.5 Food Data & Barcode
- **Lookup order:** personal/household library → Open Food Facts → USDA FoodData Central (Branded, 2M+ UPC-searchable) → manual entry.
- Barcode scanning: individual food logging **and** in-recipe ingredient capture.
- **Barcode miss → manual entry**, saved to the personal library and searched first on future scans.
- Store-brand coverage (Kirkland/Publix) is patchy in OFF; USDA Branded is the main backstop. **Nutritionix** noted as an optional paid phase-2 source if gaps annoy.
- **Serving sizes:** per-food defined serving options (tbsp, tsp, cup, g, item, etc.), each mapped to macros.
- **Bulk seeding (lifted from §12 deliberately).** §12 names food-data coverage as the single biggest threat to the success bar, and its own mitigation is to make the household library the primary path rather than a fallback. Filling it one barcode at a time does not get there, so a **library seeder** (`dart run tool/seed_foods.dart`) loads reviewed foods in batches. It signs in as a household member and writes through the same `upsert_food` RPC the phones use, so RLS, household scoping and the package-nutrition validation all apply unchanged; it never holds a secret key and never writes raw SQL. It has **no delete path**: a row is created, updated in place, or held. An existing food is only ever touched as a one-for-one replacement the user approved by id, and a row the seeder wrote but which has since changed on a device is held rather than reverted — **user overrides win** (§4) applies to the seeder too. Production needs an explicit flag, a typed confirmation, and the same batch having passed verification on dev first; the target is identified by its project ref, never by which config file it came from.
- **A reviewed batch file is the §5.3 review, for tooling.** Non-negotiable 4 requires a human review before anything automated writes user data. For a seeding run that review is a generated file listing every value, the source of each value, what the pack category decided, and every flag — approved row by row in the batch JSON, which is the single source of truth. Nothing is written until a row says so. A screen is the right shape for one food arriving from a barcode; a file is the right shape for fifty with citations, and the rule is the same either way.
- **US pack conventions.** How a product is bought decides how its amounts read, and that is a rule per category rather than a judgement per food: fresh meat runs the pound-and-ounce ladder, cans and jars are pinned to **ounces** so a 15.25 oz can is never promoted to pounds, liquids lead with fl oz and cups, produce with the piece. The category also decides the order serving options are written in — the first is the food's default — and whether a container serving exists, which is what lets "2 cans" resolve through the package relationship. It decides **nothing numeric**: no density, no factor crossing volume and mass. §4's rule stands, and missing data still never creates a universal cup-to-ounce factor. A product whose US convention is genuinely unclear is flagged for a decision rather than guessed.

### 5.6 Daily / Weekly Planner + Logging
- **Day macro columns.** Show logged protein, carbs and fat against the day's targets in the collapsed summary. Each occupied meal shows its combined kcal, protein, carbs and fat above its entries. Include planned portions in the meal only, identify mixed meals, and qualify totals when saved or planned nutrition is unavailable. Reflow the labels alongside their values at larger text sizes.

- **A recipe portion may be weighed instead of counted.** *(Lifted from §12
  and amended December 2026, review N12.)* Optionally record the **finished
  batch weight** and how much was eaten, and the share of the pot becomes the
  portion: 320 g of a measured 1,600 g batch is a fifth of it. **The batch
  weight is the cook's measurement and is never derived** from summing raw
  ingredient weights — water leaves a braise and enters a risotto, so a
  derived yield would be a confident wrong answer about the number that
  decides the whole portion. Servings stay the default when nothing was
  weighed, which is every meal logged before this existed. The basis is
  frozen into the log beside the macros (§4), carrying the recipe's yield as
  it stood at that moment, so two batches of one recipe may weigh different
  amounts and two people may take independent shares of one pot. A portion
  corrected afterwards keeps the record as invalidated evidence rather than
  deriving a weight nobody measured. This is **not** leftovers draw-down,
  which remains deferred: nothing is carried forward between meals.

- **Pinned foods are personal.** *(Review N13, December 2026.)* A food
  somebody reaches for daily can be pinned, with the portion they log it as,
  so it stays reachable after it drops out of recents. User-scoped, like a
  favourite recipe, and **deliberately not a household ingredient default**
  (§5.3): a default changes what every recipe in the house matches a wording
  to, for both people, while a pin changes only what one person is offered
  when they log. A pin is reconciled by whole-table replacement rather than a
  soft-delete flag, which is how an unpin travels between devices — see the
  note on that mechanism in §7.1.

- **Combined plan + track in one view.** Each day/slot supports a *planned* state and a *logged* (actually eaten) state.
- **Week can show meals or nutrition.** First use opens **Meals**, with seven
  dated rows, dinner names first. *(Amended November 2026, against board C2.)*
  It was seven bordered cards with an expandable breakfast/lunch/snack
  disclosure on each, which is seven taps to answer one question about the
  week, on the one screen whose job is to be read down a column. It is now a
  date in its own gutter beside that day's dinner, separated by rules, with
  **one** "View other meals (n)" link at the foot of the week. Opening it
  exposes every slot and brings back each slot's Add action, so adding a
  second dinner is one tap behind the link rather than a row of buttons under
  every dinner. An empty day carries the outlined "+ Plan dinner" the board
  draws. Nothing was removed; the relocations and the tests that exercise
  them are in `docs/design/ui-redesign-2026-11/REACHABILITY.md`.

  Each Add action captures its own row's date and slot for the existing
  portion review; it does not log anything by opening. Tapping the date opens
  that exact Day. Planned/logged labels and saved historical names stay
  visible. This is the current person's plan, not a shared household diary.
  *(Phase 2: UX-045, Group 17.)*
- **Meal sources work the same from Day and Week.** Open the current recipe
  or food without changing the plan. Eligible planned recipes offer Cook at
  the full saved recipe yield; personal portions do not become batch sizes.
  Unavailable sources are explained, and a removed food serving remains
  explicit when opening current details.
- **Keep the Week choice on this device.** Meals / Nutrition is remembered
  locally, with an explicit choice taking precedence over a late preference
  restore. A failed save keeps the chosen view open and offers Retry. Nutrition
  retains its existing comparison, totals and target controls. Day remains
  the primary Plan destination. At compact widths or large text, Week uses one
  menu for Day / Week Meals / Week Nutrition so another selector does not push
  the first meal or nutrient amount below the initial viewport.
- **Dates stay readable before the first meal or nutrition figure.** On a
  narrow screen or at enlarged text, Day and Week put the date on its own
  line above their existing date actions. A compact **Day view / Week view**
  menu replaces the two segments when space is scarce; ordinary phone and
  desktop layouts retain the direct Day/Week choice. Redundant headings give
  way before text size or touch targets do. Compact nutrition leads with the
  complete consumed amount and unit, letting its target and status wrap
  separately instead of keeping a long sentence. Planned calories retain their
  explicit qualifier, and each Week amount keeps its day identity. Full date
  and year are available to screen readers; dates outside the current year
  and ranges crossing a year also show the year visibly. Previous, Today, Next,
  Copy and saved-week actions retain their meaning. The date header scrolls
  with its content.
  Copy/move date choices, title and count can scroll at large text, while
  Cancel and the confirmation action wrap within the sheet and stay reachable.
  *(Phase 2: UX-087.)*
- **Every row of the week carries its figures, logged or not.** A day that
  has not been eaten yet shows `0 / <target> kcal` and its protein against
  target, not a dash. The week exists to be read down, and figures that
  arrive a day at a time give a Monday seven dashes and no column at all.
  A zero *is* a claim, and it is answered in words rather than by
  withholding the number: `nothing logged`, `nothing logged yet` and
  `logged as nothing` are three different days and say so — the §6.3 rule
  about never carrying meaning in colour alone, applied to punctuation.
  - **A zero needs a target to mean anything.** With one, `0 / 2200 kcal`
    is none of the day's allowance spent yet. With no target at all there is
    nothing to frame it, so an untouched day keeps its dash and a logged one
    still shows its own figure without a denominator (UX-053).
  - **Two states have no figure and must not be given one.** A logged day
    whose saved nutrition is missing does not know what it ate, and a
    partially covered one knows a subtotal and says that it is one. Neither
    gets an invented intake or protein figure; both still show what the rest
    of the day's plan would add, because a plan is knowable when history is
    not.
  - This is a deliberate reading of the two halves of the UX review that
    pull against each other here — "always show consumed kcal" (UX-053)
    against "treating an empty day as zero intake" (A.1 item 8, UX-054).
    The display shows the zero; the weekly *arithmetic* does not change, and
    `WeekSummary` still excludes untouched days from an average.
- **Meal slots:** preworkout, breakfast, lunch, dinner, snack — in the order
  they are eaten, which is the order they are shown. *Preworkout was added at
  Brendan's request after v1.0.2 and amended here in the same change; it is a
  fixed slot like the other four, shown to both users, and it is food logging
  rather than the exercise tracking §12 still excludes.* Adding another slot
  means editing four places, and only three of them fail if you miss one:
  this line, the `MealSlot` enum (`meal_slot_test.dart` goes red), the
  `meal_slot` column's CHECK constraint in a **new** migration (the app
  strands every write of the slot if you miss it), and the slot array in
  `supabase/tests/schema_guards.sql`, which SQL cannot read off the enum and
  which therefore goes on quietly testing the old set.
- **The destination determines the primary action.** A new meal on a future
  calendar day defaults to **Add to plan**; logging it as eaten is an explicit
  secondary action that names the destination. Today and past days keep
  **Log it** first. Editing a planned portion defaults to **Save planned
  portion**, with a separate action to log it. Editing an eaten portion keeps
  the frozen-basis correction described below. Recent-item shortcuts and the
  restaurant handoff follow the same date and intent rules; choosing Tuesday's
  dinner must not silently record that it was eaten. The open sheet retains
  its original planning or logging intent across midnight, so time passing
  cannot change what its action saves. *(Phase 2: UX-041.)*
- **Saving commits the typed portion.** The save action reads edited input
  without requiring keyboard Done first, including assignment across several
  days. Focusing or saving an untouched rounded display does not change the
  stored portion or its nutrition basis.
- **Open a meal without saying it was eaten.** Tapping a meal's name or
  content opens its recipe or a read-only summary of the current food. A
  separate large, labelled check keeps log/unlog to one tap. Opening a source,
  starting Cook and returning leave the plan, personal portion and frozen log
  unchanged. Planned cooked recipes with directions offer **Cook** using the
  recipe's full saved yield; the person's planned portion is not a batch size.
  Recipe detail retains its existing explicit scaling control. Restaurant
  meals and foods do not get a direct Cook action. *(Phase 2: UX-051.)*
  Missing or deleted sources receive an explanation rather than active source
  actions. A food whose selected serving was removed can still open its current
  details, with that missing basis explained; it is not silently re-costed or
  logged as zero. Current food details are read-only for both household and
  global foods and do not claim to show a past log's frozen nutrition. Existing
  More/long-press actions and swipe-delete Undo remain available.
- **One-tap Log and Unlog offer an exact Undo.** The Day row's check still
  acts immediately, then offers **Undo**. Undo restores the entry's previous
  planned/logged state, portion, saved name, nutrition, coverage, original
  entered amount and recording time; it does not recalculate an old meal from
  today's recipe or food. Restoring a planned entry also removes the snapshot
  and logged time created by the tap. *(Phase 2: UX-051, Group 11.)*
  - If that entry has changed again, moved or been removed, explain that it
    has changed and leave the newer state alone. Changing it away and back
    still counts as a later change. Repeated Undo never creates another meal
    or another restoration. A normal sync confirmation of the same meal does
    not expire Undo merely because the server timestamp or JSON formatting
    changed.
  - The offer belongs to the active account, household and local session.
    Leaving that scope expires it. A storage failure leaves a safe retry;
    retry still checks that the entry has not changed. The feedback and its
    action remain readable at large text sizes and usable with assistive
    navigation.
  - This covers the existing Day row's one-tap check. New-entry logging,
    portion corrections and a durable undo history are separate scopes.
- **Changing a portion is visible, not a gesture you have to know.** Each
  meal row carries a way in to Edit portion and Remove. Long press stays as a
  shortcut for those who know it, and one tap still logs and unlogs — but a
  long press is not an affordance: nothing on the row drew it or said it was
  there, so it was something you knew or you did not. (The gesture *was*
  exposed as a semantics action, so a screen reader could reach it; what was
  missing was any indication that there was anything to reach.)
- **A sweep cannot miss what it was never told about.** The surfaces the
  accessibility sweep visits are declared in one list, and a guard reads the
  source and fails when anything opens a sheet or a dialog the list does not
  mention — either as swept, or as not-yet-swept with a reason. What is
  uncovered is written down rather than unknown.
  - The guard finds **sheets and dialogs**, because those are a call it can
    recognise. It cannot find a surface that is a *branch* — rings behind a
    Details toggle, or the far side of a ternary in a builder — and two of the
    three misses that prompted this were exactly that shape. Those depend on
    the list being written by hand, and deleting one from it fails nothing.
    A shorter list is not a smaller app.
- **One labelled way in, not a stack of icons.** *Add recipe* opens the four
  ways a recipe gets into the library: write one, import one, build what you
  ate out, or have Hearth generate one. Three of the four used to be icon-only
  buttons stacked up the corner of the screen, so what they did lived in a
  tooltip — a hover, on a device with no pointer — and the stack grew by one
  every time another way in was built. Nothing in the sheet is hidden or
  disabled when the server is unreachable: each destination explains its own
  unavailability in its own words, and a greyed-out row with no reason is
  worse than one that tells you why when you press it.
- **A meal built from a menu lands on the meal it was built for.** The
  restaurant builder starts on the day screen — a particular day, a particular
  slot — and ends three screens later in the recipe editor. A typed intent
  travels with it, so the editor saves the recipe *and* adds it where the
  build began, planned or eaten according to that intent; before, it saved
  and stopped, and the meal somebody was in the middle of logging was never
  logged. The day and slot are never re-derived at
  the far end, because what is recoverable there is *today's*: a dinner built
  for last Tuesday must not become tonight's. The button says which meal it is
  about to write to, and the reviewed nutrition is frozen once when logged.
  Opened from
  the recipe library there is no meal in progress, and an ordinary Save is the
  right ending.
  - **The recipe is written first and the meal second, so the second can
    fail on its own.** When it does, the recipe stays written, the editor
    stays open, and it says so — that is the retry. The editor remembers the
    recipe it just saved, or the retry would mint a fresh id and leave two
    copies of the same restaurant meal in the library.
- **Leaving a section and coming back lands where you were.** The shell
  remembers which destination was open in each section, so Home → Nutrition
  returns to the plan you were reading rather than to the recipe library.
  Session-only and cleared when the account changes: where you were three days
  ago is not where you want to be on a cold start, and the launch choice is
  what answers that.
  - Search and filter choices already survived, because they live in
    providers rather than in the widget tree. Worth checking rather than
    rebuilding.
  - **Scroll position does not survive, and is not yet addressed.** The tabs
    live in an `IndexedStack` that is disposed when the shell route is left,
    and the route's storage bucket goes with it — so keeping offsets means
    holding them in a provider and restoring them in every scrollable, on
    five screens. Its own change.
- **The app can open on today.** *Opens on* offers the home screen, Today,
  and each built section. A section opens on its first destination — which for
  Nutrition is the recipe library — so someone who opens Hearth to log lunch
  had no way to ask for the day itself. The stored value carries no date: what
  "today" means is resolved when the app opens, since a stored
  `/plan/2026-09-07` would open on the seventh for ever. Choices already
  stored keep their meaning, and anything unrecognised still opens on the home
  screen.
- **New food logs retain the amount that was entered.** A versioned optional
  receipt inside `macro_snapshot` stores the parsed number, raw unit or named
  serving, normalized serving count, and frozen conversion and nutrition-serving
  definition. A row can say **125 g · logged**; **View logged details** presents
  the frozen name, amount, seven nutrients, stored coverage, approximation
  qualifier and recording time. Current library details are a separate action.
  Missing or deleted foods do not prevent reading or correcting saved history.
  Numeric precision is retained; literal spelling and trailing zeros are not.
  *(Phase 2: UX-040.)*
  - An open planned-food editor keeps an entered amount when the food updates,
    resolving nutrition and the saved receipt from one current definition.
    Pending keyboard input retains its original unit. If that unit, food or
    selected serving disappears, the editor asks for a valid portion instead
    of saving a guessed conversion or zero-nutrition replacement.
  - Corrections use only the saved conversion and nutrition basis. Switching
    a 125 g log to ounces or to its original named serving does not consult a
    changed food, serving size, density or package relationship. Moving a log
    changes its diary placement, not the snapshot's original recording time.
  - Older food logs show their saved serving count and explain that the
    original entered amount was not recorded. They do not acquire gram/ounce
    conversions from today's food or device preferences. Recipe portions remain
    servings-based. Unsupported or malformed metadata stays opaque and travels
    through save, sync and JSON export; stale metadata cannot mislabel a changed
    count or become valid again accidentally after a later correction.
  - **Log again** is a new log using the current food and the stored serving
    count, with a newly captured named-serving basis. It never copies a prior
    raw amount while repricing it against a changed serving. One-tap logging of
    a planned food similarly records its current selected named serving.
    Preserving raw input from an earlier **Plan only** save until that later log
    requires separate planned-portion storage and is outside this group.
- **A portion correction is costed on the basis the meal was logged on.** The
  snapshot holds the total and the portion it was for, so one serving's worth
  is the one divided by the other — never what the food says today. This is
  the one screen that writes a new snapshot over an old meal, so it is the one
  place rule 3 can be broken from the inside: a pot logged at 170 kcal, its
  food corrected to 200 months later, became 200 when its portion was touched,
  and half of it became 100 rather than 85. Coverage comes from the snapshot
  for the same reason — how much of the day those numbers spoke for is part of
  what was recorded. So are its name and the moment it was eaten: a correction
  that renamed a June meal to whatever its food is called today, and stamped
  it with today's clock, would move it above today's meals in the recents list
  — which orders by exactly that — and have the export say it was eaten in
  September. A *planned* entry still costs what its food costs today, which is
  the point of a plan.
- **Log in the food's own servings.** A food knows several — "170 g pot",
  "100 g" — and the portion can be *entered* in whichever of them suits, so
  half a pot is half a pot rather than something to work out as a multiple of
  something else in a kitchen. A 170 g pot read as 100 g units is 1.7 of them,
  the same food either way.
  - **What is stored is always a count of the default serving**, whatever it
    was typed in. That is what `servings` has always meant — a meal's macros
    are rebuilt from `defaultServing` when it is projected or repeated (a
    *correction* is costed on the frozen basis, see above) — so a count stored
    in any other unit is reinterpreted later.
    An early version of this stored the typed unit, and re-opening a meal
    logged as 1.7 × 100 g and pressing Update turned 170 kcal into 289 with no
    keystroke, which is rule 3 broken from the inside.
  - A serving that cannot be written as a multiple of the default one — a
    volume against a mass, with no density the food carries — is **not
    offered**, rather than offered and mis-stored (§5.5: a figure nobody
    stated is not invented). Recipes stay servings-based.
- **The day opens on its meals, not on a picture of them.** The summary is
  compact by default — calories against the target with what is left or over,
  the three macros, and all three minor nutrients. It keeps the distinctions
  the bars make, because they are the point: a dash where nothing has stated
  a value, and a "≥" where the total is a floor rather than a figure. A
  partial total printed bare reads exactly like a complete one, which is the
  defect this column exists to prevent. The rings and slim bars are one tap
  away behind *Details*, and the choice is read off the device before the
  first frame the way the theme and the launch screen are. With the rings shown, the first logged meal sits 855 points down
  an 844-point screen at ordinary text: on screen only in the sense that its
  heading is, with everything the heading labels below the fold.
- Add individual foods or recipes (recipe added as N servings) to any slot on any day.
- **Explain a daily nutrient total.** Each of the seven totals in compact and
  expanded Day opens its captured date's **Logged meals** contribution list
  and a separate **Missing information** section. Show the saved name,
  logged portion, nutrient amount and package-approximation qualifier. Read
  only frozen snapshots: current foods, servings and targets never re-cost
  the receipt. Known zero, unknown, partial and older unrecorded coverage
  remain distinct. A partially known meal may appear in both sections, but
  its amount is counted once. *(Phase 2: UX-056.)*
  If an older logged meal has no saved snapshot, neither Day nor Week may
  substitute the current food's nutrition. Mixed days show the known saved
  subtotal with an incomplete-history qualifier; days with no available
  snapshots show **unavailable**, distinct from zero and **Nothing logged
  yet**. Remaining amounts and target verdicts do not treat incomplete
  intake as complete. Weekly averages exclude days with missing saved
  history and disclose that exclusion; genuine logged-zero days still count.
  Percentages describe the known sum only when it is finite and positive,
  all contributions are nonnegative and coverage supports that statement.
  Partial totals say **of known total**; unavailable, signed and legacy
  coverage cannot support a percentage. Shortened numbers say **about** and
  preserve tiny nonzero contributions. Empty days remain openable with an
  explanation rather than fabricated nutrition.
  A row opens **View logged details**. **Improve future logs** explicitly
  opens the current household food or recipe; a global food opens the
  existing reviewed copy flow. Editing current facts never changes history.
  Missing sources keep saved details readable while explaining why a current
  editor is unavailable. Changing account or household expires the receipt;
  correction or current-source handoffs also verify the captured meal still
  exists unchanged on that date. Deliberate editor/portion actions close the
  receipt before entering the established flow. Target editing stays a
  separate labelled action. No new nutrients, AI calls or schema are added.
- **Week starts Monday.**
- **Weekly summary view:** per-day totals for the four tracked macros — **calories, protein, carbohydrates, fat** — across the week. Tap a day to see slot-level detail.
- **Minor nutrients (fiber, sodium, cholesterol).** *Lifted from §12 at Brendan's request, v0.9.* Three optional nutrients carried alongside the four macros, and unlike them **nullable — null means unknown, never zero**. Every source Hearth already reads gives all three (Open Food Facts and USDA return them in the payload the adapter is already fetching; a US nutrition label is legally required to print them), so they cost no extra call.
  - **Optional targets, and not members of `MacroKind`.** *Amended v1.1 — the original text said "never a target", which stopped being true at schema v22.* `macro_targets` carries a nullable `fiber_g`, `sodium_mg` and `cholesterol_mg`, and the day and week screens show progress against them. They stay out of `MacroKind`, which drives the four macros' own progress, because these three do not behave like those four: **fiber is a floor to reach, sodium and cholesterol are ceilings to stay under**, and a screen treating all three alike would be wrong about two of them. Calories stay the primary focus and the four macros stay secondary; these sit below both.
  - **The heading says what the numbers are; the span is its own line
    (review N15).** They are daily figures, and "Weekly targets" described
    them by the period they apply to — so a form full of daily numbers was
    headed with the wrong word. "Daily targets", then "Applies to December
    7 – 13" beneath it. The day's own route to them reads as a verb
    ("Change this week's targets"), because it is a button and a screen
    reader reaches the first word first.
  - **A reference figure says it is a reference (review N15).** A bar
    measured against a Daily Value and one measured against a number the
    household chose look identical on screen, and they mean different
    things: one is a goal somebody set, the other is a standard standing in
    until they do. The bar names the difference in words — never by colour
    or position — and only where there is a comparison to qualify.
    `MinorProgress.isAuthoredTarget` carries the answer from
    `MacroTargets.hasOwnTarget` to the widget, which has the resolved
    target and no longer knows where it came from.
  - **A blank target means the Daily Value, not "no target".** 28 g fiber, 2,300 mg sodium, 300 mg cholesterol — the FDA's figures for a 2,000-calorie diet, in the code as `MinorNutrient.dailyValue`. They are a **default to measure against, never personalised advice**: "612 mg sodium" means nothing until it sits beside 2,300. A household that sets its own number overrides them; nothing here recommends a number to anybody. If these figures are ever changed, check current authoritative guidance rather than carrying an old reference value forward.
  - **Partial totals are reported as partial.** A recipe where five of eight ingredients know their fiber reports the fiber it can see and says how many it could not — §4's "incomplete data flags, never blocks", not a new rule. The alternative, null unless every ingredient knows, would render them blank essentially always.
  - **Unknown never renders as zero.** A food with no fiber data showing "0 g" is a wrong number where no number was the honest answer.
- **Macro targets:** manually authored daily targets, private to each person.
  On a reviewed Save for the current week, **Use these targets each new week**
  defaults on. Once enabled, choose **This week only** or **From this week
  onward**; an existing exact-week exception defaults to **This week only**.
  Earlier and future weeks can receive exact-week edits only. An ongoing
  decision starts at the current Monday and never changes earlier weeks.
  **Stop carrying forward after this week** preserves this week's saved
  values and explicit future exceptions; other later weeks have no targets.
  Existing weekly records remain weekly choices until the person opts in
  through Save. No automatic backfill or future weekly copies are created.
  All seven authored values, including optional nulls and explicit zeroes,
  are retained. Day and Week show the source beside **Change**. Ongoing
  decisions and explicit stops sync privately and are included in food-data
  exports. Goal presets remain a later option. *(Phase 2: UX-052.)*
- **Targets are optional to seeing intake.** Daily totals always show what
  has been logged: calories, protein, carbohydrates, fat, and the available
  minor nutrients, retaining unknown and partial-data labels. Without a
  target set, totals have no denominator or progress judgment; **Set targets**
  is a quiet action and **Details** remains available. An empty diary says
  **Nothing logged yet**, rather than implying a recorded zero-intake day.
  Within a target set, only positive macro targets produce comparisons;
  the existing minor-nutrient Daily Value defaults remain as specified above.
  *(Phase 2: UX-053.)*
- **At-a-glance tracking:** a **remaining-for-the-day** view ("142 g protein left") with over/under **color coding**, not just totals. **Calories are the primary focus**, with the three macros secondary.
- **Portions are fully independent per person.** You and your partner each log your own amounts against your own targets; no shared portion math.
- **Meal-prep assignment:** assign a specific recipe at a specific serving size to a meal slot across **multiple selected days at once** (e.g., "this batch is my dinner Mon/Tue/Wed") — one action, not adding it day by day. Distinct from copy-day (which copies a whole day's contents).
- **Copy day:** to a single day, to multiple selected days, and as a repeating pattern (all three).
- **Week templates:** save a good week's plan and reuse it. **Built in phase 5.**
  Entries are kept by weekday, not by date, so a template outlives the week it
  came from. Applying is **additive** and reports how many meals it added — it
  never clears a day first, because silently deleting a planned week is
  unrecoverable. Applied meals arrive **planned, never logged**, the same rule
  copy-day follows (§4).
- **Fast entry:** recents, favorites, and "log again" surfaced in the logging flow for quick daily use. (Research: logging speed is the single biggest driver of whether a tracker gets used — "every extra tap is a tax you pay three times a day.")
  - The no-search picker shows existing personal recipe **Favorites**, then
    meal-relevant **Recents**, with **All recents** one tap away. **All / Foods /
    Recipes** scopes are optional filters, never a required step before
    searching. Recent rows show their remembered portion and a separate
    portion-edit action; repeating today's or a past day's meal retains its
    instant action and serving-option identity. *(Phase 2: UX-039.)*
- **Planned → logged:** confirming a planned item as eaten is **one tap by default**, with the option to adjust the portion.
- **Partial servings:** a portion stepper at log time (e.g., 0.5× a plated serving). *[Flagged for review — Brendan to refine this UX against a live draft.]*
- **Log without a plan:** logging never requires a pre-existing plan entry — eat something unplanned and log it straight to today.
- **Backdating:** any day is editable (forgot to log yesterday, etc.); frozen snapshots keep past integrity intact.

### 5.7 Shopping List + Walmart Adapter
- **A row says what you can weigh, and keeps what it knows (review N16).**
  A 227-gram need printed itself "8.01 oz" and a 1,600-gram one "3.53 lb":
  exact, and two decimal places of a figure nobody can weigh out, because
  the hundredths came from the conversion rather than from anything a
  recipe asked for. The row rounds to the nearest tenth and the list keeps
  the exact number — the arithmetic underneath is untouched, and only the
  display changes. A package's *printed* weight is the other case and keeps
  its precision: a 14.5-ounce can is not a 15-ounce can, whatever the
  arithmetic says. Purchase counts round **up**, and only for a genuinely
  known package.
- **A row's context is lines, not a chain.** "Added by hand", "recipes call
  for 2 cans" and "have 1 lb" are three unrelated statements, and joining
  them with dots or commas wears one sentence over three facts. Each gets
  its own line; a screen reader hears them as one sequence, which is the
  one place a chain is the right shape.
- **Rebuilding from the plan says what it will do first.** The counts, not
  just the rule: "replaces what the plan put here" reads very differently
  against two lines and against twenty. Hand-added and ticked rows survive
  a rebuild, which the sheet has always said and can now quantify.
- **The list is filled by adding to it. Building it from the plan is one way
  in, not what the list is.** *Amended v1.2 — the original built a list from a
  date range and treated everything else as a correction of what came out.*
  You open the Shopping tab, add a recipe (at a number of servings) or a food,
  and Hearth expands it into ingredient lines, aggregating and tagging stores
  exactly as a build from the plan does. What put each amount there is
  recorded per line, so the two ways in coexist: a rebuild replaces the plan's
  share and leaves everything added by hand alone. **A recipe added by hand
  and the same recipe in the plan both count** — two occasions is two lots of
  ingredients, and a total that quietly absorbed one of them would send
  somebody home short.
- **The list is not pinned to dates.** A recipe added on Saturday belongs to
  no week, so the list header states what is left rather than a range. The
  date range is a parameter of the build from the plan and lives with it,
  behind Manage list.
- **Shopping opens on what remains.** Remaining / All switches between the
  outstanding checklist and the complete list without removing records.
  Bought counts explicit check-offs; At home counts amounts covered by known
  on-hand quantities. Other zero-need cases must not imply that something was
  bought or is in the cupboard. Store groups and manual order survive the
  filter, including reordering with completed rows hidden. Holding a displayed
  row steady during a gesture does not make its old quantities authoritative:
  actions use the latest received record. *(Phase 2: UX-058.)*
- **Add item is the primary shopping action.** Share/export and the existing
  assistant entry live under a labeled More action. Explanations belong with
  the action they explain. At large text, controls may move into the scroll
  content so persistent chrome does not consume the checklist; touch targets
  and system text scaling remain intact. Opening an export still leads to its
  existing review before any external handoff. *(Phase 2: UX-058.)*
- **A source can be taken back off.** Removing a recipe removes its ask from
  every line it contributed to, and lines left asking for nothing go —
  unless they have been ticked or edited, which are decisions about the shop
  that outlive the recipe that prompted them.
- **The whole list can be cleared, after being asked, with an undo.** The
  undo puts back the lines that are still missing, onto the list as it stands:
  anything added since is somebody's newer decision and wins by key. It is one
  write rather than one per line — the same rule as a single-line undo, not a
  restore of a snapshot.
- **An answer is applied to the list as it stands, not as it was asked
  about.** Editing the list by asking sends the list and gets back a set of
  changes, and those changes land on whatever the list is when they arrive —
  so a line ticked off in the aisle while the answer was being worked out
  survives it. If the list has been rebuilt for a different range in the
  meantime it is a different shop, the answer is not applied at all, and the
  panel says so rather than guessing.
- **Undo takes back that answer and nothing else.** It reverses the changes
  the answer made, line by line. A line changed since is left alone and the
  count is reported — the newer edit is the one somebody meant, and quietly
  reverting it would be the same fault in the other direction. It is never a
  restore of the whole list as it stood before.
- **The range offered is the range the last build covered.** Opening Manage
  list shows the dates the current list was last built for, not "today plus
  six" regardless — build on a Friday for the weekend and the week after, open
  it on Sunday, and the range offered used to describe a different stretch
  from the one the lines came from, so rebuilding moved the list to match the
  label rather than the other way round. A range the user has adjusted is
  theirs and survives anything the list does; until they adjust it, the list
  speaks for itself. *(v1.2: the range is no longer shown over the list, since
  the list is no longer a week's worth of anything. It is shown where it is
  still true — beside the build it is a parameter of.)*
- **Dates are stepped on the calendar, never by adding hours.** A local day is
  23 or 25 hours long on the two nights a year daylight saving changes, so
  `Duration(days: n)` lands an hour either side of midnight and belongs to the
  wrong date. Every date in the app is a midnight key, so that is the
  difference between Sunday's plan and Monday's. `addDays` does it correctly
  and a test reads the source to make sure nothing goes back to the other way.
- Build from the plan, still: the planned recipes/foods over **an adjustable date range**, defaulting to today through the next seven days. Not a calendar week: shopping on a Friday covers the weekend and the week after, and never lines up with one. Already-logged entries are excluded — something eaten was already bought. Demoted in v1.2 to one of the two ways in, behind Manage list.
- **Aggregation:** two-stage. First, each recipe's sections are flattened to a single per-recipe ingredient total (duplicates across sections summed). Then duplicate ingredients across all the week's recipes combine into one line item. Optional/to-taste ingredients are excluded.
- **Mixed-unit aggregation:** when the same ingredient appears in different units across recipes (2 tbsp + 50 g butter), convert to one sensible unit **when density is known**; otherwise list both quantities under a single line item.
- **Units — recipe vs. purchase:** the list aggregates and displays the
  requested recipe units (e.g., "3 tbsp olive oil"). The Walmart review may
  translate a measured remaining need into packages only when a saved food
  already supplies a product ID, package size and the conversion evidence.
  Product discovery and live catalog matching remain deferred. *(Phase 2:
  UX-065, Group 18.)*
- **Manual items:** arbitrary non-recipe items can be added to the list (paper towels, coffee) via `is_manual`.
- **Plain items may have an amount from the first entry.** A name alone stays
  sufficient; an optional quantity and known unit records the ask without a
  second amount-editing visit. Decimal and fractional amounts are accepted,
  but an entered amount must be finite and greater than zero. Units describe
  the requested amount; they do not infer package contents or conversions.
  *(Phase 2: UX-061.)*
- **Paste a list, then review it.** Each nonempty line becomes one editable
  item. The review allows names, optional amounts and removals before adding
  the batch. Wording stays as entered apart from surrounding whitespace:
  ambiguous numbers and bullets are not silently interpreted, and no AI
  request is made. Exact normalized-name duplicates within the review or
  already on the list are identified and skipped, including existing matched
  foods with the same displayed name. Renaming resolves a duplicate; saving
  never replaces an existing line's quantity, check-off or on-hand decision.
  *(Phase 2: UX-061.)*
- **An addition uses the latest local household list when saved.** Validate
  the whole batch before changing anything, then save accepted items and their
  sync work together. Report how many were added and skipped. A recoverable
  save failure retains the reviewed draft for Retry. The sheet stays open
  during saving; Cancel, Back and tapping outside can close an idle draft.
  A changed account or household requires a fresh review. This is local
  transaction safety and does not claim to resolve the separate cross-device
  conflict work in UX-059.
- **Seasonings are excluded by default.** Spices and salt are bought on their own rhythm, not per recipe; the existing `ingredient_match` "no match needed" rules already identify them. A toggle includes them for the shop where you do need them.
- **Quantities are editable on the list without touching the recipe.** 1.5 lb of beef becomes 2 lb because that is how beef is sold. An edited line is marked as edited and keeps showing what the recipes called for, so a later rebuild changing the total is visible rather than silent.
- **Needed minus Have equals Buy.** The amount editor labels a total-needed
  override as **Total needed**, keeps the original recipe need visible, and
  shows **Have at home** plus the calculated **Buy** amount. Known package
  counts accompany the purchase quantity. An unchanged formatted field keeps
  its exact stored value; mixed or unknown amounts remain explicit, and
  conversions require existing food/package evidence. *(Phase 2: UX-060.)*
- **An unmeasured ask stays on the list.** Covering its measured portion does
  not establish that the rest is at home. Until explicitly checked off, these
  lines remain in Remaining and in copy/search export, with the missing amount
  stated. They are excluded from a direct basket handoff rather than given a
  guessed complete purchase count; the export review explains the exclusion.
- **Ordering:** items can be dragged into the order you walk the shop in, and a new list inherits the last one's order — a hand-made order beats an aisle guessed from a name.
- **Chat:** the list can be edited by asking — add an item, set a quantity, mark something as already had. Tapping Ask sends the request and current list to the assistant; the existing flow applies the returned operations with an undo. Sharing with a shop remains a separate reviewed handoff. The missing before/after AI proposal review is recorded as UX-063; moving the entry under More does not implement that separate change.
- **Store tagging:** each food can carry a store tag (Costco / Publix / Walmart); tagging is flexible (single store or preference).
- **Pantry:** per line, how much you already have — 2 lb needed against 1 lb in the freezer buys 1 lb. An explicit whole-line check-off records Bought; known on-hand coverage is shown separately as At home. Still **not a maintained inventory** — on-hand belongs to a list, not to a fridge, and does not carry to the next list, because Hearth cannot see what you ate this week and a stale "you have 1 lb" is worse than asking again. *(Quantity-level subtraction was deferred in v0.8 and lifted at Brendan's request during phase 4; bought versus on-hand presentation clarified in Phase 2.)*
- **Grouping:** list groups by store; within a store, by the order you put the items in (see Ordering). Aisle/category grouping was considered and declined — an aisle guessed from a food's name is wrong often and correctable never.
- **Big user-review touchpoint:** the list is fully editable before any export — add/remove, adjust quantities, check off on-hand items.
- **Walmart export:** the swappable adapter builds a cart link from saved
  Walmart product IDs, a search link for the first remaining item, and the
  complete remaining list as text. It never discovers a product from its name
  or contacts a retailer by itself. Opening or copying requires a deliberate
  tap after review (rule 4).
- **Review package counts before leaving Hearth.** Each eligible row shows
  the saved product, remaining need and package count, such as **Need 600 g →
  2 × 400 g packs**. A known conversion supplies an editable starting count;
  an unknown conversion requires an explicit whole count or **Skip**. Counts
  and skips apply only to this trip, leaving saved foods and list quantities
  unchanged. An unmeasured or unresolved ask remains excluded, as does a line
  without a saved product. Each exclusion states why. *(Phase 2: UX-065.)*
  Different count nouns, such as scoops and containers, never establish a
  package conversion. Incompatible on-hand counts leave the remainder unknown;
  retain the stated need and amount at home in review/copy, excluding that row
  from the basket until resolved.
- **A quantity limit must be visible.** Counts range from 1–24, combined by
  product ID across rows. A calculated count above 24 is marked as limited and
  requires acknowledgment; duplicate-product rows whose combined count exceeds
  24 require correction or Skip before continuing. **Review at Walmart** names
  the handoff. Stock, prices and substitutions are confirmed there; opening a
  link never checks anything off in Hearth. **Copy the list** retains every
  remaining item, including skipped or excluded rows.
- **The review belongs to the current list and account.** Capture list and
  saved food facts together. Before and after preparing the adapter result,
  recheck relevant quantities, product/package definitions and account scope.
  If they changed, show the refreshed review, clear trip-specific choices and
  require another deliberate tap. Leaving the review or changing account
  expires pending handoffs. This does not claim live prices or stock checks.

- **Walmart links from screenshots.** The food editor can read a complete visible Walmart product URL from either nutrition/package photo in the same request, or from a separate screenshot selected beside the Walmart field. Only an unambiguous readable URL can fill a blank field. Existing values are retained; a different proposed link requires an explicit replacement action. The user reviews the editable field before Save; nothing opens or sends to Walmart automatically.
- **Transcription, not product matching.** A package name, UPC, cropped URL or uncertain item number never becomes a guessed Walmart listing. Server and client validate the Walmart host/product path, discard tracking parameters and retain the canonical product ID. A screenshot without nutrition data can supply only a link without changing nutrition/package facts. Images are transient, and the same authentication, size caps and monthly AI ceiling apply. Failed reads retain manual entry.

### 5.8 Onboarding & First Run
- **Minimal flow (~3 core screens, fast to productive):** create account → create-or-join household → set macro targets + units → land on an empty current week.
- **No seed content** for v1 — a new household's library starts empty (starter recipes reconsidered later). This is about what ships to a household on first run; it does not bar an existing household from bulk-loading its own food library with the seeder (§5.5), which is a tool Brendan runs, not content the app ships.
- **Food-profile questionnaire:** an optional **10–20 question** pass covering calories per meal, protein targets, and preferred meal types (bowls, soups, rice bowls, etc.), plus dislikes/allergies. **Skippable and resumable** — can be completed or revised anytime.
- **Adaptive over time:** the profile isn't static. Beyond the questionnaire, it evolves from real behavior — what the user actually logs and what they search/ask in the AI generation chat — so tailoring improves with use.

---

## 6. Design Language, UI & Navigation

### 6.1 Design language (warm / rustic / cozy)
Hearth should feel like a home, not a calorie cop — deliberately counter to the clinical white-and-neon-green look of typical nutrition apps. This direction is also on-trend: earthy, warm palettes are a recognized 2026 direction for wellbeing/lifestyle products, valued for reducing visual fatigue and reading as elevated/premium.

- **Palette discipline (60/30/10):** one primary surface tone, one or two neutrals, one accent.
  - Primary/background: warm off-white / "paper" cream.
  - Neutrals: dark wood browns / cocoa for text and structure.
  - Accent: a single hearth-glow tone (terracotta / warm amber) for actions and highlights.
  - **The numbers come from the boards, not from this paragraph.**
    *(Amended November 2026.)* Every shipped colour role is the median of a
    flat patch of an acceptance target, and `reference_measure_test.dart`
    holds each one against the pixel it came from. Two things that paragraph
    used to imply are wrong: the page is the *palest, warmest* cream in the
    picture and the tans are what sink — the old ramp had it the other way,
    with the page at its darkest tone and cards lifted off it — and a raised
    surface is **the same cream as the page**, because the boards draw one
    raised paper and a card is told from the page by its edge.
  - **"2–4 colors total" is about hues, not about named roles.** The palette
    is still two neutrals and one accent to look at, and it now carries more
    *roles* than it did: a selected row, today's band, a chosen segment, the
    tab you are in, and the room you are in. Each was measured off a board
    and each is a ground that carries text, so each is held to AA. Adding one
    is Brendan's call, not a quiet addition.
- **Typography:** a serif for recipe titles and headers (editorial, warm); a clean humanist sans for body and data.
  *(Named December 2026, review finding N24.)* The pairing is **Lora** for
  headings and food and recipe titles, **Inter** for body, controls, labels
  and numbers — font option 2 of the December exploration, approved against
  `docs/reviews/2026-12-10-nutrition/approved-font-option-2.png`. Both are
  SIL OFL and both are **bundled**, roman and real italic, because the app
  has to work in a kitchen and a shop with no network (§7.1); nothing is
  fetched at runtime. It replaced Fraunces and Source Sans 3.
  - Sizes are **painted sizes, not point sizes**. Lora's cap height is
    Fraunces' (0.700 em) so no serif size moved. Inter's is 0.7275 against
    Source Sans 3's 0.660, so every sans size was re-derived by that ratio —
    body is 14.5, not 16 — and the ink on the page is unchanged. A test that
    means "legible at arm's length across a counter" asserts the ink through
    `HearthTypography.sansInk`, which is the only measure that survives the
    next change of face.
  - Tabular figures belong to the figures. Lora's `tnum` widens the space
    glyph as well as the digits, so a mixed line draws through `FigureText`,
    which puts the feature on the numbers alone.
- **Texture & depth:** soft shadows, gentle rounding, subtle warmth — tactile rather than flat-clinical.
  *(Qualified November 2026.)* On the boards the depth is mostly an **edge and
  a rule**, not a shadow and a card. A raised surface is 1.03:1 from the page,
  so the hairline is what separates them, and the screens that are lists —
  the week, the shopping list, the meal rows — are ruled rows rather than
  bordered cards. Shadows survive where something genuinely floats over
  something else, such as a menu.
- **Dark mode:** theming built in from **day one** (design tokens / theme system), ship light first, dark available at/near launch.
- **Which one you get is the user's to say** — Settings offers follow-the-device, light, or dark. **Device-local**, stored in the local preference table and never synced: the phone at 11pm and the Mac on the desk are allowed to disagree, and pushing a theme to a partner would recolour their app for a reason they could not see. Read at launch, before the first frame, so a stored choice never flashes the other way on the way in.
- **Kitchen-first legibility:** high contrast and large type in cook-along and logging, where the app is used at arm's length with messy hands.
- *Reference direction:* warm brown/cream recipe-app aesthetics (cream grounds, cocoa text, terracotta accent, serif titles).

### 6.2 Navigation & screens
- **First use is a dismissible card, never a questionnaire (review N19).**
  A new library has little to search or repeat, so the day carries a card
  with four suggestions: log something, save a food you eat often, and —
  marked optional on their faces — set targets and connect the household.
  §12 keeps targets and the food profile optional and nothing here turns
  either into a step: the app logs a meal with none of it done. No tick
  boxes, because four unchecked boxes read as four debts, and **no starter
  content** — a library seeded with foods nobody eats is worse than an
  empty one, since every search has to get past it for ever. The card is
  also where the sharing model is said once, plainly: the library is shared
  with the household, the diary is not.
  - **It goes at the end of the day, below the meals.** Above the summary
    it displaced the Log food action; below the summary it displaced the
    "Meals" heading. Both break what this section promises the day shows
    without scrolling, and a card about how to log a meal must not be in
    the way of logging one.
  - The dismissal is device-local, like the theme. The second phone has its
    own first use, and a card the other person dismissed is not one you
    have read. It is a dismissal and not a "completed onboarding" flag,
    because a step skipped is not a step owed.
- **Home screen** at the root: the way into the house. It lists the sections of §5.0 — name,
  icon, and the sentence saying what is inside — over a masthead carrying the app's name and
  the way to Settings, which belong to the app rather than to any one section.
  - **The first built section leads; the rest are rows.** *(Amended November 2026, with the
    redesign templates.)* It was four cards of equal size, and that said something untrue
    about the house: the rooms are not equal, one of them is the reason the app exists, and
    the screen read as a menu of four equivalent choices. The leading section gets its name
    in the serif, its sentence, and the way in; every other built section gets a row with the
    same parts in less space. Which section leads is registry order, not a name written into
    the screen. A row is still a door — none of them may stop being one.
  - **A section may declare one primary action.** *(Added November 2026.)* It is drawn on the
    section that leads, above the way in, and it acts where you are rather than going
    somewhere first — Nutrition's is "Log food", which opens the meal chooser over the home
    screen. It is declared in the registry as a label, an icon and a function, so the home
    screen knows that a section may have an action and how to draw one, and does not know
    what logging is or which room does it. One action, on one section: a button on every room
    is a row of buttons, and a row of buttons has no primary.
  - **Only built sections get a way in.** The ones that are named but empty appear as a single
    muted italic sentence at the foot of the list, generated from the registry. A grid holding
    one live tile reads as a screen that failed to load; a grid padded out with dead tiles
    teaches people that tapping does nothing, and they carry that lesson into the tiles that
    work. The sentence is not a control, so it cannot disappoint — and when the last section
    is built it stops rendering.
  - **No live data on the home screen.** A hero showing today's remaining calories would wire
    the home screen to Nutrition's providers, which is the exact coupling §5.0 exists to
    avoid. A declared action is not live data: it reads nothing and shows nothing. If a
    section is to *say* something here, it says it through the registry.
  - A single centred column, capped in width, rather than a grid: it reads as deliberate at
    one section and still reads as deliberate at four, on a phone and on a Mac.
- **App shell** with section-level navigation (tabs or sidebar; desktop uses sidebar, phone
  uses bottom tabs). It shows **one section's** tabs, read off that section, and it owns the
  way back out — the four screens inside know nothing about there being a home screen.
  - **The way home is in one predictable place:** at the top of the sidebar on a wide window,
    and in a slim bar above the content on a narrow one. It says "Home" in words, and out loud
    it says what it leaves ("Leave Nutrition and go back to all of Hearth").
  - **The system back gesture goes home**, not out of the app: entering a section replaces the
    route rather than pushing onto it, so there is nothing underneath to pop.
- **Opens on (device-local).** Settings offers the home screen or any built section as the
  screen Hearth starts on, beside the theme choice and stored the same way — in the local
  preference table, never synced, and read during bootstrap **before the first frame**, since
  the router is built with a starting route and a late answer is a visible flash of the wrong
  screen. One person landing straight in Nutrition must not move where their partner's app
  opens. An unrecognised or since-removed value falls back to the home screen.
- **Nutrition section tabs:** *(Reordered and renamed December 2026, review N09.)*
  1. **Diary** — Day and Week inside one tab: the day's slots with planned and logged
     entries, the week's macro totals per day, and remaining-for-day at a glance.
  2. **Recipes** — library (favorites-only filter, collections, search/filter), create/edit, AI import, AI generation (chat), cook-along mode.
  3. **Shopping** — add a recipe or a food and it expands into lines; build from the plan; edit; export.
  4. **Foods** — personal/household food library, barcode add, manual entry.
  - **It was second, behind Recipes, and called Plan.** A section opens on its first
    destination, so a tap on Nutrition landed in the recipe library — one tap further
    from the screen the app is judged on, two weeks of daily logging replacing
    MacrosFirst. And "Plan" named the half of the screen that looks forward, while the
    other half is the record of what was eaten.
  - **The route does not change.** The tab is still `/plan`, so a device told to open on
    Today keeps the path it stored, and "open in Nutrition" keeps meaning the room
    rather than the tab. Nobody has to set a preference again because a label changed.
  - **Still four destinations, and no separate logging tab.** Logging is the primary
    action on the home screen and the full-width action on the day; a fifth tab would
    say the diary is not where logging lives.
- Responsive layouts: phone = capture & log; desktop = plan & manage.
- **Recipe reader principle:** in cook/read mode, show ingredients and directions and little else — minimal chrome (research: the reader should be ruthlessly focused).

### 6.3 Accessibility (baseline, non-negotiable)
- **Dynamic type / font scaling** honored throughout — and *honoured*, not
  capped: a fixed height around a growing label is the same fault as ignoring
  the setting, one step further along.
- **One exception, and it is the display face only.** The 45pt serif a screen
  states its own name in stops growing at 1.6× (`ScreenTitle`). At three times
  the text that face is 135 points a line, and on a 320pt phone "Where did you
  eat?" ran to four of them: a viewport holding a title and nothing else — no
  list, no search field, nothing to act on until you had scrolled past a wall
  of your own screen's name. Everything else on those screens, the instruction
  under the title included, keeps scaling without limit, which is the half of
  this rule that matters: the person who set 3× set it to read the content.
  Numbers are never capped — a calorie figure stated at screen-title size is
  data, and §6.3's whole argument is that the layout gives way around a
  growing number rather than the number giving way. A screen reader is
  unaffected either way.
- **Tested at the smallest supported size, not just the usual one.** 320
  points wide is an iPhone SE and people still use one. Several overflows at
  large text lived on screens the sweep already visited and passed at 390 —
  the width was the whole difference, and nothing looked. The worst put both
  actions of a long-pressed meal entirely off the screen, so it could be
  neither edited nor removed.
- **And swept by walking flows, not by visiting tabs.** Every one of those
  faults was a step or two past a tab: a sheet opened, an item chosen, a row
  long-pressed. A sweep that stops at the four tabs is a sweep of four
  screens. The first run of the flow sweep found two more in one screen.
- **Fixed chrome above a scrolling list is a trap on a short screen.** At
  large text the chrome alone can be taller than the viewport, which leaves
  the list a negative height. Chrome and content belong in one scroll view.
- **A destructive action is never packed beside the button people mean to
  press.** Remove deletes a logged meal and its frozen snapshot at once, and
  the log sheet has no undo behind it. The gap is *required* rather than left
  over: the two share a line only when a full gap fits between them, and
  otherwise stack — the same gap apart, with the primary above. Spreading
  whatever space happens to be spare is not enough, because at large text on a
  small phone what is spare is five points.
- **A sheet or screen that can outgrow the space it has must scroll.** At the
  largest text sizes almost everything does. The log sheet's picker scrolled
  from the start; the view you reach *after* choosing something did not, and
  at three times the text it ran 200 pixels off the bottom of the screen and
  took "Log it" with it. A sweep that opens a sheet without going through it
  is a sweep of the first screen only.
- **Screen-reader labels** on all interactive elements and data.
- **Never color-alone** for meaning — over/under macro states carry an icon/label as well as color.
- **Reduced motion** — honor the OS setting for any animation.

---

## 7. Sync, Offline, Notifications & Data

### 7.1 Offline
- **Offline-first** for the two low-signal moments: **cook-along** and **meal logging/viewing**.
  - Cache locally: recipes, personal/household food library, current week's plan.
  - Writes queue locally and sync on reconnect.
  - Conflict handling: **whole-record last-write-wins** (sufficient for a two-person household). Because logs are snapshotted, a partner editing a recipe while you've logged it offline never affects your log on reconnect.
- **Sync trouble is shown where the work happened, and only when it is
  trouble (review N17).** Detail and recovery live in Settings, which is
  the right home for them and the wrong place to find out. The day and the
  shopping list carry a notice; a healthy device shows none, because a
  banner on every screen is furniture people learn to look past and the
  unhealthy state gets looked past with it. Two states: **queued** is quiet
  and offers no action, because there is nothing to do and a button would
  make a normal state look like a fault; **stopped** — refused enough times
  that nothing is asking any more, or a pull that failed — is persistent,
  names the consequence ("the other phone has not got them") and routes to
  the existing recovery screen. The two devices must never appear to be
  sharing a list while one is holding writes nobody will send. **The notice
  is a notice and not a gate:** offline logging is never blocked by it.
- **A deletion has to be able to travel, and there are two ways it does.**
  Most records carry a soft-delete flag: the row stays, the flag turns, and
  the ordinary changed-since pull carries it across (§7.2). Three small
  join tables instead reconcile by **whole-table replacement** — recipe
  favourites, cookbook memberships, and pinned foods (§5.6) — and there
  absence *is* the removal signal, because the client fetches the whole table
  every pass. Each table uses exactly one of the two. A flag on a
  replaced table would be a second mechanism for one fact, and the two
  would eventually disagree about which row is gone. A replacement is always
  scoped to the account it was fetched for, and never deletes a row this
  device has not yet pushed: run for the wrong account, or against a pin made
  offline, a replacement would not write the wrong rows so much as delete the
  right ones.
- **Online-only** (with graceful "needs connection" states): barcode external lookups, AI import, AI generation, shopping export.

### 7.2 Sync
- **Near-realtime** partner sync via Supabase Realtime (a recipe your partner adds appears on your device without a manual refresh). Acceptable to relax to refresh-on-open for v1 if it simplifies the first build.
  - **Settled for v1: refresh-on-open, no Realtime socket.** Sync runs on
    sign-in, on app resume, and after every local write, debounced, with no
    polling timer. That is the relaxation this section already allows, and a
    maintained socket buys little for two people who are rarely in the app at
    the same moment. Revisit if that stops being true.
- **A write that cannot be sent stops being asked, but is never dropped.** A
  refusal waits before the next try, over a schedule that reaches hours rather
  than seconds, and after six tries it stops being tried at all. Passes are
  triggered by local writes rather than a timer, so a write the server keeps
  refusing would otherwise be refused several times a second for as long as
  somebody kept typing — but a budget spent in under a minute is no better,
  because a deploy window or a passing incident would then strand a phone's
  whole outbox before anyone looked up. Things the server says are its own
  fault — a 5xx, an expired session, a function a migration has not yet
  created — are treated as being offline rather than as refusals, and cost
  nothing. It stays queued and is reported: giving up means giving up
  *asking*, and losing a logged meal to a server that refused it is the
  failure the queue exists to prevent. Being offline is not a failed attempt
  either; six aeroplane journeys must not strand a meal that nothing was ever
  wrong with.
- **And it can be asked again on purpose.** A stranded write still stops its
  record accepting the server's copy, which is right — the local one is newer
  — but that leaves two devices disagreeing with nothing to do about it. An
  edit re-issues an upsert; a deletion cannot be re-issued, because the row is
  already gone from the screen. So Settings offers it, when there is something
  to offer it for.
- **Or let go of on purpose — the one way a write leaves unsent.** Asking
  again is right when the server was wrong. When the write itself is what the
  server refuses, a retry only strands it again, and the record it holds back
  stays out of step with the other phone for good. So Settings also offers to
  discard the stranded writes, and only those: it lists each one in words the
  person who made it would recognise, says it cannot be undone, and only on
  their yes removes them, forgets the sync checkpoints and runs a pass, so
  those records take the server's copy back. A write still waiting out a
  backoff is never touched. This is the person's decision, never the
  queue's — the rule above still holds for everything the queue does on its
  own.
- **A sync asked for during a sync happens afterwards.** Requests made while a
  pass is running coalesce into exactly one rerun — not none, which left a
  write waiting for whatever happened to trigger the next pass, and not one
  each, which would have a recipe save chase its own tail.
- **"When were we last in step?" is its own fact.** A per-table watermark says how far one table was read and moves even when three others were never asked, so a device that has not managed a whole pass since Tuesday looks identical to one that synced a minute ago — the last attempt failed the same way both times. A pass that drains the queue, brings both halves of the pull down and is neither abandoned nor cut short records itself, and Settings says when that last happened, alongside the app version, the schema version and the export format. A diagnostic that cannot distinguish those two devices is not one.
- **A delete finds a row the same way its write does.** A table addressed by
  a pair — a household and a wording, a user and a week — is written by that
  pair and must be deleted by it too. Filtering the delete on the id instead
  misses any row written before the id was derived: the update matches
  nothing, PostgREST answers 204, the queue clears, and the row goes on
  answering. Every layer reports success and only the row disagrees, which is
  why this one could only be caught against a real server.
- **A write the queue cannot send fails; it never stops the queue.** Payloads
  outlive the build that wrote them, so a delete queued yesterday can be
  missing a column today's filter names. That write is refused as an
  `Exception` and recorded against itself — never thrown as an `Error`, which
  escapes the push loop unmarked, is retried first on every later pass, and
  takes the pull down with it. One unsendable write must cost one write.
- **The live suite has a fixture to sign in as.** `HEARTH_LIVE=1 flutter test
  --tags live test/integration` is the only place sync is exercised against a
  real Postgres, PostgREST and GoTrue rather than against fakes, and every one
  of those tests signs in as one account — which existed nowhere: not in the
  repository, not in the database, not in any setup step. The suite failed on
  its first line and, as far as this repository can tell, had never run.
  `supabase/seed.sql` provisions it, along with the household library those
  tests read back. Seeds run on `db reset` and never on `db push`, so it
  reaches the local container and nothing else.
- **An id both phones can work out for themselves.** Anything a household can
  decide independently on two devices — a week's macro targets, a remembered
  ingredient answer, a shopping line — derives its row id from whatever the
  unique key is on, never from a random value. Two phones setting the same
  week's targets offline used to mint an id each for one constrained pair, and
  the second to reach the server was refused for ever, because retrying
  carries the same id it was refused for.
  - Rows written before that still carry a random id, so both the server
    upsert and the local apply resolve on the pair rather than on the id. The
    local half mattered more: the local table has the same unique key, and
    applying by id meant a row from the other phone threw on the way in and
    took the whole table's pull with it.
  - **And resolving on the pair means the pull's own guard is looking at the
    wrong thing.** That guard asks whether the *incoming* id has an unsent
    write; on a table addressed by a pair, the incoming id is the other
    device's, so it cannot see this device's unsent change to the same row.
    The apply has to ask about the local row's id as well, or the change the
    outbox is holding is overwritten by the pull that was meant to be safe.
- **A deletion is a change, not an absence.** Every synced table that a user
  can delete from soft-deletes: the row stays and `is_deleted` turns true, so
  the deletion travels on the ordinary pull like any other change. A plain
  select only returns rows that exist, which is why a meal deleted on one
  phone used to stay on the other for ever. Each device removes its own copy
  when the flag arrives — local storage is a cache of what exists. The two
  membership tables (`recipe_favorites`, `recipe_collections`) are the
  deliberate exception: they are fetched whole and reconciled by replacement
  every pass, so absence there already reads correctly as removal.
- **A deletion is not undone by a write that predates it.** An edit made
  before the household deleted a row, and still sitting unsent in an outbox,
  must not bring the row back when it finally sends. The deletion records the
  deleting writer's own stated time, and only a write made after that may
  clear the flag — so an Undo always works, including from the device that did
  the deleting, while a stale replay does not. The comparison is deliberately
  between two writers' clocks rather than a writer's and the server's: the
  stored `updated_at` is set server-side, and comparing across the two would
  mean a phone a couple of seconds slow could not undo its own deletion.
- **A checkpoint belongs to an account, not to a device.** Each table's pull
  remembers how far it has read, and that marker is keyed by user *and*
  household and carries a version. Two accounts on one phone is the case this
  exists for: a shared marker meant the second account inherited the first's,
  and because a marker only ever moves forward, everything the second account
  had written before that moment was never asked for again — not late, never.
  A pull captures the identity it began under and abandons the pass, writing
  no marker, if the account changes while it is in flight.
- **Signing out deliberately forgets every checkpoint.** Scoping is what keeps
  two accounts apart; this is the repair lever. A marker only moves forward,
  so a row whose server timestamp ends up behind it — a restore from backup, a
  bug that once wrote local time as UTC — can never be asked for again, and
  "sign out and back in" has to mean something. A session merely expiring does
  not do this; re-downloading the library on its schedule is a cost nobody
  asked for.

### 7.3 Notifications
- **Cook timers** fire even when the app is backgrounded (local notifications).
- **Opt-in reminders** only (e.g., a weekly "plan your week" nudge) — off by default, never nagging.

### 7.4 Backup & export
- **Full data export** (JSON/CSV) so the user is never locked in — cheap insurance and on-brand for a personal tool. Covers recipes, foods, logs, plans.
- **The file says what it is, and it is counted.** Every export carries a manifest: schema version, when it was taken, whose data it is, a count per section, what was deliberately left out, and whether it is complete. A count somebody can check against beats a sentence nobody can — and the sentence it replaced ("everything else Hearth holds is here") was false in five separate ways while being the first thing a reader saw.
- **Whatever it points at, it carries.** A file whose log entries name a food it does not contain is not an export, it is a puzzle. That includes **global definitions** — a restaurant's published food belongs to nobody's household, so it was left out and every eaten-out log resolved to nothing. Referenced global rows travel with the file, marked as somebody else's definition: holding a copy is not authority to edit the original, and it is closure rather than a copy of the catalogue, which would dwarf what is actually yours without being yours either.
- **A reference it cannot resolve is named.** In the manifest, by id. A file that looks whole and is not is worse than one that admits a gap.
- **A local snapshot is not proof of a complete cloud backup.** The manifest separately states whether its local references resolve and how many changes remain in this device's outbox. That count is device-wide, not necessarily all part of the exported scope. An empty outbox does not establish that every remote record has been downloaded. The legacy `complete` flag remains conservative (no pending device changes and no missing local references); its scope is stated explicitly. An export taken offline remains useful and available.
- **Read in one transaction.** Section-by-section reads meant a sync pass landing halfway through could produce a file whose entries point at a day it does not contain — a broken export nobody could reproduce afterwards.
- **Never anybody else's.** Plans, logs, targets, favourites and the food profile are per-user (§4), and an export is one person's. The household's shared records — recipes, foods, collections, shopping, ingredient matches — are the household's, and travel.
- **Review the file before handing it off.** The current action is **Export food data (JSON)**. Its review shows capture time, personal and household scope, section counts, the first and last logged meal dates, pending device changes, exclusions and any missing references. **Sync first** waits for an actual attempt to finish and refreshes the review; it never shares automatically. Failure or no connection leaves **Export this device now** available. Sharing uses exactly the immutable file reviewed, even if the local data changes afterwards. Changing accounts or households expires that review.
- **A receipt says only what the platform knows.** Show the filename and whether a sharing action was selected, the sheet was dismissed, or its outcome could not be confirmed. Selecting an action does not prove that a file was saved. JSON remains available independently of the readable archive; restore is a separate future decision.
- **A readable archive belongs outside Hearth too.** **Your data → Readable food archive** prepares a ZIP containing the unchanged versioned JSON, spreadsheet-friendly logs, plans, targets and foods, readable recipes, a contents guide and manifest. Preserve frozen logged names, entered portions, nutrition, authored units, date/time context and unknown values. State local deletion status honestly: retained deleted shared records travel, but plan/log tombstones purged from this device cannot be recovered by exporting it. The original standalone JSON contract stays unchanged. *(Phase 2: UX-084.)*
- **Photos are an explicit archive option.** Start with photos off. When chosen, include available captured recipe photos from this device or authenticated household storage; list unavailable photos and their reasons in both the review and archive. A missing/offline photo does not discard the readable data. No arbitrary recipe-source URLs are fetched. Stream ZIP preparation to temporary storage and cancel safely on exit or identity change.
- **Prepare, review, then export this exact archive.** Show the filename, size, file/record counts, date range, photo results, personal/shared scope, missing references and device sync limitations. Changing options requires a fresh preparation or an explicit return to the earlier reviewed archive. Sync first waits for an actual attempt before preparing a fresh review and never shares automatically. Account/household changes permanently expire the review. The OS handoff uses the exact reviewed file and an independently retained share copy; receipts never claim an unconfirmed save. This is a food-data copy, not an app restore or complete cloud backup.

---

## 8. Security & Secrets

### 8.1 API keys
- **Client ships only the Supabase publishable key** (`sb_publishable_…`). It is public by design and safe to embed in a mobile/desktop bundle; RLS is what protects the data behind it — a visible publishable key is not a leak.
- **Secret key (`sb_secret_…`) is server-only** — Edge Functions / trusted environments only. It bypasses RLS and must never appear in the app, the repo, or a built bundle.
- **Third-party keys (Claude API, USDA FoodData Central; later Walmart/affiliate) live only in Edge Function secrets** (`supabase secrets set`), never client-side. (Open Food Facts needs no key.)
- Start on the **new publishable/secret key format** — legacy anon/service_role keys are deprecated end of 2026.
- **A recovery link opens a session, not a form.** Supabase signs the user in with it, so from the app's side it is indistinguishable from an ordinary sign-in — which means without a gate somebody who came to change their password ends up in their meal plan, holding a session minted by an email, with the thing they came for three taps away. Until the password is actually set, the only screen that session may reach is the one that sets it. Leaving without setting one signs the session out: a recovery session nobody is going to use for recovery is not a session anybody asked for.
- **The redirect is opt-in, and both halves move together.** A `redirectTo` the project has not been told to allow produces a link that looks right and goes nowhere, which is worse than one that plainly goes to the project's own page. So the app sends none unless it is configured, and `docs/SUPABASE_SETUP.md` names the dashboard entry, the config value, which platforms register the scheme, and what has not been verified — Windows has no handler, and cross-device recovery is not proven by same-device recovery working.
- **The password policy belongs to the project.** The app checks length and that the two fields agree, because that saves a round trip; everything else is the server's to enforce and is shown as the server says it. A second copy of the rule here is a second copy that eventually disagrees with the one being applied.
- **A pasted link is a request made from the server, not by the phone.** The Edge Function holds the secret key and sits inside the project's network, so `fetch(whatever_you_pasted)` is an offer to reach anything the *function* can reach — `169.254.169.254` is the cloud metadata service and `127.0.0.1:54321` is PostgREST. Every URL is therefore checked before a connection is opened, and checked again at every redirect: http and https only, no credentials in the URL, and no address that is loopback, private, link-local, carrier-NAT, multicast or reserved — judged on the parsed octets, because `127.0.0.1` and `::ffff:127.0.0.1` are one address with several names. A hostname is resolved and **every** answer judged, since a name is only as safe as its worst record.
- **What comes back is bounded as it arrives.** A streaming byte cap, not `content-length` — that is the server's claim about itself, and a chunked response makes none — and a content type a recipe could plausibly be written in. Reading the whole body and *then* trimming it means a two-gigabyte answer is two gigabytes of the function's memory before the limit is consulted.
- **The residual risk is named rather than implied.** The hostname is resolved once here and again by `fetch`, so a record with a one-second lifetime can differ between the two. Closing that needs the connection pinned to an address already checked, which Deno's `fetch` does not expose. What is closed is the whole direct case, which is every version of this anybody would actually paste.

### 8.2 Database / RLS (the real security boundary)
- **RLS enabled on every table, default-deny** (no policy = no access). Because the client key is public, RLS *is* the security boundary, not an add-on.
- **Household-scoped tables** (recipe, recipe_section/ingredient/step, food, collection, recipe_collection, ingredient_match, shopping_list/item): readable/writable only by members of the row's household.
- **User-scoped tables** (meal_plan_day/entry, macro_target, recipe_favorite, food_profile, generation chat): readable/writable only by the owning user.
- **Global foods** (household_id null): world-readable, writes restricted to server/admin.
- Policies are the tenant boundary — reviewed as carefully as app logic. Postgres is encrypted at rest; all traffic is TLS.
- **Cross-household negative tests** (authenticate as household A, assert every read/write of household B's rows is denied) are **deferred to a later dedicated test-suite stage** — accepted risk (see §12). Cheap while it's just the two users; the deferral stops being cheap the moment a third person joins a household before those tests exist.

### 8.3 Auth / logins
- **Supabase Auth** (email/password) — never roll our own hashing/session logic.
- **Email verification** on signup.
- **Leaked-password protection** enabled (HaveIBeenPwned check) plus a minimum password policy.
- JWT + refresh-token sessions managed by Supabase.
- MFA (TOTP) available but optional / out of scope for the two-person v1.
- **Password reset is Supabase's** (`resetPasswordForEmail`) — Hearth never mints, stores or checks the credential itself. It can be asked for in two places: a row in Settings, which confirms and then mails the signed-in account's own address, and **Forgot password?** on the sign-in screen, where the person who needs it has just failed to get in.
- **Neither asking can reveal whether an address has an account.** GoTrue answers an address with no account with an early 200 — no mail, no error — so *any* refusal that comes back from the endpoint only ever happens for an address that has one. Signed out, those refusals are therefore swallowed and reported as the same "if there is an account…" notice; the per-user throttle ("you can only request this after N seconds") most of all, since two taps inside a minute would otherwise answer the question outright. Only failures that read the same for every address are shown there: a malformed address, and never reaching the server. The cost is accepted knowingly: a project-wide send cap is one of the refusals that gets swallowed, so in that case someone is told a link is on its way when the project sent none. Rare for a two-person household, and the alternative is a working enumeration oracle. In Settings the address is already known to be the user's own, so a throttle can say so plainly. This closes the *message* channel; the *timing* channel stays open — the existing-account path does its SMTP work inside the request and so answers measurably slower than the early 200 — which is GoTrue's shape and is accepted rather than worked around.
- **The other end of the link is deliberately not built yet.** No `redirectTo` is passed, nothing listens for `AuthChangeEvent.passwordRecovery`, and there is no `updateUser(password:)` screen — so the link opens the project's Site URL in a browser and the new password is set there, outside Hearth. Both screens say that in as many words rather than promising an in-app step that does not exist. Finishing it in-app needs three things this repo cannot do alone: an allow-listed redirect in the Supabase dashboard, the `hearth://` scheme registered on macOS and Windows (iOS has it), and a screen that calls `updateUser` on the recovery session.

### 8.4 Device / local data
- **Session tokens in secure OS storage** via `flutter_secure_storage` (iOS/macOS Keychain, Windows Credential Manager) — never plain preferences or files.
- **Local Drift cache** holds personal health data → rely on OS disk encryption (iOS default; macOS FileVault; ensure BitLocker on Windows) plus the biometric app-lock. **SQLCipher** noted as optional defense-in-depth, not v1 scope.
- **Optional biometric app lock** on open (Face ID / Touch ID / OS equivalent) — a setting, off by default.

### 8.5 Edge Functions
- **Verify the caller's JWT** before calling Claude/USDA, so only authenticated household members can trigger paid AI/lookup calls (protects the API budget). Ties directly to the AI cost/usage guardrail (§3).
- **Enforce the monthly AI ceiling** here (soft cap: warn at 75%, refuse past 100% until lifted), with Anthropic billing limits as the hard backstop.
- **The ceiling fails closed, and it reserves before it spends.** A spend counter that cannot be read refuses the paid modes — import, generation, menu and label reading — rather than treating an unreadable total as a month that has cost nothing; "used up" and "cannot tell" are different sentences, because they are fixed in different places. And the check is a reservation rather than a read: a read is a fact about the past, so N requests arriving together would all clear the same pre-call total. Each call claims a conservative upper bound before dispatch and settles the real cost afterwards, with unsettled claims expiring so a crashed call cannot hold the budget for the rest of the month. Logging, cooking and everything typed by hand never reach this function and are unaffected by any of it.

### 8.6 Secrets hygiene (Claude Code workflow)
- Real keys in **`.env.local`, gitignored**; server secrets via `supabase secrets set`.
- **Pre-commit / CI check** that no `sb_secret_` (or other secret) ever lands in a commit or built bundle; rotate immediately if one does.

---

## 9. Testing & QA Strategy

A layered strategy. **Automated tests** (authored by Claude Code alongside each area, run on every change) are the regression backbone and prove the app *works*. **Manual/exploratory testing** (Brendan, handed off after each area's automated suite is green) proves the app is *good* — feel, device behavior, and judgment calls no automated test can make.

### 9.1 Unit tests (Dart pure logic — highest value, cheapest)
- Unit conversion: tsp↔tbsp↔cup, g↔kg, volume↔weight via density table, and the unknown-density literal-multiply fallback.
- Recipe scaling: whole-recipe **and** per-section; by multiplier **and** by target servings.
- Section flatten/consolidation: duplicate ingredients summed correctly across sections.
- Macro math: per-serving vs whole-recipe; optional/to-taste ingredients excluded; incomplete-data flag set when an ingredient is unmatched.
- Rounding: display-only, no stored drift (assert 4 × 0.25 == 1).
- Ingredient parsing: quantity / unit / item / prep-note extracted from free text.
- Remaining-for-day math and over/under state.
- Frozen snapshot: editing a recipe/food after a log leaves the log's `macro_snapshot` unchanged.
- Shopping aggregation: two-stage (section flatten → cross-recipe merge) and mixed-unit handling.
- `ingredient_match` resolution order (remembered → unambiguous default → previously-used → best-guess), and that nothing is remembered without the opt-in tick.

### 9.2 Widget tests (Flutter components)
- Recipe editor: add/remove/reorder ingredients and sections; live-nutrition updates.
- Cook-along: step advance, tap-anywhere-to-advance, checkable steps, **multiple concurrent timers**, keep-awake.
- Logging: one-tap confirm + portion stepper; Log/Unlog Undo restores the exact
  previous state and refuses a stale, changed or expired entry without writes.
- Macro progress bars: correct fill, and over/under conveyed by **icon/label, not color alone** (accessibility).
- Combinable filter chips.
- Match review screen: low-confidence highlight, source badges, inline manual entry.
- Onboarding screens (skippable/resumable profile).

### 9.3 Integration tests (in-app end-to-end, `integration_test`, against a test Supabase project)
- Onboarding → create/join household → set targets → land on empty week.
- Create recipe by hand → live macros → save → add to day → log → daily/weekly totals update.
- Barcode scan → OFF/USDA lookup → log.
- Multi-screenshot import → review (confidence flags) → save → nutrition matched.
- AI generation chat → refine → verified-nutrition save → appears in shared library.
- Meal-prep multi-day assignment; copy day (single/multi/pattern).
- Build shopping list → aggregate → export via adapter.
- Offline: log offline → reconnect → sync; whole-record last-write-wins; snapshot integrity preserved.

### 9.4 Contract / adapter tests (external integrations behind interfaces, externals mocked)
- Nutrition fallback chain: OFF hit; OFF miss → USDA; both miss → manual entry saved to personal library.
- User macro override wins over source data.
- Walmart adapter interface (deep-link / copy) — swappable without UI change.
- Edge Function contracts: recipe-import, recipe-generate, nutrition-lookup, shopping-export.

### 9.5 Security tests
- **RLS cross-household negative tests:** authenticate as household A, assert every read/write of household B's rows is denied, on every table. *(Lands at the dedicated test-suite stage per §8.2.)*
- Edge Function JWT verification: unauthenticated call is refused.
- AI ceiling enforcement: soft cap warns at 75%, refuses past 100%.
- Secret scanning: no `sb_secret_` (or other secret) in any commit or built bundle.

### 9.6 Accessibility tests
- Semantics labels present on all interactive elements/data.
- Dynamic type scaling doesn't break layouts.
- Contrast meets baseline; reduced-motion honored; macro states not color-alone.

### 9.7 Regression suite
- All automated tests above run on every change in CI.
- **Every bug found gets a failing test that reproduces it *before* the fix** — the regression set only grows.
- Golden/snapshot tests on key screens catch unintended UI changes.

### 9.8 Load / performance tests (modest for two users, but validate scale)
- Large library: 500 recipes / 1,000 foods / 1 year of logs — search, filter, and week aggregation stay responsive.
- Local Drift query performance at that volume.
- Sync throughput on reconnect with a backlog of queued offline writes.
- Edge Function burst (also exercises the cost ceiling).
- Cold-start and cook-along responsiveness on the oldest/weakest target device.

### 9.9 Manual / exploratory testing (Brendan — handoff after each area is green)
- **Logging speed (the success-bar test):** time a real meal log end to end — does it beat MacrosFirst? The core judgment call.
- **Cook-along in a real kitchen:** messy hands, tap targets, backgrounded timers, keep-awake.
- **AI extraction accuracy:** import ~10 real MacrosFirst screenshots — are ingredients/steps/macros right, and where does it misread?
- **AI generation quality:** does it produce recipes you'd actually cook, and respect the food profile?
- **Design feel:** reads cozy/warm not clinical; dark mode; across all three platforms.
- **Cross-device:** iOS + macOS + Windows — layout, native pickers, camera, biometrics.
- **Real-week dogfood:** you and your partner plan and log a full week — the true integration test of the success bar.
- **Bug capture:** each bug reported → gets a pinned regression test (§9.7) before the fix.

### 9.10 Tooling & sequencing
- Flutter: `flutter_test` (unit/widget), `integration_test`, `mocktail` for mocks, golden tests.
- DB/RLS: pgTAP or Supabase-client-based negative tests.
- CI: unit/widget/contract on every commit; integration + load on a schedule / pre-release.
- **Sequence:** Claude Code authors detailed automated tests per area alongside the build → Brendan's manual UAT pass once that area's suite is green → RLS negative suite lands at the dedicated test-suite stage.

---

## 10. Build Order (phased roadmap)

1. **Foundation** — accounts (solo-first + share-code household) + household linking, **RLS default-deny on every table + Supabase Auth (email verification, leaked-password protection) + secure token storage**, **theme system + dark mode + accessibility baseline**, recipes (all fields + sections + scaling + cook-along w/ multi-timer + favorites + collections + search/filter chips + live nutrition), manual food entry, planner + logging (summary, macros, progress bars, remaining-for-day, copy day, meal-prep multi-day assignment, fast entry, frozen log snapshots), offline cache for recipes/logs.
2. **Barcode scan** — individual food + in-recipe capture; OFF → USDA → manual lookup chain; personal library; duplicate soft-warn.
3. **AI import & generation** — multi-screenshot import (MacrosFirst migration) + URL/photo import, agentic chat generation reading the food profile → review screen (confidence flags, source badges, remembered matches) → save; ingredient→nutrition matching.
4. **Shopping list** — add recipes and foods to the list directly (primary), build from plan (secondary), aggregate, store grouping, pantry check-off, manual items, editable list, Walmart deep-link/copy export behind adapter.
5. **Household sharing polish + data** — invites, near-realtime sync hardening, data export, week templates.

---

## 11. Future Pillars (structure now, build later)

Captured as future modules so the shell and data layer accommodate them. A pillar becomes real
by being added to the **section registry** (§5.0) with its destinations and screens; until then
it is named on the home screen and nothing more.

**Walkable, not built.** Brendan lifted these three on 12 September 2026: Fitness, Health and
House are in the registry with their tabs, so the shape of the app can be walked. Every one
of those tabs opens a screen that says what will live there and that it is not built yet. This
is deliberately *not* a change to "v1 ships one pillar only" — nothing behind those tabs is
built, no models, no schema, no sync. Building one is still a separate decision that amends
this section again.

| Section | Tabs |
|---|---|
| **Fitness** | Today · Workouts · History |
| **Health** | Numbers · Appointments |
| **House** | Thermostat |

**House's thermostat is built.** Brendan asked for it on 13 September 2026, and §11's own
sentence above — that building one of these is a separate decision that amends this section
again — is what this paragraph is. It does not lift anything else: Fitness and Health still
draw the placeholder behind every tab, and "v1 ships one pillar only" still describes the food
pillar. What has changed is that one tab of one room now does something.

- **Google Nest, through the Smart Device Management API.** The household links one Google
  account; both phones then read and control the thermostat. Ambient temperature, humidity and
  what the HVAC is doing; target temperature, mode, Eco, and the fan timer where the device
  reports one.
- **Everything the device reports, and nothing it does not.** The Fan trait is absent on a
  thermostat with no fan wire and `availableModes` varies by model, so the screen is a picture
  of *this* thermostat rather than of the API. A control that could only ever fail is not drawn.
- **Four new server-side secrets** (§8.1): `SDM_PROJECT_ID`, `GOOGLE_OAUTH_CLIENT_ID`,
  `GOOGLE_OAUTH_CLIENT_SECRET`, `NEST_CALLBACK_URL`. The household's Google **refresh token** is stricter still — it
  is a live bearer credential for the heating, so it lives in a `private` schema PostgREST does
  not expose, with RLS on and no policies, reachable only by the Edge Function's secret key.
  `supabase/tests/schema_guards.sql` was widened so `private` is not simply a place the existing
  checks cannot see.
- **Unlinking destroys the credential and keeps the record.** Rule 3's soft-delete exists so a
  deletion can travel to the other phone; this row never leaves the server, so that argument
  does not reach it — while a button labelled Disconnect that leaves a working credential in the
  database is a lie. The row survives as a tombstone, which is the only thing that can tell
  "somebody disconnected it" from "Google stopped accepting it".
- **Rate limits are the design constraint, not a detail.** Google allows 100 requests an hour
  per device and 5 commands a minute. So: the hourly budget is counted on the server, because
  two phones cannot coordinate one between themselves; the screen polls once a minute and only
  while it is in front of you; a burst of taps on − or + is one command, not five; and a command
  never re-reads, because a command plus a read would let one drag exhaust the allowance.
- **The consent redirect comes back to Hearth**, not to `https://www.google.com` as Google's
  guide prescribes. That redirect is a universal link claimed by the Google iOS app, so on a
  phone the flow dead-ends with the authorization code never visible to anybody. `nest-callback`
  is therefore the project's **first publicly reachable endpoint** — Google redirects a browser
  to it and browsers carry no JWT — and its whole surface is one GET trusting a single-use
  256-bit nonce, stored hashed, ten minutes to live, spent by an atomic test-and-set.
- **Setup is recorded in `docs/NEST_SETUP.md`**, because it is a one-time sequence through two
  Google consoles that will need repeating in a year when something breaks.

**House's devices come from Home Assistant.** Brendan asked for this on 16 September 2026,
and §11's sentence about building one of these rooms being a separate decision is, again,
what this paragraph is. `docs/HOME_ASSISTANT_SPEC.md` carries the detail; what follows is
the scope this spec adopts.

- **Home Assistant keeps owning the house.** It already does the pairing, the manufacturer
  accounts, the device protocols and the automations, and it goes on doing all of it —
  including while Hearth is closed. Hearth is a native household interface onto it, not a
  replacement for it, and there is no automation editor or scheduler here.
- **Hearth talks to Home Assistant directly**, over its authenticated REST and WebSocket
  APIs. No Supabase proxy and no add-on on the Pi: Supabase keeps serving Hearth's own data
  and is not the transport for a command, a token, a snapshot or a frame of video. A
  consequence worth having on purpose — a light whose integration is local still works when
  the internet does not.
- **Each person connects their own Home Assistant account**, with a long-lived access token
  they create in their own HA profile and type into Hearth. Joining a Hearth household does
  not grant access to Home Assistant, and the screens say so. Which devices somebody has
  chosen, and their favourites, are **device-local** in this release and do not sync — but
  both people see the same real house, because the house is Home Assistant's.
- **Generic categories, never a brand adapter.** Door and window contacts, motion, occupancy
  and leak sensors, numeric sensors with their reported units, plugs and switches, lights,
  camera and doorbell events, and cameras. What a thing can do is read from the attributes
  Home Assistant reports — `supported_color_modes` and the rest — and never from its name. A
  switch somebody called `front_door_light` is a switch.
- **Unknown is not a value, and a dead connection is not a closed door.** An opened door says
  Open; a lost connection says Unavailable, or *Last known: closed*, and never an unqualified
  Closed. Unknown, unavailable, unselected, removed, unauthorized and unsupported stay six
  distinct answers, because collapsing any two of them is how an app comes to report a house
  as secure at the moment it stopped being able to tell.
- **The token is a user-supplied runtime credential**, which is a different thing from the
  bundled keys rule 1 governs. It lives in its own secure store, keyed separately from the
  Supabase session and bound to the Hearth user, the household and the connection — never in
  a Dart define, `config/local.json`, SQLite, Supabase, an export, a log or a fixture. Hearth
  deleting it locally does **not** revoke it in Home Assistant, and the screen that deletes it
  says where to do that rather than implying it is done.
- **Device selection is a presentation filter, not a security boundary.** Home Assistant
  enforces what the token's owner may actually do, and Hearth does not promise per-entity
  scopes that Home Assistant does not offer.
- **A command names one entity.** No empty target, no area-wide fallback, and never writing
  `/api/states` to move hardware. Acceptance by Home Assistant is not proof the thing moved,
  so an unconfirmed command says *Could not confirm* rather than claiming success — and
  nothing is ever replayed after a reconnect, a restart or an ambiguous timeout, because a
  delayed replay could undo what the other person just did.
- **Cameras are a named milestone**, and a link that opens Home Assistant in a browser does
  not satisfy it. One stream at a time, started deliberately, released on leaving or
  backgrounding; a still is never badged Live.
- **Nest stays exactly as it is.** The thermostat keeps its own direct Google integration,
  its routes and its behaviour, and is not migrated through Home Assistant.
- **Deferred here, deliberately:** HA thermostat controls, locks, garage doors, covers,
  alarms, sirens, buttons, configuration switches, scenes and scripts, automation editing,
  background push alerts, event history, recording playback, two-way camera audio, multiple
  HA servers, shared dashboard sync, and OAuth sign-in. Nothing else is lifted from §12.


Three consequences worth naming, because they are easy to trip over later:

- `isBuilt` is derived from having destinations, so all four sections now report as built. That
  is true of the rooms and false of their contents, and the screens are what say so.
- Whether a room has anything *in* it is `isFurnished`, which asks its tabs what they build.
  The home screen's "Still being built:" line and the launch-preference list both read that
  rather than `isBuilt` — a launcher showing four identical doors to three empty rooms is the
  wall of promises the line exists to prevent, and opening Hearth on "Not built yet." every
  launch is not a preference anybody means to express. Furnishing a room takes it out of both
  with no copy to rewrite.
- `section:home` as a stored launch preference now opens House rather than falling back to
  the home screen. Nothing can hold the old meaning — it was never offerable while House
  had nowhere to go, and it is not offerable now either; `parse` still resolves it so a device
  that stored a room before it emptied is not sent home for it.

Captured here but deliberately **not** in the registry yet — a home screen that names seven
unbuilt rooms is a wall of promises rather than a quiet line:

- **Date ideas** — track/plan dates.
- **Watchlist** — movies/shows to watch together.
- **Upcoming events** — shared calendar of events.
- **Movies in theaters** — now playing + coming soon.

These share the household model and slot into the pillar navigation without a data-layer refactor.

---

## 12. Open Decisions / To Confirm

**Load-bearing risks surfaced during plan stress-test (accepted, not yet mitigated):**
- **Food-data coverage is the single biggest threat to the success bar.** If OFF/USDA misses too much of what Brendan and his partner actually eat, daily logging becomes a manual-entry chore and they'll bounce off the app inside a week — failing the "replace MacrosFirst" test. Currently an **accepted assumption**; cheapest insurance whenever willing: pull one real week of logs and measure the OFF/USDA hit rate before building the logging UI around it. If coverage is low, the fix is to make the personal food library the *primary* path (seeded from MacrosFirst history), not a fallback.
- **Solo build + new language (Dart) + uncut, all-at-once Phase 1 = stall risk.** Vertical-slice-first was considered as the mitigation and **declined** — Phase 1 areas are built together. Residual risk is time-to-first-usable; eyes open.
- **RLS correctness before the test-suite stage.** Cross-household negative tests are deferred (§8.2). Blast radius is small while only the two users have data; it grows if anyone else joins a household first.

**Other open items:**
- **Decided (2026-12-15): ingredient density scope.** Three tiers, in order: a food's own documented portion rows (USDA `foodPortions`, an Open Food Facts serving, a label), then Hearth's curated reference library of per-ingredient-per-form measures, then the generic density table. The curated library carries a locator and an edition per row, because a figure nobody can go back and check is not a reference. The generic table carries neither, so **everything converted through it is an estimate and says so**. Nothing is promoted between tiers automatically, and a model's proposal is never promoted into any of them (§5.3). Library coverage began deliberately narrow — produce, dried fruit, seeds, condiments — with liquids, grains, nuts and grated cheese recorded as a gap rather than guessed. **Amended 2026-12-16:** those four are now written, 19 rows across 10 ingredients, each carrying an FDC id and dataset. The gap that remains is a different one and cannot be closed by writing more rows: a food nothing has published a portion for at all. Orzo is the standing example — USDA gives cup weights for shells, elbows and spaghetti, and simply does not list it. For those the honest answers are the AI estimate (§5.3, labeled as a guess) or one trip to the scale; the lookup below returns nothing rather than offering the nearest shape.
- **Decided (2026-12-16): a published figure is fetched on request, never silently.** A line whose unit the matched food cannot answer offers *Look up what a `<unit>` weighs* as the first way out, because it is the only one that does not end with the cook supplying the number. It searches published tables on **the recipe line's own words**, not the matched food's name — the carton is whatever was scanned, the line is what is being cooked — shows the record and the figure with its citation, and writes a **density plus the source locator** rather than a single serving, so tablespoons and teaspoons are answered by the same confirmation. It never guesses an id from a name, never offers a record silent on the unit asked about, and never lets a failed lookup cost the screen. This is tier one of §1697 reached deliberately, not a fourth tier.
- Whether AI import should also attempt **auto-tagging** (cuisine/tags) or leave tags manual.
- Exact **deep-link format** for Walmart search export (to be finalized during phase 4).
- Whether to add **water/weight/exercise** tracking later (currently out of scope — food only).
- Auth: add social login later, or keep email/password.
- **Partial-serving log UX** — portion stepper approach to be refined against a live draft (Brendan to guide).
- **Distribution decisions (§13):** crash and error reporting, or none for now; the backup mechanism for the prod project; and whether an unlisted App Store release is worth App Review later, in exchange for delivery that works away from home.
- **Lifted from this list, deliberately:** pantry quantity subtraction (phase 4); fiber, sodium and cholesterol as optional nullable nutrients (§5.6); **bulk seeding of the household food library** (§5.5), which this list's own coverage mitigation argues for; and **logging a recipe portion by weighing the finished batch** (§5.6, review N12). Each was lifted by Brendan and amended here in the same change. Starter/seed *recipes* remain deferred — the seeder loads foods, not recipes. Product images for foods are **not** lifted and remain out of scope. The cooked-batch lift is **not** leftovers tracking, which stays deferred below: one records what a portion was a share of at the moment it was eaten, the other would carry an inventory forward between meals.
- **Explicitly deferred (out of scope for v1):** micronutrients beyond the 4 macros and the three minor nutrients below; sugar tracking; water / weight / exercise logging; recipe ratings & reviews; shopping product discovery and live catalog matching (saved-package review is approved in §5.7); voice control in cook-along; "cook from what I have" generation; whole-week AI plan generation; goal presets from body stats; leftovers/batch draw-down tracking; sub-recipes (a recipe used as an ingredient in another); recipe step/gallery photos; starter/seed recipes.

---

## 13. Distribution & Release (v1, two phones)

**Settled.** v1 reaches its two phones by **direct wireless development
install** from Brendan's Mac over the home network — no TestFlight, no App
Store. The reasoning, the one-time per-phone setup and the release ritual are
in [docs/DISTRIBUTION.md](DISTRIBUTION.md); this section holds only what is
decided.

- **The Apple Developer Program is required, and not for delivery.**
  `ios/Runner/Runner.entitlements` and
  `ios/ShareExtension/ShareExtension.entitlements` both declare App Groups,
  which free personal teams cannot sign. Brendan is enrolled: the signed
  build embeds a team provisioning profile valid to 2027-12-04 with that
  entitlement — a date that moves each time registering a device reissues
  the profile. The membership therefore cannot lapse without the share
  extension becoming unsignable and both phones losing the app.
- **Two Supabase projects.** The existing project is **prod** — the phones'
  data. A second project is **dev**, which `config/local.json` points at and
  local work links to; `config/prod.json` is the phones'. Migrations
  promote local → dev → prod; a feature branch never pushes to prod. Edge
  Function secrets are set per project.
- **Additive-only migrations while two builds are live.** The phones update at
  different moments, so a column is dropped a release *after* the one that
  stops using it, never in the same one. §7.2's outbox already treats a
  function a migration has not yet created as *being offline* rather than a
  refusal, so the skew window costs no writes — which is why it must stay that
  way.
- **The installed build identifies itself.** Without TestFlight there is no
  server-side record of what is installed, so the app is the record. Settings
  already shows app version, schema version and export format, held to
  `pubspec.yaml` by `build_info_test.dart`. Two gaps close here:
  `pubspec.yaml` advances per phone-facing release, and the short commit SHA
  joins the diagnostics line, because version alone cannot tell two builds of
  the same version apart.
- **Rollback is the previous `.app`**, kept outside `build/`. Direct install
  has no staged rollout and nothing to revert to.

**Accepted limits.** Updates require both phones and the Mac on the home
network, so a bad build cannot be fixed remotely. The current provisioning
profile expires 2027-12-04, and both apps stop launching until reinstalled
— a calendar entry, not a surprise.

---

*End of spec v0.8. Recommended next step: bring this into Claude Code Plan Mode to generate the phase-1 implementation plan.*
