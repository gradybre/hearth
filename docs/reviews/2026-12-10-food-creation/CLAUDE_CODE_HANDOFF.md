# Claude Code handoff: food and recipe creation

## Start here

Work in `/Users/brendan/Developer/hearth`. Read the repository's `CLAUDE.md`, then the relevant sections of `docs/HEARTH_SPEC.md`. This packet supplies the review, proposed implementation and latest visual direction from Brendan's Codex conversation. You do not need that conversation or a Codex account to read it.

Brendan wants to carry out this work in Claude Code on the same MacBook. His explicit design corrections are incorporated in the current files: no centered-dot separators, and no replacement strings such as “Chipotle, Today, lunch.” Use the structured metadata design described below across the full set.

At handoff, **no application implementation has been made**. The review baseline is commit `95a2a6e`; the working branch is `review/food-creation-ux-2026-12-10`. The review directory is currently untracked. Inspect the current Git state before changing branches or files; other work may have happened since this packet was written. Preserve unrelated edits. An additional worktree will not automatically contain these untracked files: copy the entire review directory into it before working, or restore the supplied archive at its checkout root.

This is a native Flutter implementation, not a website or WebView project. Implement the real flows, state, validation and persistence using the existing architecture. The HTML is a visual specification and interaction sketch, not production code to port literally.

## Read and inspect in this order

All paths below are relative to this handoff's directory.

1. `REVIEW_AND_PLAN.md`: full scope, 18 findings, change/add/remove table, conversion matrix, milestones, spec decisions and acceptance cases.
2. `mockups/metadata-overview.png`: the **latest** visual direction across restaurant, food detail, recipe library and food creation.
3. `index.html`: gallery of all 36 proposed screens, responsive variants and selected current screenshots. Open locally in a browser if useful.
4. `mockups/manifest.json`: authoritative screen ID to PNG filename mapping. Open the actual PNGs for each screen you implement, not just the thumbnails.
5. `hearth-creation-preview.html`: inspect its root-scoped styles, helper components, `headingMeta`, `supportingCopy` and `screens` definitions to understand precise layouts. A browser can open it locally. The inline host supplies icons; standalone viewing without that host can omit them. The PNGs include the icons and are the reliable offline visual reference.
6. `evidence/VALIDATION.md`: exactly what was tested, baseline probes, capture commands and known limitations.

`current/` contains **old, actual Flutter screenshots** used as evidence. `mockups/` contains **proposed screens**, refreshed after Brendan's two visual corrections. Do not mistake the baseline for the target. All food quantities and restaurant nutrition in the mockups are illustrative fixtures, not production facts.

## Recreate the visual language

Keep Hearth's theme and fonts. Reuse theme tokens rather than scattering literal colors through Flutter widgets. The light reference uses paper `#FAF1E5`, surface `#FCF5EA`, cocoa `#2A211A`, terracotta `#933D0E`, and inset `#F0DEC9`. Headings use Fraunces; body and values use Source Sans 3. Support the existing dark theme from the start.

The phone PNGs are captured at **390 logical pixels, 2× output scale**. A 780-pixel PNG is not a 780-logical-pixel design. They show full scrolling content. Use responsive constraints, approximately 20 logical pixels of horizontal content padding, and the app's text scaling. Do not force their tall content into one viewport or reproduce the fake status bar. Native safe areas, scrolling and keyboard insets must work.

Use a small shared set of native widgets; names below describe responsibilities, not mandatory new classes:

| Reusable pattern | Required behavior and appearance |
|---|---|
| Identity line | Restaurant or brand name above the heading, supported by a small outline icon. Example: restaurant icon + **Chipotle**, then **Build your bowl**. |
| Context strip | One quiet inset panel with two columns. Calendar icon, small **Date** label, **Today** value; utensils icon, small **Meal** label, **Lunch** value. Stack when large text needs it. Use actual destination/date, not fixed “Today.” |
| Inline metadata | Unboxed icon-and-text groups separated by space. Recipe rows show a clock with **30 min** and a servings icon with **4 servings**. |
| Label/value pairs | **Package** above **14.5 oz can** and **Servings** above **About 3½**, aligned in a row or stacked at large text sizes. |
| Nutrition line | Emphasized **110 cal**, with **per ½ cup (117 g)** immediately beside or below it. Never separate calories from their basis. |
| Status and qualifier | Quiet badge or icon/text line for **Partial nutrition**, **Low sodium**, **Remembered wording**, or **Conversion reviewed**. Status must not depend on color alone. |
| Primary action | Clear action text. Where calories appear, align **Log lunch** at the start and the amount at the end instead of joining them with punctuation. Wrap at large text sizes. |

Use the application's existing Flutter icon family for calendar, meal, restaurant, package, household, time, confirmation and attention. Lucide is only the prototype's outline-icon renderer; do not add it to the application. Icons supplement words, not replace them. Suppress duplicate screen-reader announcements from decorative icons.

Do not make every detail a card or chip. Group related context; leave repeated food/recipe rows as ruled lists. Read-only facts have no chevrons or button semantics. Actionable rows retain clear affordances. Use punctuation normally in prose and entered food names; the prohibition is against strings of unrelated metadata.

Inspect these references first:

| Target | Screenshot |
|---|---|
| Restaurant identity, date/meal, calorie rows and action | `mockups/s19-restaurant-build-a-bowl.png` |
| Food editor and package summary | `mockups/s06-food-focused-editor.png` |
| Library-origin editor without logging context | `mockups/s33-food-editor-from-the-library.png` |
| Recipe list with time, yield and incomplete status | `mockups/s22-library-homemade-recipes.png` |
| Food detail with package and nutrition basis | `mockups/s23-food-portion-first-detail.png` |
| Recipe nutrition and remembered/default evidence | `mockups/s15-recipe-review-nutrition.png` |
| Scoped food choice | `mockups/s16-recipe-scoped-food-choice.png` |
| Visible validation and package confirmation | `mockups/s08-food-save-validation.png`, `mockups/s34-food-confirm-package-at-save.png` |
| Desktop, dark, enlarged text | `mockups/desktop-recipe-editor.png`, `mockups/dark-food-editor.png`, `mockups/small-large-text-food-editor.png` |

The full screen map is in section 10 of the plan. Cover every applicable screen and state, not only these examples.

## Functional reconstruction

Treat the plan's journeys and acceptance matrix as the behavior specification. The preview uses fixed fixtures, simplified navigation and several placeholder controls. Some demonstration links reuse another fixture's screen. Do not reproduce those shortcuts: every real route must preserve its originating food, ingredient, restaurant, person, date and intent.

Implement in the plan's five milestones:

1. **Correct misleading behavior.** Save validates and reveals/focuses the first blocking field; errors remain beside inputs. Validate every touched serving row. Scope manual, automatic and bulk matching consistently. Fix saved brand/restaurant search and remembered-match precedence. Write a failing regression test before each defect fix.
2. **Portions and create-from-log.** Add manual/barcode/photo capture from logging, carry the original destination, save the food once and then review the portion before logging. Handle cancellation, retries, duplicate resolution and successful-save/failed-handoff separately. Build reviewed package/count equivalences and a display preference distinct from the calculation baseline.
3. **Homemade creation and matching.** Choose the import method before showing its inputs. Converge link/photo/manual/AI results on the same focused editor and review. Essentials lead; advanced settings expand. Distinguish choosing for this recipe, remembering exact wording and a preferred household food.
4. **Restaurant tasks.** Select a restaurant first. Single foods, such as nuggets, log directly without a recipe. Composite bowls use only that restaurant's components and the existing reusable restaurant-order model. Preserve usuals, variations and attached modifiers. Homemade and restaurant candidates must remain separated through all nested returns.
5. **Native fit and acceptance.** Compare implemented Flutter screenshots with the PNGs, resolve differences, verify keyboard/focus/semantics and complete the real task journeys. A visual resemblance alone does not finish the feature.

Keep the four existing top-level destinations and the capabilities listed under **Keep** in section 1 of the plan. Removing clutter does not authorize removing import methods, receipts, optional nutrients, draft recovery or other existing features.

## Where to work

Re-locate symbols in the current checkout; baseline line numbers can drift.

| Responsibility | Existing starting points relative to repository root |
|---|---|
| Food form, validation, serving drafts | `lib/features/foods/food_editor_screen.dart`, `lib/features/foods/food_draft.dart` |
| Food selection, library, external search | `lib/features/foods/food_picker.dart`, `lib/features/foods/food_library_screen.dart`, `lib/features/foods/food_search_controller.dart`, `lib/features/foods/external_food_results.dart` |
| Recipe editor and nutrition review | `lib/features/recipes/recipe_editor_screen.dart`, `lib/features/recipes/match_review_controller.dart`, `lib/features/recipes/match_review_screen.dart` |
| Restaurant and logging entry points | `lib/features/recipes/eat_out_screen.dart`, `lib/features/plan/log_sheet.dart` |
| Matching and library lookup | `lib/domain/recipes/ingredient_matcher.dart`, `lib/data/adapters/library_nutrition_source.dart` |
| Portion/model/format contracts | `lib/domain/models/food.dart`, `lib/domain/planning/portion_unit.dart`, `lib/domain/format/serving_format.dart` |

Keep calculations in the existing domain layer and data access behind repositories/adapters. Do not duplicate nutrition math in new widgets.

## Compatibility and decisions

The broader design direction is established. Section 8's **Specific spec reconciliations** identifies material proposed changes that were not implemented or silently resolved during this review. Read them against the current spec and the user's instructions; surface unresolved decisions concisely before dependent schema/product work. Do not ask the user to repeat the settled visual preferences.

In particular, define the additive representation for display-serving preference, reviewed equivalences and nutrient presence before building dependent persistence. Keep stable serving identities and legacy calculation order. **Never reorder an existing food's servings just to change the displayed portion.** Preserve live plan interpretation and frozen historical log snapshots. Do not reinterpret old zeros as missing nutrition.

Conversions need food-specific reviewed evidence. Weight ounces and fluid ounces differ; drained/prepared food must not inherit an incompatible front-package weight. Rounded serving counts retain their approximate status. Pending optional package facts may remain in a clearly device-local draft while the valid food is saved without activating that conversion.

Any schema work follows the repository's Drift, transport, export/import, hosted migration, RLS and old-client requirements. Deferred features remain deferred. A handoff is not authorization to deploy to production, merge, or install on the household's phones; follow the repository's shipping and batching instructions.

## Verification and finish criteria

The baseline review ran **191 targeted tests across 10 files**, not the full suite. Three diagnostic probes reproduce undesirable baseline behavior; do not preserve their assertions as desired regression behavior. The exact commands, paths, warnings and probe source are under `evidence/`.

For each milestone, run appropriate domain/widget tests and capture actual Flutter screens using the existing render harness. Put new implementation captures in a separate directory so the reference mockups and baseline evidence remain intact. Use synthetic fixtures for comparison; never install the sample restaurant calories as catalogue facts.

Before reporting completion, check the full task-based acceptance matrix in section 9. In particular: create a missing food from a backdated meal and return correctly; log a half-can using reviewed equivalences; handle invalid extra servings without data loss; recover from package ambiguity; exclude restaurant foods from every homemade path; log nuggets without a recipe; build a selected-chain-only bowl; preserve explicit/remembered/default priorities; handle offline/retry/cancel/identity changes without duplicate writes.

Run required repository checks at the proper shipping stage. A full local suite must use the JSON reporter and `dart run tool/check_suite_coverage.dart test-report.json`; passing a targeted selection is not equivalent. Report manual checks honestly: physical camera, real-label OCR, native accessibility and device timing were not completed by the design review.

Deliver a concise record of implemented milestones, spec/schema decisions, tests, actual-vs-reference screenshots and remaining manual checks. Keep the handoff and latest design references accessible throughout implementation.
