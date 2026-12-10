# Food creation redesign — progress

Branch `feat/food-creation-redesign`, cut from `95a2a6e`. One pull request at
the end; nothing is pushed until Brendan says so.

**Decisions taken (2026-12-10):** household-typed restaurant foods allowed
(§5.2 amended) · remembering a wording becomes an unchecked opt-in everywhere ·
all three additive data contracts land in Phase 2.

| Phase | What it is | State |
|---|---|---|
| 0 | Shared UI vocabulary | **Done** — 84 tests green |
| 1 | Correct misleading behaviour (F01–F07) | Next |
| 2a | Data contracts + migration | Not started |
| 2b | Serving-first editor, create-from-log | Not started |
| 3 | Homemade creation and matching | Not started |
| 4 | Restaurant tasks | Not started |
| 5 | Fit, acceptance, full suite | Not started |

---

## Phase 0 — Shared UI vocabulary · done

Eight widgets in `lib/app/widgets/`, replacing patterns that were being
hand-rolled per screen. The food editor had a private labelled field and the
recipe editor had a second copy under another name; one had grown an error
message and the other had not.

| Widget | The rule it carries |
|---|---|
| `LabelledField` | Takes a focus node and a key, so a refused save can scroll to the field and focus it |
| `ContextStrip` | Date and meal as separate labelled facts — never joined into "Today · Lunch" |
| `IdentityLine` | A brand or restaurant above the title, never appended to the name |
| `FactPair` / `FactPairRow` | Label over value, unboxed, not tappable; stacks at 1.4× rather than shrinking |
| `NutritionLine` | A calorie figure cannot be rendered without its basis — they are one widget |
| `StatusBadge` | Icon *and* words, always; the two tones differ by icon, not only by tint |
| `AmountAction` | "Log lunch" at the start, "545 cal" at the end; answers to the words printed on it |
| `FormSection` | The *parent* owns the fold, so a save can open a section, scroll and focus in one frame |
| `FormErrorSummary` | "Check 1 item to save" as a live region, plus a link to the first blocking field |

**Found while building:** `ErrorSummary` is already a Flutter class exported from
`material.dart`. Renamed to `FormErrorSummary` rather than hiding the import at
every call site.

**Verified:** `flutter analyze` clean on the new files · 84 widget tests green,
each pattern at 1×/2×/3× text in both themes on a 320×568 phone ·
`every_colour_role_is_painted`, `every_surface_is_swept`, `domain_purity` green ·
`dart format` applied.

**Not done here, by design:** nothing else changed. No screen uses these yet —
that is Phases 1–4.
