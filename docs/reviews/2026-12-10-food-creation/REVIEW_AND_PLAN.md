# Recipe and food creation: review and proposed changes

**10 December 2026 — proposed, not implemented**  
Reviewed against `95a2a6e` on `main`. Application code, household data, hosted services and the product specification are unchanged.

**Recommendation:** organize these flows around what the person is doing: logging a food, making a homemade recipe, or ordering at a restaurant. Ask for a familiar portion first; make capture methods secondary; show exactly what needs attention when saving. Preserve the existing nutrition calculations and history protections while fixing the places where the interface loses context.

Open the [screenshot gallery](index.html) for every proposed screen, the [interactive preview](hearth-creation-preview.html) to walk the main routes, or [current captures](current/) for the baseline. Screenshots show full scrolling screens, not a claim that all content fits above the fold. All food and restaurant numbers in the mockups are **illustrative fixtures, not verified product nutrition**.

## 1. What changes, what is added, what is removed

| Area | Change | Add | Remove from the main path |
|---|---|---|---|
| Food creation | Name → label serving → nutrition; shopping/default settings expand on demand | One serving/package editor with plain-language equivalences | Pre-filled 100 g as the universal starting portion; restaurant toggle in a home-food form |
| Save and errors | Active Save validates, expands the problem section, scrolls and focuses the field | Actionable error summary; explicit package review or save-without-conversion | Apparently inert Save; invalid serving rows being silently omitted |
| Logging | Keep the original person, date, meal, and plan/log intent throughout | Create food, barcode, photo and manual entry directly from logging | Trip to Foods and back; empty results with advice but no action |
| Homemade recipes | Essentials first; one nutrition summary with coverage | Separate link/photo import entry points; focused ingredient review | Restaurant creation in Add recipe; expanded photo, sketch and metadata controls before ingredients |
| Restaurants | Select a restaurant, then log an item or assemble an order | Direct menu-item review; order-specific editor for bowls; visible restaurant-only scopes | Restaurant foods in homemade matching; recipe fields for chicken nuggets |
| Nutrition display | Lead with label serving, piece, pot, can or entered amount | Explicit preferred display portion, separate from stored calculation basis | Unqualified calories; 100 g as the headline when a real portion exists |
| Units and packages | Enter a label equivalence once and derive supported choices | Reviewed mass, volume, named count and package relationships, including multipacks | Re-entering identical macros for every equivalent serving; guessed conversions |
| Matching/defaults | Distinguish recipe-only choice, remembered wording and preferred household food | Explanation of each automatic match; one place to manage preferences | Automatically remembering every manual correction; vague “Use this by default” |
| Visual design | Use existing theme, restrained dividers, readable fields and one primary action | Phone, desktop, dark and large-text layouts | Competing action clusters and repeated instructional paragraphs |

**Keep:** the four existing bottom destinations; manual entry; barcode and photo capture; URL, screenshot and AI imports; food-database lookup; grouped recipe sections; incomplete-but-saveable recipes; nutrition receipts; optional fiber/sodium/cholesterol; shopping links; duplicate protection; menu modifiers; saved usuals and variations; local drafts; explicit automated-data review; immutable historical log nutrition. Removing clutter does not mean removing these capabilities.

## 2. Confirmed findings

These are findings about this checkout. Severity describes impact on completing the task or trusting the result, not a security rating. “Reproduced” means a targeted probe exercised the current behavior; “source-confirmed” means the relevant path was traced but not exercised on a physical phone.

| ID / priority | Finding and user impact | Evidence | Proposed response |
|---|---|---|---|
| F01 (High) | **Save can stop with no visible explanation.** The handler only changes `_showErrors`; a complete unconfirmed package relationship can be far below the viewport. | Reproduced. [Handler](../../../lib/features/foods/food_editor_screen.dart#L210), [after Save screenshot](current/probe-save-no-visible-explanation.png). Recipe validation uses the same pattern at `recipe_editor_screen.dart:777`. | Error summary, open section, focus first blocking field. Bring complete package proposals into an explicit review. S08–09, S34. |
| F02 (High) | **An invalid extra serving can disappear on Save.** A valid first row lets the food pass validation; the nonblank invalid row is filtered out by `usableServings`. | Reproduced with a positive first serving and −1 cup second serving. `food_draft.dart:133,1186,1200` and `toFood`. | Validate every touched row. Ignore only genuinely blank added rows. Never discard entered nutrition without a visible choice. S08. |
| F03 (High) | **Manual homemade ingredient selection includes restaurant foods.** Automatic matching is scoped; the manual picker is not. | Reproduced. [Mixed picker](current/probe-mixed-ingredient-picker.png). `food_picker.dart:359–366`; `ingredient_matcher.dart:198` explicitly documents the exception. | Apply the context boundary to all candidate lists and every return path, not only automatching. S16. |
| F04 (High) | **Bulk “Find nutrition” lacks recipe/restaurant context.** It searches the lookup chain and ranks returned foods without the domain matcher's home/restaurant filter. | Source-confirmed: `recipe_editor_screen.dart:336`, `match_review_controller.dart:152–202`, `library_nutrition_source.dart:52`. | Pass typed context through lookup, review, capture and apply; restrict restaurant work to the chosen restaurant. S15–16, S19. |
| F05 (High) | **Default priority contradicts remembered corrections.** A unique preferred food is returned before a remembered wording match, even though §5.3 says remembered matches lead. | Source-confirmed: `ingredient_matcher.dart:99–135`; spec §5.3. | Preserve current recipe choice; then exact remembered wording; then unambiguous preferred food; then compatible prior use; otherwise review a suggestion. S16, S24. |
| F06 (High) | **Logging has no direct manual/barcode/photo food creation action.** It can already save a database result and return it; the general create path is missing. | `log_sheet.dart:1680–1888`, `external_food_results.dart:226`; existing `_useSavedFood` return path. | Reuse the capture/editor pipeline from logging, carrying the destination and identity. S01–06, S10. |
| F07 (Medium) | **Search can miss a saved brand or restaurant.** Local log search checks `food.name`, while outward lookup drops `fromLibrary` matches on the assumption that the local list showed them. | `log_sheet.dart:1663`, `food_search_controller.dart:137–145`; library source searches brand. | Share a scoped name/brand/restaurant search contract. Do not deduplicate away a result that the local surface excluded. S01–02, S17. |
| F08 (High) | **A friendly display cannot be fixed by reordering servings.** `defaultServing` is the first row and existing plan/repeat math uses that denominator. | `food.dart:429`; spec §5.6; `portion_unit.dart`. | Introduce a separate preferred display/log-entry portion. Do not reorder the baseline on existing foods as a cosmetic change. S07, S10, S23. |
| F09 (Medium) | **New manual food starts at 100 g.** Library, picker and log often display the first serving. Label-aware formatting exists but is not used consistently. | `FoodDraft.blank()` at `food_draft.dart:581`; `food_library_screen.dart:554`; `food_picker.dart:453`; `log_sheet.dart:1859`; `ServingFormat`. | Start with the actual label serving or a deliberate entered amount. Apply one serving/basis presentation to every surface. S06–07, S21, S23. |
| F10 (High) | **The generic-looking package editor only supports a mass package linked to a volume serving.** It cannot describe every normal package/count relationship through this path. | `food_draft.dart:1214–1261`; `food_editor_screen.dart:817–846` lists volume servings only. | Support reviewed package-to-mass, volume-to-volume and named-count relationships as well, with explicit preparation and package level. S07, S35. |
| F11 (Medium) | **Partial optional package fields do not generally block Save.** Only complete valid pending changes do; incomplete proposed count/anchor fields are not committed by `toFood`. | `food_draft.dart:1186,1344` and `toFood` writing `originalPackageNutrition`. | Avoid claiming “every missing package field blocks.” Explain what is not active and retain unfinished evidence in a local draft if the user saves the valid food. S09, S32, S34. |
| F12 (Medium) | **Primary macro blanks become zero.** A partially entered serving can appear more complete than the facts supplied. Minor nutrients already distinguish unknown from zero. | `ServingDraft.macros` in `food_draft.dart:200`; `Food.needsAttention` checks the all-zero state. | Preserve per-nutrient presence for newly entered data; show unknown values as unknown. Keep true zero explicit and keep incomplete foods saveable. Requires a compatibility design, not just new copy. S06, S23. |
| F13 (Medium) | **Bulk match review loses source-failure detail.** The general search UI now distinguishes unavailable sources; bulk matching takes only `.matches`. | `match_review_controller.dart:180–192`; `external_food_results.dart:104–145`. | Preserve source availability, offer Retry, keep earlier reviewed choices. Don’t call a failed search “nothing found.” S15 plus its error state. |
| F14 (Medium) | **The form presents setup before the task.** Restaurant/default/zero-calorie controls precede nutrition; recipe photo/sketch/time precede ingredients. | [Current food editor](current/ingredient-resolution-phone-manual.png); `food_editor_screen.dart:452–640`; `recipe_editor_screen.dart:1113–1185`. | Put necessary fields first; disclose optional settings; show zero confirmation only when it matters. S06, S14. |
| F15 (Medium) | **Restaurant discovery encourages a recipe-shaped route for a single food.** Direct logging exists in mixed search, but the prominent restaurant route builds an order and pushes the recipe editor. | `eat_out_screen.dart:571–596`; `log_sheet.dart:1835–1844`. | Make single-item versus composed-order behavior explicit. S17–20, S29–30. |
| F16 (Medium) | **Restaurant context can change late.** The recipe's Eaten out switch is near the bottom; switching removes auto-applied matches but preserves explicit ones. | `recipe_editor_screen.dart:1302–1344`. | Choose context before editing. Moving a saved record between contexts is an explicit operation with match revalidation. |
| F17 (Medium) | **Remembering behaves differently in single and bulk pickers.** Single choice remembers by default; bulk remembering is an unchecked separate choice. | `food_picker.dart:32,305`; `match_review_screen.dart:147,698`; spec §5.3. | Use “Use for this recipe” plus unchecked “Remember this wording” everywhere. State that it is shared with the household. S16, S24. |
| F18 (Medium) | **Dense controls increase reading cost.** Seven nutrients, several capture actions per ingredient, mixed creation modes, and repeated explanatory copy make a simple task feel like maintenance. | [Current match review](current/ingredient-resolution-phone-review.png); current rendered food and package screens. | One next action per unresolved ingredient; capture methods behind Add food; two-column nutrient entry; expandable secondary details. S03, S06, S15. |

### Existing strengths to build on

The app already has an impressive amount of the required behavior: front/back photos read together, authored ounce package display, real food-specific weight/volume bridges, approximate package evidence, unit-aware logging, frozen snapshots, stable retry IDs, duplicate warnings, draft recovery, source provenance, ingredient receipts, restaurant component ordering, direct item logs, and saved-order customization. The plan extends these foundations. It does not replace them with guessed nutrition or a second calculation engine.

The important scope distinction: **automatic ingredient matching and the Foods library already separate restaurants in some paths.** The defects are inconsistent enforcement and confusing destinations. Also, **creating from an external search result already works inside logging**; manual, barcode and photo creation need the same handoff.

## 3. Proposed navigation and tasks

### Logging and creating a food

`Log lunch → At home → search or Create food → scan / label / manual → review food → Save food & review portion → Log lunch`.

The create action is always available, including before search and on no results. Preserve typed search text as the draft name. A single quick Scan barcode action can sit beside it; the other methods live in one labeled chooser. A failed barcode keeps the barcode and offers label/manual entry. Camera denial provides Open Settings, choose photo and manual entry, without looping permission prompts.

The return contract carries user, household, source screen, ingredient if any, date, meal slot, plan/log intent and draft identity. Returning selects the actual saved or deduplicated food. It does not silently log the default portion. A future date returns to **Add to plan**; a backdated lunch stays that lunch even across midnight. Switching accounts expires the continuation. Cancel before food save writes no food; cancel the later portion screen keeps the explicitly saved food and writes no meal. A retry never creates a second food or log.

From Foods, the same editor says **Save food**. From a recipe, it says **Save & use for ingredient**. Context changes the destination and button, not the underlying form or validation rules. Show successful local save independently from pending synchronization; offline manual creation remains usable.

### Homemade recipes

Recipes opens on **Homemade**, with a separate **Restaurant orders** destination. Add recipe offers Write/paste, Link, Photos/screenshots, and AI. Selecting a method opens only its inputs. Shared content arrives with the method already selected. Preserve text import and multi-image support; moving methods retains the draft and asks before discarding entered material.

The editor leads with Title, Makes, Ingredients, Directions, a compact nutrition summary and Save. Keep fast free-text paste. Put source, timing, cuisine, tags, notes, groups and artwork in labeled disclosures. Optional fields with existing content show a short summary. Uncertain imported values get a direct “Review 1 amount” link to the field/source, not only a page-level warning. The summary names **Per serving / Whole recipe**, makes partial coverage explicit, and opens the existing calculation receipt.

Matching stays separate from writing. The review shows the authored amount, chosen product, source, portion basis, contribution and why it matched. Each unresolved line has **Choose food**, with **Add food** and **Skip** secondary. Preserve grouped identical wording and show “Applies to N lines.” Choosing a food without a usable conversion is not the same as resolving the amount; distinguish **Food matched**, **Amount needs review**, **Not counted**, and **Counted**.

### Restaurants: two distinct outcomes

| Task | Flow | Stored result |
|---|---|---|
| Chick-fil-A nuggets | Restaurant → Chick-fil-A → Nuggets, 8 count → portion review → Log | A food log; no recipe required |
| Chipotle bowl | Restaurant → Chipotle → choose components and amounts → review order → save order → portion review → Log | Reusable restaurant order using the existing eaten-out recipe model, plus the separately confirmed log |
| Repeat a usual | Restaurant → saved order → Log this → portion review | New log using reviewed current menu facts |
| Customize a usual | Saved order → Customize → review additions/removals → save new variation → portion review | Separate variation; original stays intact |

Restaurant builders show only the selected restaurant's components. A home recipe cannot search, scan or manually return a restaurant item into a line. A restaurant builder cannot return a household grocery or another chain's chicken. Keep source/menu provenance visible on demand, and show missing/stale menu items explicitly.

Keep modifiers attached to a real item, and distinguish **Remove from my selection** from **Subtract an included ingredient**. Never subtract an item unless it belongs to the ordered base or the user explicitly confirms that assumption. Show signed changes and prevent negative totals. Do not offer modifiers as standalone food logs.

The first release should retain saving composed orders as reusable orders, matching current behavior. One-time composite orders without a library record are a separate product/data change; they are not necessary to fix logging a single food.

## 4. Serving and package design

### The display rule

**Every calorie number needs a nearby basis.** Use “110 cal per ½ cup (117 g),” “about 385 cal per can,” or “250 cal per 8-piece order.” Say Calories on the editor. Changing `kcal` to `cal` is wording, not a numerical conversion.

For a packaged food, prefer the reviewed label portion. For pieces, pots, bars and menu items, use their named portion. For food weighed without a label portion, let the user enter the amount and imperial/metric unit directly. If the only known fact is per 100 g, show **Reference nutrition per 100 g** honestly and offer **Add a familiar portion**. Never relabel that number “per can.”

For the illustrative beans: the package is **14.5 oz**, the label serving is **½ cup (117 g)**, and the printed count is **about 3½ servings**. Show 110 cal per label serving, approximately 385 per can, and approximately 193 per half-can. The direct gram equivalence and rounded container count need not be identical; they retain their basis and qualification. Do not silently force rounded label numbers to agree. A substantial conflict opens review.

FDA label guidance describes nutrition in relation to the stated serving and distinguishes servings per container. The proposed hierarchy follows that structure; it does not recommend how much a person should eat. [FDA: understanding the Nutrition Facts label](https://www.fda.gov/food/nutrition-facts-label/how-understand-and-use-nutrition-facts-label).

### Enter facts once

The serving editor asks: **One label serving is…**, **also weighs…** if printed, **one package contains…**, and **how many label servings per package?** It presents the resulting equivalence before applying it. Preselect the only eligible serving; ask explicitly if several exist. Never make the person choose from an empty volume-only dropdown.

| Relationship | Example | Behavior |
|---|---|---|
| Weight ↔ weight | 14.5 oz ↔ 411.0688… g | Exact unit conversion internally; familiar precision on display |
| Volume ↔ volume | 1 cup ↔ tablespoons / mL / fl oz | Explicit US volume convention; retain authored unit |
| Label volume ↔ weight | ½ cup = 117 g | Use this food's reviewed label relationship; derive other portions without retyping macros |
| Package ↔ servings | About 3½ servings per can | Support can and fractional-can entry; mark resulting nutrition approximate |
| Package ↔ mass serving | 16 oz bag; label serving 28 g | Derive using net weight when both describe the same contents; no fake cup anchor |
| Liquid package ↔ volume serving | 16 fl oz bottle; 8 fl oz serving | Two servings; “fl oz (volume)” remains distinct from “oz (weight)” |
| Named pieces ↔ serving | 2 pieces = 28 g | Derive one piece only from that food's reviewed relationship |
| Multipack | 6 × 170 g pots | Distinguish one pot from outer pack; never call six pots one ordinary portion |
| Prepared, drained or cooked | Dry mix makes prepared portions; drained beans | Keep separate preparations. Front weight cannot bridge to a different preparation without evidence |
| Missing bridge | Only weight known; user chooses cups | Explain the missing fact and offer label/measurement entry; do not manufacture density |
| Changed package or serving | Same food now has a different net size | Mark dependent relationship stale; re-review before use; historical logs do not change |

Keep direct nutrition-serving facts and the food's reviewed density ahead of a package-derived weight/volume fallback. Whole-package counts use the reviewed count relationship, as the existing spec requires. Never convert every count unit into every other count unit; a scoop is not a can and a bar is not a box.

### Data work that makes the UI trustworthy

This is more than cosmetic. Before implementation, define the smallest additive contracts that cover:

1. A **preferred display/entry serving ID** separate from the legacy calculation denominator. Keep existing serving IDs, order and log interpretation stable. An explicit baseline change needs a migration/rebase plan for live plans; it must not happen through display preferences.
2. Reviewed **portion equivalences** with stable identities, named count unit, amount, preparation, evidence source, approximate flag, status and dependencies. Extend the current package relationship where feasible; avoid a second math implementation in widgets. Version the stored payload; unsupported future versions remain opaque and inactive.
3. Pending optional package facts that survive saving the valid food without activating a conversion. A local draft keyed to the saved food is sufficient for the first release; it must be described as device-local. Never leave fields apparently saved when their values were dropped.
4. Presence/coverage for newly entered nutrients so blank is not silently asserted as zero. Design default reads for older rows and snapshots explicitly; never reinterpret historical zeros retroactively.
5. The same portion identity and reviewed conversion evidence in recipe math, plan projections, shopping, new log snapshots, repetition, and historical corrections. Round only for display. Historical correction uses its frozen basis, not today's food.

Schema work must include local Drift upgrades, transport, export/import, RLS where applicable, additive hosted migrations and old-client compatibility. This review makes no migration or production change.

## 5. Save, errors and recovery

**Keep Save active except while saving.** On submit, validate the current draft once, collect stable field targets, open collapsed sections, announce a short summary, and focus/scroll to the first required correction. Keep errors next to their fields with concrete text: “Enter a serving amount greater than zero,” not “Invalid input.” Recheck edited fields without moving focus on each keystroke.

W3C guidance supports both an overall failure notification and field-level feedback, with errors described in text. The mobile proposal applies that principle using Flutter focus, scrolling and semantics; a red border alone does not satisfy it. [W3C form notifications](https://www.w3.org/WAI/tutorials/forms/notifications/), [W3C error identification](https://www.w3.org/WAI/WCAG22/Understanding/error-identification.html).

| State | Visible response | Allowed action |
|---|---|---|
| Required name/amount invalid | Summary + precise inline correction + focus | Fix it; all entries retained |
| Complete package proposal awaiting review | Review sheet showing serving, net amount, count and resulting nutrition | **Confirm & save**, or **Save without conversion**; no invisible second button requirement |
| Incomplete optional package facts | “Package conversion not ready” and missing fact | Save valid food; keep optional facts in local draft |
| Conflicting/drained evidence | Show both facts and the preparation mismatch | Correct evidence or save using a supported serving only |
| No matches vs source unavailable | Distinct messages; source name and Retry when relevant | Create manually; retain previous decisions |
| Save failed before commit | “Couldn’t save. Your entries are still here.” | Retry same ID |
| Save succeeded, handoff failed | “Food saved. Continue to portion.” | Resume without saving a duplicate |
| Camera denied/offline | Explain the unavailable capability | Choose photo/manual; saved-food lookup remains available |
| Duplicate | Compare named food, serving, source and barcode | Use existing, review an update, or explicitly keep separate |
| Exit with work | Existing unsaved-work guard plus honest saved-draft status | Keep editing or leave with recoverable draft |

For a newly blank optional serving row, Ignore blank is fine. For a row containing an amount, unit or nutrition, removing it must be deliberate. A true zero-calorie food remains supported; unknown is shown as unknown, not forced to 0.

## 6. Auto-linking and defaults

Use three different labels for three different decisions:

- **Use for this recipe:** attach this food to this ingredient only.
- **Remember “black beans”:** an unchecked choice that stores this exact normalized wording for future recipes in the same context. State when it covers multiple lines.
- **Preferred household food:** the product normally bought for a concept/variant. Several milk types may coexist; a generic “milk” line asks instead of guessing.

Preserve an existing explicit match; apply exact remembered wording next; use a single compatible preferred food next; then compatible previously used food; finally offer a best guess for review. Do not silently trust a cross-preparation, cross-brand variant or cross-restaurant match. Show concise provenance such as **Remembered wording**, **Household preference**, **Suggested—review**, or **AI estimate**. Explain changed amounts and missing conversions independently of food-name confidence.

One household preferences screen manages both preferred products and remembered phrases, with distinct sections and **Forget** for a phrase. A preference affects future matching. Updating already-saved recipes is a separate reviewed sweep using existing machinery; it never alters past logs. Avoid introducing extra AI calls for routine matching, unit conversion or preference changes.

## 7. Visual system and accessibility

**Metadata preference:** no centered dots, bullet separators or comma-joined strings for unrelated details. Separate the information by meaning and position. Ordinary prose and user-entered food names may still contain commas.

| Information | Consistent visual treatment |
|---|---|
| Restaurant or brand identity | A distinct line above the screen title; a small restaurant/package icon supports the visible name |
| Date and meal | One quiet two-column strip, with a calendar and utensils icon, a small label, and a clear value; for example **Date / Today** and **Meal / Lunch** |
| Recipe time and yield | Unboxed icon-and-text groups with space between them; for example a clock with **30 min** and a servings icon with **4 servings** |
| Package and serving count | Aligned label/value pairs, with **Package** above **14.5 oz can** and **Servings** above **About 3½** |
| Calories and serving basis | Emphasize **110 cal** with **per ½ cup (117 g)** beside it; keep nutrition and its denominator together |
| Status or product qualifier | Small, quiet badges or icon-and-text lines for **Partial nutrition**, **Low sodium**, **Remembered wording**, or **Conversion reviewed** |
| Action and calorie amount | Put **Log lunch** at the start of the button and the portion's calories at the end, without punctuation joining them |

Use a shared group only for facts that belong together, such as date and meal. Leave list metadata unboxed so a list does not become a wall of cards. Read-only facts have no chevrons, hover treatment or button semantics; actionable rows retain their action cue. Icons supplement visible labels and are hidden from screen readers. Badges describe state and do not imply that tapping them will filter the screen. At narrow widths or large text, the groups wrap or stack without changing reading order.

This pattern applies across the proposed logging, food, recipe, restaurant, review, library and preference screens. It supersedes the initial punctuation-only substitution. The [metadata overview](mockups/metadata-overview.png) shows the pattern in four different tasks.

Use the shipped palette directly: paper `#FAF1E5`, surface `#FCF5EA`, cocoa `#2A211A`, terracotta `#933D0E`, with the existing dark equivalents. Use Fraunces for headings and Source Sans 3 for body/data. The supplied preview embeds subsets of the repository's fonts. The prototype uses consistent outline icons; implementation should map these meanings to the app's existing Flutter icons. No new palette, food product images or icon package is required in the application.

Use ruled lists for foods, ingredients and menu items; reserve bounded notices for a decision or problem. Keep numbers aligned and their serving basis adjacent. Give primary actions full-width phone treatment and meaningful labels. The main form may scroll; Save remains reachable. A pinned action footer is appropriate only when content, keyboard and enlarged text still fit; fall back to the scrolling flow on short/large-text screens. Do not pin enough chrome to leave the content no usable height.

Desktop uses a bounded editor column with a supporting nutrition/review pane, rather than stretching food fields across a window. Adapt based on available content width; do not force a narrow three-column layout. Keyboard order follows the task, Enter never accidentally commits a multiline field, and focus returns to the originating ingredient or log row after a child flow.

Acceptance includes 320 × 568 and typical phone widths, keyboard open, 200% and 300% text, VoiceOver/TalkBack-equivalent semantics checks, macOS/Windows keyboard access, reduced motion, light/dark contrast, long names, fractions, signed restaurant modifiers, and unavailable data. All tap targets meet existing 44–48 pt minimums; frequent logging actions should use the larger kitchen target where space permits.

## 8. Implementation sequence

Effort is relative, not a delivery date: **S** bounded; **M** connected screens/logic; **L** durable data and compatibility work.

| Milestone | Scope | Add / remove | Effort | Exit criteria |
|---|---|---|---|---|
| 1. Fix misleading behavior | F01–05, F07; errors in food/recipe editors; all touched serving rows; context through manual and bulk matching; brand search; remembered-match precedence | Add error targeting and context guards; remove silent row filtering and wrong-context results | M | Failing regression tests before fixes; baseline probes invert to desired behavior; current nutrition/history tests stay green |
| 2. Food portions and create-from-log | S01–10, S23, S25–26, S31–35; serving-first editor; reviewed equivalent portions; explicit display preference; shared capture return contract | Add supported package/count cases and create actions; remove universal 100 g starter and mandatory package detour | L | Can create then log without leaving meal; tested unit/portion matrix; duplicates/retries/cancel/identity changes safe; old rows/plans/logs unchanged |
| 3. Homemade creation and matching | S11–16, S22, S24, S27; source-specific import; essentials-first editor; grouped review; preference management | Add targeted review and consistent remembering; move advanced settings out of the main flow | M | URL/photo/manual/AI converge on review; incomplete recipes save; scopes and remembered choices consistent |
| 4. Restaurant task flow | S17–20, S28–30, S36; direct item logging; composed-order review; saved order separation; current-menu revalidation | Add direct menu-item route and order-specific editor; remove home ingredients and cooking fields from restaurant tasks | M | Nuggets log with no recipe; Chipotle bowl uses only selected chain; usual/variation/cancel/history behavior preserved |
| 5. Fit, accessibility and real-use pass | Every changed screen and nested error/permission/duplicate state | Refine copy, focus, keyboard, reflow and desktop density | M | Required suite and coverage audit, fresh review and CI; manual iOS/macOS/Windows checks; real meal timing against current app |

No speculative time estimate is useful before the portion schema decision. Milestone 1 is the smallest valuable release. Milestone 2 is the largest technical dependency; treat its compatibility design as an explicit review point rather than slipping it into a visual refactor.

Before any implementation, approve/amend this plan and update the affected spec text. Before the shared shipping work, follow the repository's batching question and ship workflow. This deliverable is the review and plan; it does not authorize a deployment or start implementation.

### Specific spec reconciliations

1. §5.2/§5.3 currently promise **automatic** home/restaurant separation; this request calls for separation in manual selection and returned captures too. Make that stronger rule explicit.
2. §5.2 says menus are “never typed,” but the food editor and empty restaurant state already permit manual restaurant foods. Recommend allowing **household-owned entries transcribed from published nutrition**, while global menu rows remain server-written. Never write household corrections into the global catalogue.
3. §5.3 explicitly remembers single-picker choices automatically. Recommend the same explicit opt-in used by bulk review.
4. §4's package relationship is deliberately mass-package/volume-serving today. Broader package/count support, a separate display preference and nutrient presence metadata need an additive contract amendment and migration plan.
5. §6.2/§5.6 describe Eat out in Add recipe and permit mixed log search. Update the entry-point description to the proposed context separation while preserving cross-type food/recipe search *within* At home.

These are concrete proposed decisions, not silent changes to the source of truth. None lifts deferred sugar tracking, sub-recipes, product-image storage, live menu scraping, one-time composite meals, or other unrelated features.

## 9. Verification and acceptance

### Completed for this review

- Read house rules, relevant spec sections, prior UX decisions, theme tokens, UI flows, matching, servings, package models and logging contracts.
- Rendered **8 existing scenarios** through the real Flutter widget harness, producing current screenshots for the libraries, logging, restaurants, package editor, photo review and ingredient capture. Synthetic fixture data only.
- Ran **191 existing targeted tests across 10 test files**: package editor/draft, serving units, ingredient capture, match recovery, raw/named logging units, package-count math, package nutrition and ingredient matching. All passed. Three package-editor hit-test warnings occurred; these are weaker evidence of tap reachability than a clean physical-device walkthrough. The exact test list and result are in [validation evidence](evidence/VALIDATION.md).
- Ran **3 baseline probes**, all confirming the reported defects: hidden package confirmation after Save, restaurant food in cooked ingredient picker, and discarded invalid extra serving. Probe source and result are retained as review evidence; the temporary test was removed from the application test tree. These green probes assert undesirable current behavior, not correct behavior.
- Rendered and inspected the proposed screenshots; tested preview route navigation, portion arithmetic, error focus, dark appearance and narrow layout. These are inspectable HTML design prototypes, not implemented Flutter screens.

No full application suite, live nutrition lookup, paid AI read, physical camera test, VoiceOver session or device usability timing is claimed. Native keyboard, safe areas, accessibility announcements, performance and real-label OCR remain implementation/manual acceptance work.

### Required task-based acceptance

| Scenario | Pass condition |
|---|---|
| Missing food during today's lunch | Create from log via manual, barcode or photos; original lunch remains selected; exactly one confirmed food and one confirmed log |
| Backdated/future meal, midnight, account change | Original date/intent retained; future action says Plan; stale identity cannot write |
| 14.5 oz beans | Label serving leads; can stays ounces; half-can/weight/cup entries show correct reviewed basis and qualification |
| 100 g-only lookup result | Clearly labeled reference; no invented can/cup serving; user can add a measured portion |
| Mass, volume, pieces, multipacks | Every relationship in §4's matrix round-trips, including fractional portions and edited package sizes |
| Prepared/drained/conflicting labels | No unreviewed conversion; valid supported serving can be saved and logged; pending evidence retained |
| Invalid second serving | Exact row highlighted; no silent omission; intentional blank row may be ignored |
| Partial/zero nutrition | Unknown distinct from stated zero; completeness visible; no fabricated complete total |
| Homemade chicken with chain menus loaded | No restaurant result through search, automatch, bulk lookup, scan, remembered mapping or Save return |
| Nuggets | Direct food log, no recipe creation |
| Chipotle bowl / changing restaurant | Selected chain only; changing chain clears or explicitly reviews incompatible picks; modifiers remain attached |
| Default milk variants | Remembered “2% milk” wins; generic milk with multiple preferences asks; saved recipes/history untouched |
| Offline/failure/duplicate/cancel | No lost draft or duplicate writes; clear distinction between food saved, log saved and sync pending |
| Accessibility | Complete these flows at small width/large text and with screen reader/keyboard, not just visit the tabs |
| Success bar | Time normal logs, missing-food creation and restaurant ordering with both household users; compare against the current app and MacrosFirst using the same tasks |

Suggested product targets: familiar-food logging remains one tap from a recent row; a new direct restaurant item takes selection plus portion confirmation after choosing the restaurant; no task requires leaving the active meal to create a food; every rejected save identifies an actionable correction. These are acceptance targets, not measured results from this review.

## 10. Screenshot map

Every proposed visual surface is linked from the [gallery](index.html), including support/error states. The primary screenshots are S01–S36; additional captures show desktop recipe editing, dark food editing and a narrow large-text form. Only a subset needs to be visited for a typical task.

| Task | Screens |
|---|---|
| Log and create a missing food | S01 search, S02 no results, S03 capture chooser, S04 barcode recovery, S05 photos, S06 editor, S10 portion |
| Food correctness and recovery | S07 serving/package, S08 validation, S09 preparation conflict, S25 duplicate, S26 save failure, S31 saved handoff, S32 usable serving without package, S34 pending confirmation, S35 multipack |
| Homemade recipe creation | S11 methods, S12 link import, S13 photo import, S14 editor, S15 match review, S16 scoped picker, S27 AI handoff |
| Restaurant tasks | S17 restaurant chooser, S18 item selection, S19 bowl builder, S20 order review, S28 menu entry, S29 direct-item portion, S30 bowl portion, S36 saved orders |
| Library and preferences | S21 Foods, S22 Recipes, S23 food detail, S24 preferences, S33 food editor opened from library |

The preview provides representative interactions and navigation, not a complete working application. Additional entries/types in selectors illustrate available choices; real database writes, camera access, network lookups, all editing behaviors and synchronization are outside the prototype.
