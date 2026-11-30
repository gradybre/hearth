# Reachability — November 2026 redesign

What the handoff asks for: *existing capability → previous entry → new
visible entry → test that exercises it*.

"Available" means a person can find and operate it through the app,
including with a screen reader. A surviving method, an offstage widget, a
semantics-only action or an undocumented deep link does not count.

**Scope.** Every capability whose *entry point changed* during the
redesign. A screen that was restyled but is still reached the same way is
not listed — the restyling is covered by the a11y sweeps, which walk every
registered destination off the registry rather than off a list anyone has
to keep current (`screen_sweep_test.dart`, `guidelines_test.dart`).

Nothing in this table was deleted. Every row has a working alternative, so
no `AskUserQuestion` approval was required for any of them; the one
genuinely open question is at the foot.

---

## Home (A1)

| Capability | Previous entry | New visible entry | Exercised by |
|---|---|---|---|
| Fitness | A row on Home, beside Nutrition | An underlined link in Home's footer, one tap from the front door | `home_screen_test.dart` — "every section on the home screen is somewhere you can go"; "and the empty rooms are still named as empty" |
| Health | A row on Home | Home's footer, as above | same |
| House | A row on Home | Still a row under the hero — the one other built room | `home_screen_test.dart` — "every built section is offered as a way in" |
| Settings | Home | Unchanged, and still reached from a section's own bar | `home_screen_test.dart` — "settings are reachable from here…"; `settings_reach_test.dart` |

The two rooms moved to the footer because a walkable placeholder sharing a
row with a room used three times a day says they are the same kind of
thing. Both are announced as "Fitness. In development." rather than as a
bare word.

## Today (A2)

| Capability | Previous entry | New visible entry | Exercised by |
|---|---|---|---|
| Copy this day to other days | A glyph on the day's own row | The date's own menu | `plan_chrome_test.dart`; `readable_day_picker_test.dart` |
| Macros, minor nutrients, target provenance | On the summary card | Behind "Nutrition details" on the card | `day_nutrient_contributors_test.dart`; `minor_nutrient_bars_test.dart`; `macro_rings_test.dart` |
| The day's planned total | A line above the headline | Behind the same disclosure, with the target's provenance | `compact_day_summary_test.dart` |
| A logged meal's portion | Printed on the meal row | The row's spoken label, and behind Open | `meal_source_actions_test.dart` |
| Per-slot calorie subtotal | A line under each slot | Removed; the day's own figure is three inches up and per-row calories remain | `readable_plan_layout_test.dart` |
| Add to a named slot | A 40×40 `+` | The same `+`, at the 44pt floor §6.3 sets | `readable_plan_layout_test.dart` |

## The log sheet (C1)

| Capability | Previous entry | New visible entry | Exercised by |
|---|---|---|---|
| Favorites | The first four inline; the rest unreachable from the sheet at all | A row at the foot that turns the sheet into **all** of them | `daily_logging_test.dart` — "favorites are one tap away and scope chips narrow search without another step" |
| Restaurant meal | Inline with the favourites | The same row at the foot | same |
| Scope chips | Three chips over an untouched list | Shown with the results they narrow | same |
| All recents | — | A link under the list, where the question is asked | `daily_logging_test.dart` — "All recents switches from meal-first ranking to chronological order" |
| Log a recent | The row *and* its button were both the control | The button alone; one action, one node | `log_sheet_test.dart`; `daily_logging_test.dart` |
| Change a remembered portion | Tapping the row | "Edit portion" under the dish | `frozen_basis_test.dart`; `log_raw_units_test.dart` |

Favorites is the one row here that gained reach rather than kept it: the
sheet previously showed four and offered no way to the rest.

## The week (C2)

| Capability | Previous entry | New visible entry | Exercised by |
|---|---|---|---|
| The other meals of a day | A disclosure on each of the seven days | One "View other meals (n)" link at the foot of the week | `week_meals_view_test.dart` — "one link opens the other meals across the whole week" |
| Add to a populated slot | A button under every dinner | Behind the same link; one tap further, nothing lost | same |
| Plan an empty dinner | A sentence and a quieter button | The outlined "+ Plan dinner" in the meal column | `week_meals_view_test.dart`; `week_screen_test.dart` |
| Nutrition view, saved weeks, copy/apply, week navigation | The week's own chrome | Unchanged | `week_comparison_test.dart`; `week_template_test.dart` |
| Today, in a list of days | A tinted row | The same band **and** the word "Today" under the date — never colour alone | `week_meals_view_test.dart` |

## Shopping (C3)

| Capability | Previous entry | New visible entry | Exercised by |
|---|---|---|---|
| Edit a line's amount | A pencil, shown only on a line somebody had already edited | A pencil at the end of every line, one target with the amount | `shopping_screen_test.dart` — "an amount can be changed without touching the recipe" |
| Remaining / All | Two text buttons | The segmented pill the week uses; a two-button fallback past the reflow threshold, carrying the count | `shopping_screen_test.dart`; `grocery_clarity_screen_test.dart` |
| Tick a line | A circle | A checkbox — the circle read as a radio button on a list where every line ticks independently | `shopping_screen_test.dart` |
| Add item, More, export, assistant | The action bar | Unchanged | `add_to_list_test.dart`; `manual_addition_flow_test.dart`; `list_before_setup_test.dart` |

## The library and the reader (A3, B)

| Capability | Previous entry | New visible entry | Exercised by |
|---|---|---|---|
| Edit a recipe | The reader's own app bar | The action row with Cook, Plan and Shop | `recipe_detail_actions_test.dart` — "recipe detail offers Cook, Plan and Shop" |
| Scale servings | A bordered card of its own | A stepper on the Ingredients heading | `recipe_detail_layout_test.dart` — "the card it replaced is gone"; "stepping it scales the amounts below"; "the one-tap multipliers survived the card" |
| Nutrition per serving | Near the top of the reader | A closed disclosure at the end | `recipe_detail_layout_test.dart`; `recipe_nutrition_receipt_test.dart` |
| Which recipe the pane is showing | A tint alone | A tint **and** an accent bar down the row's edge, plus `selected` in semantics | `recipe_detail_pane_test.dart` — "the open row says so, and not only in a colour" |
| Open a recipe on a desktop window | "Choose a recipe" | The pane opens on the first recipe, derived rather than written | `recipe_detail_pane_test.dart` — "it opens on the first recipe, not on an invitation" |

## The shell

| Capability | Previous entry | New visible entry | Exercised by |
|---|---|---|---|
| The four Nutrition tabs | Material's bar, labels clamped to 1.3× text | Hearth's own bar; labels drop only once they no longer fit, and every tab keeps its 60pt target, its tooltip and its spoken name | `bottom_tabs_test.dart` — "and at three times the text the tabs are still reachable"; "the labels stand down per section, by what fits" |
| The same tabs on a desktop window | The sidebar | Unchanged, now with a key of its own | `sidebar_test.dart` — "every room in the sidebar is named and reachable" |
| Which room you are in | A tan fill | The board's fill **and** a dark filled icon and a heavier label | `sidebar_test.dart`; `bottom_tabs_test.dart` |

At three times the text on a phone the four words do not fit and the bar
prints none of them. That is the only place in this table where something
visible is withdrawn, and it is withdrawn the way C3's title block is: the
icon, the target, the tooltip and the screen-reader name all remain, so the
tab is still findable and operable. Material's alternative was to print the
labels at a size the person did not ask for, which §6.3 forbids.

---

## Still open

**The day picker marks a chosen day with `surfaceSunken`**, which now
disagrees with the library row's `selectedSurface` and the sidebar's
`sidebarSelected`. No board covers that sheet, so there is nothing to
measure it against; it is left as it is rather than changed on taste.
Not a reachability question — the day is still chosen the same way — but
it is the one place the selected-row language is inconsistent.
