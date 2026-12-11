# Follow-up: copy-day selection and meal macro summaries

Requested December 10, 2026. These requirements are part of the Nutrition review and take precedence over any mockup that omits them. The earlier Today concept omitted meal-level macro summaries; that was an error in the concept, not a requested removal. The subsequent expanded meal-summary mockup was also an unnecessary redesign. Preserve the current compact layout shown in the user-provided baseline below. The conflicting mockups are superseded.

## Required copy-day behavior

1. **Copy to one or multiple dates in one operation.** Retain checkbox multi-selection, including nonconsecutive days across weeks, months, and years. Users can select, deselect, clear, and cancel. Do not reduce Copy day to a single-date picker.
2. **Start with the day after the source day.** Copying Thursday December 10 starts with Friday December 11; copying Sunday starts with Monday; December 31 starts with January 1 of the next year. “Next day” is relative to the day being copied, not the device’s current day. Nothing is selected automatically merely because it is first.
3. **Keep other dates available deliberately.** Offer a chronological next-14-days quick list beginning at source + 1 calendar day, plus Choose other dates for dates outside that range, including earlier dates when explicitly chosen. Do not make the current two-calendar-week list a permanent restriction. Exclude the source date everywhere. Deduplicate selections and return them chronologically. Use calendar arithmetic across daylight saving changes.
4. **Keep the source and result understandable.** Name the source date and number of food entries/occupied meals. Explain that copies are added as **planned** entries, and existing destination meals stay. Display full dates including the year where needed, with separate weekday/date lines rather than centered dots or comma-separated metadata chains.
5. **Keep selection feedback visible during scrolling.** The footer shows “2 days selected” and **Copy to 2 days**, with the resulting entry count when useful. Selected dates must remain easy to review and remove. At large text, wrap or stack the footer rather than reducing the text scale or leaving no usable date-list viewport.
6. **Make the initial state self-explanatory.** With no dates selected, show “Choose a date to continue” beside the inactive action. Source-day exclusion, an empty source, unavailable nutrition/serving definitions, and save failure need understandable messages. Preserve selected dates through a retry.
7. **Preserve data and recover safely.** Retain meal slots, portions, source/serving identity, and all existing destination entries. Leave the original day and its frozen logs untouched. Copies are planned, not eaten. Apply the review’s N01 serving-identity fix and N05 atomic/idempotent bulk-operation requirements; provide exact operation-level Undo. Capture the source date/account while opening the flow so navigation, midnight, or an account change cannot redirect the write.
8. **Keep the entry point discoverable.** The current ordinary-phone entry is tucked under the date dropdown. Give Copy day a clearly labeled day-action entry; do not rely on an unexplained copy icon. A review or confirmation is about the destinations and effects, not a second opportunity to re-enter the same selections.

**Do not apply next-day-only behavior to every shared date picker.** Move meal must still support correcting a meal to an earlier date and selecting one destination/meal slot. Meal-prep assignment must retain multi-select and allow its intended start date, including the selected day. The picker needs an explicit opening intent/initial-date policy rather than one universal rule.

## Required preservation of meal-level nutrition

**Later font selection:** Brendan selected option 2 (Lora headings/titles, Inter body/UI/data) app-wide for the second work packet. N24 supersedes exact font-family preservation below, while the existing compact arrangement, macro columns, Add action, and density remain requirements.

**Layout preservation, confirmed by Brendan’s screenshot:** Keep the existing compact meal header: meal name on the left; kcal, Protein, Carbs, and Fat as aligned label/value columns alongside it; Add on the right. Preserve its typography, spacing, row density, compact empty-meal rows, and food-entry layout. Do not replace it with a larger meal heading and a separate full-width macro block. Keep the existing responsive reflow only when needed for accessibility. The Today and expanded meal-summary concepts are superseded wherever they differ from this baseline. [User-provided visual baseline](preserve-current-meal-summary.jpg).

Every occupied meal section retains its combined **calories, protein, carbohydrates, and fat**, directly above its food/recipe entries. This is separate from the daily macro summary and individual food nutrition; neither substitutes for it.

Keep the established meal order: **Preworkout, Breakfast, Lunch, Dinner, Snack**. Empty sections may be compact, but remain reachable for adding food. A meal’s totals include its planned and logged portions, with **Logged + planned** identified when mixed. The daily consumed summary continues to count only logged food. Missing information remains unavailable or a qualified known subtotal; it must not become an invented zero or an unqualified complete amount. Genuine zero remains zero.

At large text, retain all four labels and values by wrapping/stacking. Do not hide the summary behind Details, replace it with calories only, or remove it to make a screen fit. Keep it on copied destination days and any existing view that already displays a meal summary. Future layout simplification must pass this preservation requirement.

## Additional user requirement: empty-meal separation

Keep one existing-style divider between every adjacent meal section, including empty-to-occupied and empty-to-empty boundaries. Empty Breakfast must not visually merge with Lunch. Preserve compact “Nothing yet” rows, Add actions, and the existing occupied meal headers and four macro columns. This is an explicit exception to keeping the current spacing/layout unchanged only to the extent needed for consistent section boundaries; it does not authorize a broader redesign. See N23 in [the review](REVIEW_AND_RECOMMENDATIONS.md) and the [reported current screenshot](empty-meal-separation-current.jpg). Queue this in the second, unstarted work packet.

Validate an empty middle meal, consecutive empty meals, all-empty days, planned-only meals, and removal of a last entry. Dividers must not depend on logged entries, double up, or disappear as the meal changes state. Check light/dark and large text while retaining all existing macro summaries.

## What the current UI walkthrough established

Reviewed a committed snapshot of **`f2e2b2c`**, separate from Claude’s working tree. The run exercised actual Flutter widgets and a local fixture database, with no production data or changes to application code.

| Check | Current result |
|---|---|
| Select two nonconsecutive destination dates | Passed on phone, dark phone, desktop, and 320×568 at 3× text |
| Deselect a date and return to no selection | Passed; Copy becomes inactive |
| Cancel after selecting dates | Passed; no entries were added |
| Reopen after cancel | Passed; starts with no selected dates |
| Execute a two-date copy | Passed; one planned copy on each selected date |
| Source record and frozen snapshot remain unchanged | Passed |
| Original portions and meal slot survive the exercised ordinary-serving copy | Passed; the separate non-default-serving defect N01 remains open |
| Copied destination still displays all four meal macro totals | Passed in the follow-up walkthrough |
| Start with source + 1 day | **Not met**; Thursday, Sunday, and December 31 diagnostic cases start at Monday of the source week |
| Keep selected count visible while scrolling | **Needs adjustment**; the count is in the scrolling title while the footer says only Copy |
| Clearly explain planned/additive behavior before confirmation | **Needs adjustment**; current sheet has dates and actions but no explanation of these effects |
| Choose dates beyond the offered weeks | **Not offered by this sheet**; add an explicit other-dates route |
| Large-text actions remain reachable | Passed in exercised current flows; the revised longer footer must be tested again after implementation |

Existing tests also verify mixed planned/logged meal totals, daily logged-only totals, large-text nutrient labels, missing/partial nutrition, and genuine zero. The current application still has these summaries.

**Validation:** 68 existing targeted/render checks passed, plus 7 follow-up checks. Three of those seven are diagnostic tests confirming the current date-order defect, not evidence that next-day-first has been implemented. The other four walk through selection, deselection, cancellation, confirmation, source preservation, and destination meal summaries. See `copy-followup/evidence/` for raw results. The added destination-summary check initially tried to inspect a large-text list item before the lazy list built it. The harness was corrected to scroll to the item, then the seven checks were rerun; no app change was needed. This is a widget/database walkthrough, not physical-device VoiceOver or a full-suite sign-off.

## Visuals

[Proposed copy-day selection](copy-day-concept.png) shows the next day first, multiple dates selected, a persistent count, and a specific action. [Empty selection](copy-day-empty-concept.png) shows the initial guidance.

[Preserve this current layout](preserve-current-meal-summary.jpg). The previous `meal-summaries-concept.png` and the meal layout in `today-concept.png` are superseded and must not be implemented. The copy-day concept remains applicable.

[Current copy screen](copy-followup/screenshots/copy-walk-phone-initial.png) demonstrates the earlier-week start. [Current multi-selection](copy-followup/screenshots/copy-walk-phone-two-selected.png) demonstrates the count scrolling away. [Current large-text selection](copy-followup/screenshots/copy-walk-large-two-selected.png) shows the action placement. [Copied-day meal summaries](copy-followup/screenshots/copy-walk-phone-destination-macros.png) confirms that the live app retains the summaries.

The new copy concept supports checkbox selection, deselection, Clear, computed destination/entry counts, and adding another date locally for review. It does not write meals. Native implementation must still pass the following acceptance cases.

## Acceptance additions for Claude

1. Thursday → Friday first, Sunday → Monday first, month end → next month, December 31 → next year, and both daylight-saving transitions. Include a past source day and a future source day.
2. Zero, one, and several selected days; nonconsecutive dates; off-list earlier/future dates; duplicate date selection; source exclusion; clear/cancel/reopen; selection retained on failure.
3. Preserve existing destination meals and the source’s frozen history. Do not silently substitute a default serving. Copying twice deliberately is distinct from a duplicate submission/retry; the latter must not duplicate meals.
4. Confirm the correct meal-level calories, protein, carbs, and fat before and after copy. Include multiple foods in one slot, a recipe plus food, mixed planned/logged entries, all-planned entries, unknown/partial nutrition, and genuine zero.
5. Exercise selection and confirmation at 390×844, 320×568 at 2×/3× text, light/dark, and desktop. Check keyboard navigation, spoken checked state, live count feedback, and reachability of selected-date review, Copy, and Cancel.
6. Regression-check Move meal’s earlier-date support, meal-prep multi-selection, and saved-week apply. Changing the shared picker for Copy day must not break those flows.
