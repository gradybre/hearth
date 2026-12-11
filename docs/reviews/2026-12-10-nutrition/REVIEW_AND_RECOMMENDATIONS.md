# Hearth Nutrition: full review and recommendations

Reviewed December 10, 2026. This is a review packet, not an implementation change or an approval to expand Claude’s current work.

**Recommendation:** finish the food/recipe redesign, address the planning and recovery defects below, then carry its visual language through logging, Today, Week, shopping, and nutrition details. The app already has substantial functionality. The largest gains come from accurate portions, faster daily actions, visible recovery, and clearer presentation.


**User-requested follow-up:** [Copy-day selection and meal-summary preservation](COPY_DAY_AND_MEAL_SUMMARIES.md) is part of this plan. Multi-date copying is required; the initial choice list must begin the calendar day after the source day. Existing per-meal calorie/protein/carbohydrate/fat summaries are a non-regression requirement, including on copied days. Preserve their existing compact layout as well as their values. Both the omission in the original Today concept and the expanded layout in its follow-up were mockup errors. The user-provided current screenshot is the authoritative visual baseline.

## What this review includes

Source and spec review across navigation, Today, logging, portions, saved history, targets, Week, copying and saved weeks, foods, recipes, restaurant orders, import/matching, cook-along, shopping, food profile, sync visibility, and data export. Tests and renders ran in isolated copies outside the active checkout. No application files were changed in Claude’s working tree.

The initial snapshot was taken at **12:24:28 EST**, based on `34998bd`, including the then-modified matcher/default-sweep files. I subsequently reviewed and separately tested Claude’s committed kitchen-scoping work at **`3002824`**. Claude then committed the unchecked “remember this wording” flow as **`85adf2c` at 12:35 EST**. I inspected that commit and incorporated it below; the focused 57-test run applies to `3002824`, not this later commit. Further bulk-matching work remained in progress at the 12:36 EST cutoff. See `snapshot.json`, `latest-committed.json`, and `evidence/final-live-state.json`.

Evidence levels used below:

1. **Reproduced:** an isolated diagnostic test demonstrates the problem.
2. **Observed:** visible in a current Flutter render or directly established by source.
3. **Recommendation:** a product/design judgment, not a claim of a broken feature.

The screenshots use synthetic fixture data. They are not Brendan’s real meals. The three new concepts are static HTML/CSS proposals using Hearth’s existing Fraunces, Source Sans 3, and palette. They are not implemented Flutter screens or accessibility sign-off.

## Claude’s work: keep it, with these adjustments

| Work | Status reviewed | Recommendation |
|---|---|---|
| Shared context, identity, nutrition, status, form, and action widgets | Committed in `34998bd`; vocabulary tests pass | Adopt across the whole Nutrition section, not only creation. |
| Remembered wording takes priority over a general default | Committed in `3002824`; matcher tests pass | Keep; account for legacy automatically remembered rows and scoped rule removal. |
| Explicit, unchecked remember opt-in | Committed in `85adf2c`; source inspected | Keep the new single-picker/bulk-review behavior. Review the Unmatch side effect in N20. |
| Kitchen-aware manual picker and default sweep | Committed in `3002824`; focused tests pass | Tighten the separation as described in N02. |
| Save validation, serving-first food editor, create from log, package/data contracts, redesigned restaurant tasks | In the existing approved plan; not complete at the reviewed checkpoint | Keep the plan. Do not mistake foundation widgets for integrated screens. |
| Visible approximate nutrition | Foundation component exists | Strengthen the component contract before widespread adoption; see N03. |

The original review’s F01–F18 remain the baseline. This packet extends that review, rather than proposing that Claude rebuild the same work twice.

## Fix before treating the redesign as ready

### N01 — Preserve serving identity through Copy day and saved weeks

**Priority: P0. Functionality. Reproduced.**

A food can have more than one nutrition serving. A meal referencing the selected serving must retain that identity when copied. `copyDay` copies the count but omits `servingOptionId`. `TemplateEntry` does not carry that ID through save/encode/decode/apply either.

The diagnostic fixture has a selected cup worth 100 calories and a different default cup worth 200. Six selected cups resolve to **600 calories**. Both Copy day and saving/applying a week produce an entry with no selected serving ID, which resolves to **1,200 calories**. This changes the new plan; it does not rewrite the original frozen log. Logging the copied plan could then freeze the wrong amount.

**Change:** carry the selected serving ID through every copy/template boundary. Add an optional, backward-compatible template JSON field. Old templates with no ID retain their documented legacy meaning; do not invent the originally selected serving. A removed serving must require review instead of falling back. Include future preferred-display-serving changes in these tests.

**Acceptance:** round-trip a non-default serving through Copy day, multi-day copy, save week, reload, sync serialization, and apply. Count, selected serving, resolved calories, and approximation remain consistent. All copies remain planned.

Evidence: `lib/data/repositories/plan_repository.dart` (`copyDay`, `saveWeekAsTemplate`, `applyTemplate`); `lib/domain/planning/week_template.dart`; `test/audit_nutrition_review_test.dart` in the initial isolated checkout.

### N02 — Complete the kitchen separation the user requested

**Priority: P1. Features and usability. Observed in Claude’s latest commit.**

`3002824` splits the manual picker into the current kitchen and “From a restaurant menu” / “From your own foods.” However, other-kitchen matches are still rendered in the same picker whenever the query is nonempty. The picker opens with the ingredient wording already filled in, so restaurant chicken can still appear while editing homemade chicken without the user asking to search elsewhere.

**Change:** homemade ingredient results should contain household/grocery foods only. A restaurant flow should start with the selected restaurant’s menu. If an exceptional cross-context choice remains necessary, put it behind a deliberate “Search another source” action; do not insert it into normal results. Preserve an already-saved exceptional choice with an explanation rather than silently replacing it. Restaurant identity needs to survive into later review and matching, not just the first menu screen.

**Acceptance:** homemade “chicken” never shows Chipotle chicken by default. A Chipotle bowl stays within Chipotle until an explicit source change. A Chick-fil-A nuggets order can be logged directly as a food. None requires creating a recipe solely to record a complete menu item.

Evidence: latest committed `food_picker.dart`, `_splitByKitchen` and `_otherKitchenMatches`; recipe editor passes `kind`. The matcher scopes cooked versus restaurant sources, but its `kind` parameter alone does not identify a particular restaurant.

### N03 — Make approximate and incomplete nutrition visible by construction

**Priority: P1. UI and functionality. Foundation integration risk.**

The new `NutritionLine(approximate: true)` adds “about” to screen-reader semantics, but the visible figure is whatever string the caller supplies. A caller can pass `figure: '385'` and still display an exact-looking number. The test currently supplies `≈385` manually, producing spoken “about ≈385.”

**Change:** one formatter/component should own both visible and spoken qualification. “About 385 cal per can” must not depend on each screen remembering a prefix. Keep distinct states for known zero, missing, partial, approximate conversion, and AI estimate. Approximate package quantity and missing nutrients are different facts and can coexist.

**Acceptance:** the same food retains its qualifier in results, portion review, action amount, Day, logged details, recipe nutrition, and shopping. No bare zero substitutes for missing data. Do not change the original frozen numbers when improving current food data.

Evidence: `lib/app/widgets/nutrition_line.dart`; `test/app/widgets/ui_vocabulary_test.dart`.

### N04 — Give all meal-removal routes the same exact Undo

**Priority: P1. User experience and recovery. Observed.**

Swipe removal and the one-tap logged/planned toggle have recovery. The portion editor’s `_remove` directly removes the entry and closes, with no Undo on this route.

**Change:** use a shared removal/recovery operation from the row menu and portion editor. Restore the exact entry, frozen nutrition, original portion receipt, and date. Retain the existing protection against overwriting a newer edit or a different account’s state.

**Acceptance:** accidental Remove from Edit portion is recoverable in one tap. A failed removal keeps the editor and explains that the meal was not removed.

Evidence: `lib/features/plan/log_sheet.dart:1079`; compare `day_screen.dart` and `log_state_feedback.dart`.

### N05 — Treat multi-meal operations as one recoverable action

**Priority: P1. Functionality. Source-confirmed risk; failure not injected in this review.**

Copy day, assignment across days, and applying a saved week loop over individually persisted adds. There is no enclosing transaction in these methods. If a later add fails, earlier additions can remain, and retrying the whole operation can duplicate them. The week UI reports a count after success but offers no operation-level Undo.

**Change:** commit the local batch atomically with its queued writes, or retain explicit operation progress and idempotent retry. Disable duplicate submission. Return the created entry IDs so Undo removes only that operation’s unchanged additions. Existing meals must remain untouched.

**Acceptance:** force the third insertion of five to fail; retry cannot leave a partial or duplicated plan. Changing account or destination while a review is open invalidates the action. Undo leaves later edits intact.

Evidence: `plan_repository.dart`, `assignAcrossDays`, `copyDay`, `applyTemplate`; `week_screen.dart`, `_apply`.

### N06 — Rebuild saved-week sheets around review, scrolling, and recovery

**Priority: P1. UI and usability. Overflow reproduced; other findings source-confirmed.**

The Save/Use saved-week sheet uses a non-scrollable `Column`. The Save sheet overflows at 320×568 and 3× text in the diagnostic probe, even without simulating keyboard insets. A larger collection can also outgrow the selection sheet. Selecting a template immediately applies it. Deleting one has no confirmation or Undo. The empty-state instructions refer to a bookmark button, while the entry point is now More. Loading/error state is also collapsed into an empty list through `.value ?? []`.

**Change:** scroll the body, keep actions reachable above the keyboard, and distinguish loading/error/empty. Show the destination week, proposed meals and portions, existing-meal overlap, and unavailable sources before Add. Keep addition as the safe default; do not silently replace the current plan. Add rename and delete recovery. Correct the stale bookmark instructions.

**Acceptance:** keyboard open, 3× text, 20 saved weeks, long names, failure/retry, repeated tap, and overlap with an existing week. Missing serving definitions are review items, never silent substitutions.

Evidence: `week_template_sheet.dart`, `week_screen.dart`; [saved-week concept](saved-week-concept.png).

### N07 — Extend clear validation and retry beyond food creation

**Priority: P1. Usability and functionality. Observed in source.**

Target validation gives one general error near the bottom rather than naming/focusing the invalid field. Several main screens print raw exception text without a Retry action. The food-profile form has no finite/nonnegative numeric validation, no save-error message, and no explicit load-error state. A failed profile read can fall through to a blank editable form.

**Change:** reuse Claude’s field/error-summary pattern in targets and profile. Preserve input on failure. Prevent a failed read from masquerading as an empty saved profile. Use plain-language errors with Retry for Day, Week, Foods, shopping, and repair; keep technical details in Report a problem. Guard dirty profile/target edits when dismissing.

**Acceptance:** invalid top field scrolls into view and receives focus; read failure cannot accidentally overwrite existing settings with blanks; save failure retains typed values. Test account changes and keyboard submission as well as button taps.

Evidence: `macro_targets_sheet.dart`, `_save`; `food_profile_screen.dart`, `_save` and `build`; main-screen `AsyncValue.error` branches.

### N08 — Remove absolute allergy promises from generated-recipe UI

**Priority: P1. Product clarity. Observed.**

The food-profile help says “Never used, whatever a recipe is asked for.” The generation screen says “Never uses…” followed by allergies. The inspected generation path supplies these constraints to the model, which is not the same as proving that an output or packaged ingredient is allergen-free.

**Change:** describe the actual behavior: these preferences guide generated recipes and ingredients still need review. Keep the saved restrictions visible during generation/review. Do not imply that manual recipes, restaurant menus, or every imported product has been checked against the profile. This is a UI-contract correction, not a proposal to build a comprehensive allergen service.

Evidence: `food_profile_screen.dart:145`; `recipe_chat_screen.dart:183`; `supabase/functions/recipe-ai/index.ts`, generation prompt and `generateContent`.

## Improve the daily experience next

### N09 — Make Today easier to scan and logging easier to find

**Layout preservation, confirmed by Brendan’s screenshot:** Keep the existing compact meal header: meal name on the left; kcal, Protein, Carbs, and Fat as aligned label/value columns alongside it; Add on the right. Preserve its typography, spacing, row density, compact empty-meal rows, and food-entry layout. Do not replace it with a larger meal heading and a separate full-width macro block. Keep the existing responsive reflow only when needed for accessibility. The Today and expanded meal-summary concepts are superseded wherever they differ from this baseline. [User-provided visual baseline](preserve-current-meal-summary.jpg).

**Priority: P2. UI, navigation, usability. Recommendation supported by renders.**

The primary destination is labeled Plan even though it is also the daily diary. Recipes is the first Nutrition tab; “open on Today” already exists in Settings. The ordinary Today screen has room for roughly one meal row below its hero, while large text pushes the logging action well below the initial viewport.

Keep four destinations. For a subsequent navigation decision, consider **Diary** for the Plan label, with Day/Week inside, and make it the initial Nutrition destination for a new user. Preserve existing launch preferences. Do not add a separate logging tab. Reduce oversized summary/header space while keeping readable numbers, real text scaling, all five meal slots, the prominent Log food action, and the existing four-nutrient summary above every occupied meal. Meal-level calories/protein/carbs/fat must not be hidden, collapsed, or removed to make the redesign fit. Compact empty slots instead of hiding them. Retain the detailed nutrient view and the distinction between logged intake and planned food.

The concept illustrates a quieter summary and more visible meals; it does not remove nutrient details, preworkout, or snack. Changing the navigation default or approved hero treatment should be a deliberate spec/design decision.

Evidence: `destinations.dart`; `day_screen.dart`; [current Today](screenshots/today.png), [large text](screenshots/today-large-text.png), [preserved meal layout](preserve-current-meal-summary.jpg).

### N10 — Use one metadata and nutrition language everywhere

**Priority: P2. UI. Observed inconsistency.**

The original creation plan fixes separator-heavy metadata there. Older logging, recents, recipe detail, cook labels, Week, targets, and saved details still use centered dots, compressed P/C/F strings, or prose chains.

Apply the same rules across all of Nutrition: identity above the title; date and meal in labeled context; portion adjacent to its calorie amount; named macro columns with units; small status badges only when they convey a state. Use one calorie-label convention in consumer UI. Keep literal food names and normal prose punctuation intact. Do not solve the problem by replacing dots with comma chains or placing every fact in a box. Dense numeric controls and list data should use the body face; retain the serif for headings and selected titles.

The Week heading visibly truncates to “Week pl…” on ordinary phone renders. Use “Week” or let the title and selector reflow. The light-mode targets sheet inherits the ink-card theme and appears dark; open it using the app’s active sheet theme for consistency with other editors.

Evidence: `plan_date_header.dart`, `InkCard`, `TargetSourceAction`; [Week](screenshots/week.png), [targets](screenshots/target-continuity-phone-enable-top.png), [portion](screenshots/log-sheet-mass.png).

### N11 — Make portion entry read like the amount someone ate

**Priority: P2. Usability. Builds on Claude’s serving work.**

Current food entry can show a selected “170 g” chip and a field labeled Portion containing “1.” That is mathematically valid but requires interpreting one as one unit of the selected serving. Recents can show “1.7 × 100 g” for an ordinary yogurt.

Use an explicit amount/unit pair: **1 pot (170 g)** or **125 g**. Keep common choices visible and move infrequent units to a menu. Show the nutrition for the entered amount nearest the confirmation action. Keep manual entry, fractions, and current precision; changing display units must not change the meal. Show useful equivalents as secondary information rather than asking the user to do the calculation.

For a missing weight/volume bridge, explain the specific missing relationship and offer Add serving information. Do not infer that a cup weighs a fixed amount. Preserve existing raw-food units and frozen historical conversions.

### N12 — Add optional cooked-recipe weight logging

**Priority: P2 feature addition; new data scope.**

Foods already support raw weight/volume entry when conversion is known. Recipes remain servings-based. A home cook weighing 320 g of chilli should not have to calculate a fraction of the pot externally.

Allow a measured **finished batch weight**, then enter grams or ounces eaten. Example: a 1,600 g batch and a 320 g portion represent one fifth of the batch. Use the finished weight supplied by the person; summing raw ingredient weights does not establish cooked yield. Capture the chosen batch basis in the log, preserve recipe scaling, and allow different cooked batches to have different yields. Keep ordinary servings as the default when weight is unknown. This is separate from the deferred leftovers/inventory draw-down feature.

Acceptance must cover a scaled recipe, a later different batch weight, frozen corrections, two people’s independent portions, and partial nutrition. [Visual concept](recipe-weight-concept.png).

### N13 — Make frequent foods as convenient as favorite recipes

**Priority: P2 feature addition.**

Recents, meal-relevant ordering, recipe Favorites, repeat logging, restaurant usuals, and multi-day assignment already exist. Keep those shortcuts. Add **personal pinned foods** and a preferred logging portion so a daily yogurt or protein shake remains accessible even after it drops out of recents. Keep this separate from a household ingredient default, which changes matching behavior for other recipes and people.

After that, consider a reusable meal made of several separately logged foods only if real use demonstrates the need. Do not force a recipe merely to repeat yogurt plus fruit plus coffee, but do not launch another creation system during the current redesign.

### N14 — Give nutrition gaps a direct route to the relevant fix

**Priority: P2. User experience.**

Nutrient contribution receipts and Nutrition repair already exist and protect historical totals. The repair screen, however, mixes blockers with long lists of optional missing nutrients. Detailed receipts expose substantial calculation vocabulary before the user’s likely question is answered.

Lead with a concise summary: amount, portion basis, and “2 ingredients need matching.” Offer Review missing information directly from that summary. Group repair work by impact: cannot calculate, incomplete nutrition, optional enrichment. Keep source, serving math, and ingredient contributions in expandable detail. Preserve “Improve future logs” versus correcting an existing frozen log as separate actions. Never retroactively backfill history from a changed library food.

Evidence: `repair_screen.dart`, `recipe_nutrition_receipt.dart`, nutrient-contributors flow; [repair](screenshots/repair.png), [receipt](screenshots/receipt-phone-top.png).

### N15 — Make targets understandable without opening a form

**Priority: P2. UI and usability.**

Daily targets and ongoing carry-forward already exist. Keep them. Use “Daily targets” as the form’s main heading and show **Applies to Dec 7–13** separately; “Weekly targets” currently describes daily numbers. Give users a visible Targets action near the Day summary instead of requiring them to discover it inside nutrition details.

Clearly label authored goals versus reference values. Show the meaning of blank optional fields before saving; do not let blank look like “off” when it means a fallback reference. Preserve the distinct direction of each nutrient comparison and do not generate personalized targets. No new tracking metrics are needed for this change.

### N16 — Carry package clarity through shopping

**Priority: P2. UI and usability.**

The list already handles manual additions, recipes, plans, on-hand amounts, package review, and external handoff review. Keep those capabilities. Some ordinary rows still show shopping-unfriendly precision such as **3.53 lb**, while the richer package explanation is later in export review.

Where a reviewed package exists, lead with **Buy 2 cans**, then show package size and recipe need as subordinate facts. Preserve exact internal math; round purchase counts upward only for a genuinely known package. Otherwise use a sensible weight display and a clear Set package action. Explain why a line remains outside Walmart handoff without repeating a long paragraph on every row. Keep Remaining/All and household sharing clear. Rebuild-from-plan should preview its affected source contribution and retain hand-added items.

Evidence: `shopping_screen.dart`, `shopping_amount_sheet.dart`, `shopping_export_sheet.dart`; [list](screenshots/shopping-list.png), [review](screenshots/shopping-export.png).

### N17 — Show important sync trouble where the affected work happens

**Priority: P2. Functionality and trust. Source-confirmed placement gap.**

Local writes and queued retry are already implemented. Detailed sync status and stranded-write recovery are in Settings; ordinary Nutrition screens do not show these states.

Add a quiet “Saved on this device” status when useful and a persistent, actionable notice if changes stop syncing. Distinguish offline/queued from permanently rejected changes. Offer a route to the existing retry/details screen. Do not put a healthy-state banner on every meal or block offline logging. The two household devices must not appear to share a shopping list successfully while one has unresolved rejected writes.

### N18 — Keep cook-along focused, with clearer controls

**Priority: P3. UI and usability.**

Keep the existing step layout, ingredient checklist, adjustable timers, resume support, and full-batch cooking semantics. The top bar’s reset/steps/ingredients controls are largely icons; give common actions short visible labels or a compact labeled menu on narrow screens. Show batch yield clearly when entering cooking. After cooking, offer an optional portion review rather than automatically marking a planned personal portion eaten. Finished batch weight can join that handoff if N12 is approved.

Evidence: `cook_along_screen.dart`, timer controls, meal-source actions; [cooking](screenshots/directions-eight.png).

### N19 — Add a short first-use path, not another questionnaire

**Priority: P3. Feature and UX recommendation.**

A new library has little to search or repeat. Use a dismissible getting-started card: log a food, save a frequently eaten food, optionally set targets, optionally connect the household. Targets and the food profile must remain optional. Make the personal diary/shared library distinction explicit where relevant. Use the real household’s common foods to validate search coverage; do not introduce unsolicited starter content or force a 10–20-question profile before logging.

### N20 — Separate a one-recipe correction from deleting a household matching rule

**Priority: P1 for removal semantics; P2 for management. User experience and functionality. Observed in `85adf2c`.**

The new unchecked remember control is a meaningful improvement. However, Unmatch still calls `matches.forget(ingredient.name)` without a separate household decision. Someone removing an ingredient link from one recipe can therefore remove the shared rule used by future recipes, even when they did not opt into a household change.

Offer distinct actions: **Remove from this recipe** and **Forget this household match**. Explain the latter’s effect and provide Undo. Add a small management view for remembered wording so people can inspect, change, or forget a rule intentionally. It can live under food-library maintenance rather than becoming a new primary tab.

Also review legacy behavior: remembered matches created before opt-in were automatically stored. Moving remembered matches above defaults does not make those older records deliberate decisions retroactively. Do not erase them wholesale; distinguish or review inherited rules where their new precedence changes the selected food. Test an old automatic mapping that disagrees with a household default, a new deliberate mapping, a one-recipe override, and explicit household forgetting.

Evidence: `recipe_editor_screen.dart`, `_applyMatch`, in `85adf2c`; the matcher precedence change in `3002824`. This is a refinement to the active matching work, not a request to restore automatic remembering.

### N21 — Make Copy day multi-select, next-day-first, and explicit

**Priority: P1. User-requested behavior.** Retain multi-date selection, start the quick choices at the calendar day after the source day, and provide other dates deliberately. Keep the selected count and **Copy to N days** action visible. Explain planned/additive results before confirming. The current multi-select operation works; the current week-based starting date does not meet the new requirement. Apply this policy specifically to Copy day, preserving earlier-date correction in Move meal and multi-day meal prep. See the [follow-up walkthrough and acceptance cases](COPY_DAY_AND_MEAL_SUMMARIES.md).

### N22 — Preserve all four meal-level macro summaries

**Priority: P1 non-regression requirement.** Every occupied meal retains calories, protein, carbs, and fat above its entries. Preserve planned/logged and incomplete/unknown distinctions and reflow all four labels/values at large text. Keep daily totals separate and logged-only. The current app retains these summaries. Preserve the compact inline meal-name/macro-columns/Add layout, typography, and spacing shown in the [user-provided baseline](preserve-current-meal-summary.jpg). Neither removing the summaries nor expanding them into a separate block is requested. The conflicting mockups are superseded.

### N23 — Keep empty meals visually separate

**Priority: P2. User-requested addition to the second, unstarted Nutrition work packet. Status: pending implementation.**

In Brendan’s [current screenshot](empty-meal-separation-current.jpg), empty Breakfast has no divider before occupied Lunch, so the two sections blend together. Render one consistent horizontal divider between every adjacent meal section, regardless of whether either section contains entries. Reuse the existing occupied-section divider’s theme token, thickness, horizontal inset, and spacing; do not introduce boxed meal cards or a second divider at the same boundary.

Keep empty rows compact with the meal name, “Nothing yet,” and Add action. Preserve the existing occupied meal-header layout, typography, four macro columns, planned/logged/incomplete labels, and food rows. This is a narrow addition to N22’s layout-preservation requirement: section boundaries must remain visible even when a meal is empty. Planned-only meals count as occupied; the boundary must not depend on logged entries.

**Acceptance:** reproduce empty Breakfast between occupied Preworkout and Lunch; adjacent empty meals; an entirely empty day; planned-only and mixed meals; and removing the last entry from a meal. Each adjacent pair retains exactly one visible boundary, with no change to macro values, ordering, or Add targets. Review light/dark themes and large text. Add a focused regression check before implementation and capture before/after screenshots. Keep this queued with the second work packet; do not interrupt or expand Claude’s current implementation task.

### N24 — Apply font option 2 throughout the app

**Priority: P2. User-selected addition to the second work packet. Status: approved direction, pending implementation.**

Brendan selected **option 2, Editorial: Lora + Inter** from the original font comparison. Use **Lora for display headings and recipe/food titles** and **Inter for body text, navigation, labels, buttons, inputs, supporting text, and numeric data** across the whole app, not only Nutrition or the creation flow. Match the [selected visual reference](approved-font-option-2.png). The original comparison and font-source metadata are in `../font-exploration/`.

Apply the pairing through the shared typography/theme definitions and audit local font overrides across Home, Nutrition/Plan, Recipes, Foods, Shopping, cooking, settings, onboarding/auth, sheets, dialogs, and empty/error states. Keep operating-system-owned controls native. Preserve existing semantic type roles and hierarchy; the original preview uses Lora semibold headings and Inter regular body/semibold emphasis. Keep numeric columns aligned with supported tabular figures. Bundle suitable native font assets and their licenses so fonts work offline; the HTML preview’s embedded webfont subsets are a visual reference, not a drop-in Flutter asset package. Include the weights and italic styles the app actually uses, including planned-meal styling.

**Preservation:** this selection supersedes earlier instructions to keep Fraunces/Source Sans 3 or preserve the exact existing font families. It does not supersede N22’s compact meal-name/macro-columns/Add arrangement, its four macro summaries, or N23’s empty-meal dividers. Keep the current palette, controls, and intended density. Make only the spacing/line-height adjustments needed for the new font metrics and accessible wrapping; do not use the font change to redesign meal headers or hide values.

**Acceptance:** review representative screens from every app area in light/dark on iOS, macOS, and Windows, including narrow widths and large text. Check long food names, all four meal macro labels/values, numeric alignment, fractions/units, input fields, buttons, planned italics, and sheet actions for clipping or fallback fonts. Update the design spec and typography references to record the selected pairing, and review changed visual baselines rather than blindly accepting them. Capture before/after screenshots for the app-wide pass. Keep this queued in the second work packet with N23; do not interrupt Claude’s active implementation task.

## Add, change, remove, and retain

| Add | Change | Remove from the default experience | Retain |
|---|---|---|---|
| Optional cooked-batch weight portions | Copy/template serving integrity | Automatic cross-kitchen results | Frozen history and exact historical corrections |
| Personal pinned foods | Consistent field validation and retry | Centered-dot metadata and comma chains | Per-person diary/targets with shared household foods |
| Review and Undo for bulk planning | Today/Week density and labels | Repeated technical calculation prose above primary actions | Manual logging, recents, favorites, usuals |
| Useful sync-problem visibility | Household defaults and explicit remembered matches | A forced recipe for an ordinary complete restaurant food | Offline local logging and queued sync |
| Small first-use checklist | Package-aware shopping rows | Unqualified approximate or partial totals | Reviewed imports and external handoffs |

Do not add water, weight/exercise tracking, more micronutrients, automatic body-stat goals, live shopping catalog matching, whole-week AI generation, sub-recipes, or leftovers inventory to this work. Those are explicit deferred decisions in the spec. Brendan has now selected font option 2 for the whole app: Lora headings/titles and Inter body/UI/data. Apply N24 in the second work packet; older mockups using the current fonts are layout references only.

## Recommended order and acceptance

**First:** N01 serving identity; N02 kitchen separation; N03 truthful nutrition qualification; N04–N08 recovery, validation, and accurate promises; N20 scoped household matching decisions; N21 multi-day copy selection and N22 preservation of meal summaries. Fold creation-related changes into Claude’s existing work where appropriate. Do not start a parallel redesign of the same files.

**Second:** include N23 empty-meal section dividers and N24 app-wide option-2 typography, then extend the shared components through Today, portions, Week, targets, receipts, and shopping. Complete saved-week review and batch reliability. Verify the integrated surfaces, not merely the component samples.

**Third:** decide cooked-weight logging and personal pinned foods as separate feature increments, with explicit data contracts. Then consider first-use and cook-along refinements.

Use these end-to-end tasks for acceptance, with both household users and real common foods:

1. Log a frequent food from cold launch without searching; record taps and elapsed time.
2. Create a missing food from lunch and return to that same date/meal with its portion ready to review.
3. Enter a 14.5 oz can with a volume serving and an approximate servings-per-container count; switch half/whole can, mass, and volume without changing the underlying portion.
4. Build a homemade recipe without restaurant results appearing; build a Chipotle bowl from that menu; log nuggets directly.
5. Trigger an invalid required field below the fold and a partially entered optional package; verify actionable feedback and retained input.
6. Copy and template a non-default serving, then remove its source serving before another apply. No silent fallback.
7. Fail midway through a multi-day addition; retry and Undo without duplication or erasing later edits.
8. Correct an old log after changing the current food; its frozen basis, name, and original recording information remain intact.
9. Log offline, edit shared food from the other device, reconnect, and inspect both the saved history and current shared data.
10. Complete these flows at 320×568 with 2×/3× text, the keyboard open, and VoiceOver. Also check macOS keyboard focus and window resizing.

Suggested product targets, to validate rather than claim achieved: a repeat log in roughly 10–15 seconds, no required trip to Foods during logging, no unexplained disabled Save, and both users successfully replacing their existing tracker for two weeks. Measure search misses on a real week of food before adding more AI features.

## Validation and limits

- **773 targeted tests passed** in the initial isolated snapshot. This covered the new UI vocabulary, matcher/default sweep, all domain planning and shopping suites, and selected logging/history/targets/shopping/cooking/receipt integration tests.
- **57 focused tests passed** against the subsequent committed `3002824` snapshot, including the kitchen picker tests. These overlap some earlier tests; they are not 830 unique tests.
- **3 diagnostic probes reproduced defects:** Copy day serving loss, saved-week serving loss, and saved-week sheet overflow. These probes assert the observed bad behavior; their passing does not mean those defects are fixed.
- **54 gallery render tests and 39 focused render tests passed**, plus 11 calendar-aligned rerenders. They produced **197 PNGs**. I visually inspected representative phone/desktop, light/dark, large-text, Today/Week, food/recipe, portion, targets, repair, nutrition-detail, shopping, and cooking views. The remaining captures are available for follow-up inspection; rendering alone is not visual acceptance.
- The general gallery originally used a fixed September fixture date while selecting the current calendar date. In the isolated copy only, I aligned the fixture date and rerendered Today/Week so the week actually contains meals. An empty-looking fixture was not reported as an application bug.
- This was not the complete Flutter suite, a production backend audit, or a live two-device/camera/VoiceOver test. No full-suite completeness claim is made. No real household records or secrets were read.

All raw test results are in `evidence/`. The read-only source snapshots and diagnostic probes are included for reproduction. The actual implementation should occur in Claude’s current branch, after reconciling any subsequent commits with this review.
